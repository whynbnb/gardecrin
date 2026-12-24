import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// FreeDesktop Secret Service sync (Linux). Exports database credentials to
/// the system keyring via secret-tool, and clears them again.
class SecretServiceDialog extends StatefulWidget {
  final VaultController controller;

  const SecretServiceDialog({super.key, required this.controller});

  @override
  State<SecretServiceDialog> createState() => _SecretServiceDialogState();
}

class _SecretServiceDialogState extends State<SecretServiceDialog> {
  String? _error;
  String? _status;
  bool _busy = false;

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      final message = await action();
      if (!mounted) return;
      setState(() => _status = message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final available = api.secretServiceAvailable();
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.vpn_lock_rounded, size: 20),
          SizedBox(width: 10),
          Text('Secret Service 同步'),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (available ? scheme.primaryContainer : scheme.errorContainer).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                available
                    ? '检测到 Secret Service 工具（secret-tool），可与系统钥匙串同步。'
                    : '当前平台不可用（需要 Linux 并安装 libsecret-tools）。',
                style: TextStyle(fontSize: 12, color: available ? scheme.onPrimaryContainer : scheme.onErrorContainer),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '导出会把库中所有非空密码以 service=dev.gardecrin 写入系统钥匙串，供 GNOME 等应用通过 Secret Service 读取（已删除的回收站条目不导出）。',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: available && !_busy
                        ? () => _run(() async {
                              final result = await api.secretServiceExport(id: widget.controller.activeId!);
                              return '导出完成：${result.exported} 项，失败 ${result.failed} 项';
                            })
                        : null,
                    child: const Text('导出到钥匙串'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: available && !_busy
                        ? () => _run(() async {
                              final n = api.secretServiceClear();
                              return '已发送清除请求（$n）';
                            })
                        : null,
                    child: const Text('清除'),
                  ),
                ),
              ],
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
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}
