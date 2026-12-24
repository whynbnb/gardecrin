import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// SSH Agent integration: load SSH private keys from database attachments
/// into the running ssh-agent and remove them again.
class SshAgentDialog extends StatefulWidget {
  final VaultController controller;

  const SshAgentDialog({super.key, required this.controller});

  @override
  State<SshAgentDialog> createState() => _SshAgentDialogState();
}

class _SshAgentDialogState extends State<SshAgentDialog> {
  late bool _available;
  late List<api.SshKeyInfo> _keys;
  late List<String> _loaded;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _error = null;
      try {
        _available = api.sshAgentAvailable();
        _keys = _available ? api.listSshKeys(id: widget.controller.activeId!) : [];
        _loaded = _available ? api.sshAgentIdentities() : [];
      } catch (e) {
        _available = false;
        _keys = [];
        _loaded = [];
        _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      }
    });
  }

  Future<void> _loadKey(api.SshKeyInfo key) async {
    String? error;
    try {
      await api.sshAgentAdd(
        id: widget.controller.activeId!,
        entryUuid: key.entryUuid,
        attachment: key.attachment,
      );
    } catch (e) {
      error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
    }
    if (!mounted) return;
    _refresh();
    if (error != null) setState(() => _error = error);
  }

  Future<void> _removeKey(api.SshKeyInfo key) async {
    String? error;
    try {
      await api.sshAgentRemove(publicBlobHex: key.publicBlob);
    } catch (e) {
      error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
    }
    if (!mounted) return;
    _refresh();
    if (error != null) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.key_rounded, size: 20),
          SizedBox(width: 10),
          Text('SSH Agent'),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (_available ? scheme.primaryContainer : scheme.errorContainer).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    _available ? Icons.check_circle_outline : Icons.error_outline,
                    size: 18,
                    color: _available ? scheme.onPrimaryContainer : scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _available
                          ? '检测到 SSH Agent（SSH_AUTH_SOCK 可用）'
                          : '未检测到 SSH Agent（请确认 SSH_AUTH_SOCK 已设置）',
                      style: TextStyle(fontSize: 12, color: _available ? scheme.onPrimaryContainer : scheme.onErrorContainer),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.refresh, size: 18), onPressed: _refresh),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text('库中的 SSH 私钥附件', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
            const SizedBox(height: 6),
            if (!_available)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('SSH Agent 不可用')),
              )
            else if (_keys.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('库中没有可被识别的 SSH 私钥附件')),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _keys.length,
                  itemBuilder: (context, index) {
                    final key = _keys[index];
                    final loaded = _loaded.any((c) => c.contains(key.entryUuid));
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.vpn_key_outlined, size: 18),
                      title: Text('${key.entryTitle} / ${key.attachment}', style: const TextStyle(fontSize: 13)),
                      subtitle: Text(key.fingerprint, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                      trailing: loaded
                          ? TextButton(
                              onPressed: () => _removeKey(key),
                              child: const Text('卸载'),
                            )
                          : FilledButton.tonal(
                              onPressed: () => _loadKey(key),
                              child: const Text('加载'),
                            ),
                    );
                  },
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(fontSize: 11, color: scheme.error)),
              ),
            const SizedBox(height: 8),
            Text(
              '提示：将 OpenSSH 私钥（如 id_ed25519）作为附件添加到条目即可在此加载。锁定密码库不会自动卸载密钥，请手动卸载。',
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}
