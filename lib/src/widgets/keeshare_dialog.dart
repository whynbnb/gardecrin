import 'package:material_ui/material_ui.dart';

import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';

/// KeeShare: export a group as a standalone KDBX and import shared KDBX
/// groups into the current database.
class KeeShareDialog extends StatelessWidget {
  final VaultController controller;

  const KeeShareDialog({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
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
              onPressed: () async {
                final uuid = c.selectedGroupUuid;
                if (uuid == null) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先选择一个分组')));
                  return;
                }
                final path = await AppPaths.pickDatabaseSave(fileName: 'shared-group');
                if (path == null) return;
                final passwordController = TextEditingController();
                final pw = await showDialog<String>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('共享文件密码'),
                    content: TextField(controller: passwordController, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: '密码')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(context, passwordController.text), child: const Text('导出')),
                    ],
                  ),
                );
                if (pw == null) return;
                await api.exportGroup(id: c.activeId!, groupUuid: uuid, path: path, password: pw);
                await c.loadEntries();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('分组已导出')));
                }
              },
              child: const Text('导出当前分组'),
            ),
            const Divider(height: 28),
            Text('导入共享分组', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
            const SizedBox(height: 6),
            Text('把共享 .kdbx 作为一个新分组导入到当前库。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () async {
                final path = await AppPaths.pickDatabase();
                if (path == null) return;
                final passwordController = TextEditingController();
                final pw = await showDialog<String>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('共享文件密码'),
                    content: TextField(controller: passwordController, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: '密码')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(context, passwordController.text), child: const Text('导入')),
                    ],
                  ),
                );
                if (pw == null) return;
                await api.importGroup(id: c.activeId!, path: path, password: pw, keyfilePath: null);
                c.groups = api.listGroups(id: c.activeId!);
                await c.loadEntries();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('共享分组已导入')));
                }
              },
              child: const Text('导入共享文件'),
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
