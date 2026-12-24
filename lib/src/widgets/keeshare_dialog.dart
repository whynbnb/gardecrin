import 'package:material_ui/material_ui.dart';

import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';

/// KeeShare: export a group as a standalone KDBX and import/sync shared KDBX
/// groups into the current database.
class KeeShareDialog extends StatefulWidget {
  final VaultController controller;

  const KeeShareDialog({super.key, required this.controller});

  @override
  State<KeeShareDialog> createState() => _KeeShareDialogState();
}

class _KeeShareDialogState extends State<KeeShareDialog> {
  String? _error;
  String? _status;
  bool _busy = false;

  Future<String?> _askSharePassword(String action) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('共享文件密码'),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: '密码（可留空，不建议）'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: Text(action)),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _export() async {
    final c = widget.controller;
    final uuid = c.selectedGroupUuid;
    if (uuid == null) {
      setState(() => _error = '请先选择一个分组');
      return;
    }
    final path = await AppPaths.pickDatabaseSave(fileName: 'shared-group');
    if (path == null) return;
    final pw = await _askSharePassword('导出');
    if (pw == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      await api.exportGroup(id: c.activeId!, groupUuid: uuid, path: path, password: pw);
      if (!mounted) return;
      setState(() => _status = '分组已导出到共享文件');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final c = widget.controller;
    final path = await AppPaths.pickDatabase();
    if (path == null) return;
    final pw = await _askSharePassword('导入');
    if (pw == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      await api.importGroup(id: c.activeId!, path: path, password: pw, keyfilePath: null);
      c.groups = api.listGroups(id: c.activeId!);
      await c.loadEntries();
      if (!mounted) return;
      setState(() => _status = '共享分组已导入/同步');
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
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.group_add_rounded, size: 20),
          SizedBox(width: 10),
          Text('KeeShare 分组共享'),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('导出分组', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
            const SizedBox(height: 6),
            Text('把选中的分组（含子分组与条目）导出为独立 .kdbx 文件，可发给协作者。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: _busy ? null : _export,
              child: const Text('导出当前分组'),
            ),
            const Divider(height: 28),
            Text('导入 / 同步共享分组', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
            const SizedBox(height: 6),
            Text('把共享 .kdbx 导入为分组；同一共享分组再次导入会按 UUID 合并更新而不是重复创建。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: _busy ? null : _import,
              child: const Text('导入共享文件'),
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
