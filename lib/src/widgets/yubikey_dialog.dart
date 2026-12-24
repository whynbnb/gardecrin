import 'package:material_ui/material_ui.dart';

import '../platform/vault_registry.dart';
import '../rust/api.dart' as api;
import '../state.dart';

/// YubiKey HMAC-SHA1 challenge-response unlock and enrollment.
///
/// The HMAC response is appended to the keyfile key material as an extra key
/// component. Because HMAC is deterministic, the same challenge (stored in the
/// vault registry, never secret) must be sent on every unlock.
class YubiKeyDialog extends StatefulWidget {
  final VaultController controller;

  const YubiKeyDialog({super.key, required this.controller});

  @override
  State<YubiKeyDialog> createState() => _YubiKeyDialogState();
}

class _YubiKeyDialogState extends State<YubiKeyDialog> {
  late List<api.YubiKeyInfo> _devices;
  late List<VaultRecord> _databases;
  String? _path;
  int _slot = 1;
  final _challenge = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  String? _status;

  @override
  void initState() {
    super.initState();
    _devices = api.yubikeyList();
    _databases = widget.controller.databases;
    if (_databases.isNotEmpty) _path = _databases.first.path;
    _applyRecord(preferStored: true);
  }

  @override
  void dispose() {
    _challenge.dispose();
    _password.dispose();
    super.dispose();
  }

  VaultRecord? _recordFor(String? path) {
    for (final record in _databases) {
      if (record.path == path) return record;
    }
    return null;
  }

  bool get _selectedEnrolled => _recordFor(_path)?.hasYubiKey ?? false;

  void _applyRecord({bool preferStored = false}) {
    final record = _recordFor(_path);
    if (record != null && record.hasYubiKey) {
      _challenge.text = record.yubikeyChallenge!;
      _slot = record.yubikeySlot ?? 1;
    } else if (preferStored || _challenge.text.isEmpty) {
      _challenge.text = api.yubikeyNewChallenge();
    }
  }

  Future<void> _unlock() async {
    if (_path == null) {
      setState(() => _error = '请选择密码库');
      return;
    }
    if (_devices.isEmpty) {
      setState(() => _error = '未检测到 YubiKey');
      return;
    }
    final challengeHex = _challenge.text.trim();
    if (challengeHex.isEmpty) {
      setState(() => _error = '请输入或生成挑战');
      return;
    }
    try {
      final key = api.yubikeyChallenge(slot: _slot, challengeHex: challengeHex);
      final record = _recordFor(_path);
      await widget.controller.openWithYubiKey(
        _path!,
        _password.text,
        record?.keyfilePath,
        key,
        challengeHex: challengeHex,
        slot: _slot,
      );
      if (mounted && widget.controller.isUnlocked) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _error = widget.controller.error ?? '解锁失败：密码或 YubiKey 响应不匹配';
        _status = null;
      });
      widget.controller.clearError();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    }
  }

  Future<void> _enroll() async {
    final challengeHex = _challenge.text.trim();
    if (challengeHex.isEmpty) {
      setState(() => _error = '请输入或生成挑战');
      return;
    }
    if (!widget.controller.isUnlocked) return;
    final ok = await widget.controller.enrollYubiKey(_slot, challengeHex);
    if (!mounted) return;
    setState(() {
      _databases = widget.controller.databases;
      _error = ok ? null : (widget.controller.error ?? '启用失败');
      _status = ok ? '当前密码库已启用 YubiKey 保护，下次解锁需使用相同挑战。' : null;
    });
    if (!ok) widget.controller.clearError();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.security_rounded, size: 20),
          SizedBox(width: 10),
          Text('YubiKey 解锁'),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_devices.isEmpty ? scheme.errorContainer : scheme.primaryContainer).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _devices.isEmpty
                      ? '未检测到 YubiKey（请插入设备并确认 HID 权限）'
                      : '已检测到 ${_devices.length} 个 YubiKey：${_devices.map((d) => d.product).join(', ')}',
                  style: TextStyle(fontSize: 12, color: _devices.isEmpty ? scheme.onErrorContainer : scheme.onPrimaryContainer),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _path,
                decoration: const InputDecoration(labelText: '密码库'),
                items: _databases
                    .map((d) => DropdownMenuItem(value: d.path, child: Text(d.name, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) => setState(() {
                  _path = v;
                  _error = null;
                  _status = null;
                  _applyRecord();
                }),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _slot,
                      decoration: const InputDecoration(labelText: 'HMAC-SHA1 槽位'),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('Slot 1 (短触摸)')),
                        DropdownMenuItem(value: 2, child: Text('Slot 2 (长触摸)')),
                      ],
                      onChanged: (v) => setState(() => _slot = v ?? 1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: _selectedEnrolled ? '已登记的挑战不可更改' : '生成新挑战',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _selectedEnrolled
                        ? null
                        : () => setState(() {
                              _challenge.text = api.yubikeyNewChallenge();
                              _status = null;
                              _error = null;
                            }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _challenge,
                readOnly: _selectedEnrolled,
                decoration: InputDecoration(
                  labelText: 'Challenge（十六进制）',
                  helperText: _selectedEnrolled ? '该库已登记固定挑战，解锁时必须使用相同值' : null,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: '主密码（若库同时需要密码）'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_error!, style: TextStyle(fontSize: 11, color: scheme.error)),
                ),
              if (_status != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_status!, style: TextStyle(fontSize: 11, color: scheme.primary)),
                ),
              const SizedBox(height: 12),
              if (widget.controller.isUnlocked)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: widget.controller.busy ? null : _enroll,
                    icon: const Icon(Icons.add_moderator_outlined, size: 18),
                    label: const Text('为当前打开的库启用 YubiKey'),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '说明：启用时会把当前挑战对应的 YubiKey HMAC-SHA1 响应作为额外密钥组件，并立即重新加密保存当前库。挑战会与库一起记住，解锁时需使用同一 YubiKey 与同一挑战。',
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: widget.controller.busy ? null : _unlock,
          child: const Text('用 YubiKey 解锁'),
        ),
      ],
    );
  }
}
