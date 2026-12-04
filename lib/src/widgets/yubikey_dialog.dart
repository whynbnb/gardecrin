import 'package:material_ui/material_ui.dart';

import '../platform/vault_registry.dart';
import '../rust/api.dart' as api;
import '../state.dart';

/// YubiKey HMAC-SHA1 challenge-response unlock.
///
/// The user picks a registered database, a slot, and a challenge. The
/// YubiKey response is used as an additional key component to decrypt the
/// database (matching KeePassXC's challenge-response behaviour).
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

  @override
  void initState() {
    super.initState();
    _devices = api.yubikeyList();
    _databases = widget.controller.databases;
    if (_databases.isNotEmpty) _path = _databases.first.path;
    _challenge.text = api.yubikeyNewChallenge();
  }

  @override
  void dispose() {
    _challenge.dispose();
    _password.dispose();
    super.dispose();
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
    try {
      final key = api.yubikeyChallenge(slot: _slot, challengeHex: _challenge.text.trim());
      final record = widget.controller.databases.cast<VaultRecord?>().firstWhere(
        (r) => r?.path == _path,
        orElse: () => null,
      );
      await widget.controller.openWithYubiKey(
        _path!,
        _password.text,
        record?.keyfilePath,
        key,
      );
      if (mounted && widget.controller.isUnlocked) Navigator.pop(context);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    }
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
        width: 480,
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
                onChanged: (v) => setState(() => _path = v),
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
                    tooltip: '生成新挑战',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () => setState(() => _challenge.text = api.yubikeyNewChallenge()),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _challenge,
                decoration: const InputDecoration(labelText: 'Challenge（十六进制）'),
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
              const SizedBox(height: 8),
              Text(
                '说明：该库必须使用相同的 YubiKey 响应作为额外密钥创建，或已用挑战响应方式配置。',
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
