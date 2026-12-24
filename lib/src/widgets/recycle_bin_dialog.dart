import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// Browse the recycle bin, restore entries to a group, or empty it permanently.
class RecycleBinDialog extends StatefulWidget {
  final VaultController controller;

  const RecycleBinDialog({super.key, required this.controller});

  @override
  State<RecycleBinDialog> createState() => _RecycleBinDialogState();
}

class _RecycleBinDialogState extends State<RecycleBinDialog> {
  late List<api.EntryRow> _entries;
  bool _disabled = false;

  @override
  void initState() {
    super.initState();
    _disabled = widget.controller.meta?.recycleBinEnabled == false;
    _entries = _disabled ? const [] : widget.controller.getRecycleBin();
  }

  void _refresh() {
    setState(() {
      _disabled = widget.controller.meta?.recycleBinEnabled == false;
      _entries = _disabled ? const [] : widget.controller.getRecycleBin();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.delete_sweep_rounded, size: 20),
          SizedBox(width: 10),
          Text('回收站'),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '删除的条目和分组保存在这里，可恢复到任意分组。',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            if (_disabled)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: Text('回收站已禁用，可在「数据库维护」中重新启用')),
              )
            else if (_entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: Text('回收站为空')),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _entries.length,
                  itemBuilder: (context, index) {
                    final row = _entries[index];
                    return ListTile(
                      leading: const Icon(Icons.restore_from_trash_rounded),
                      title: Text(row.title.isEmpty ? '(无标题)' : row.title),
                      subtitle: Text(row.username, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                      trailing: FilledButton.tonal(
                        onPressed: () => _restore(row),
                        child: const Text('还原'),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (_entries.isNotEmpty)
          TextButton(
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('清空回收站'),
                  content: const Text('回收站中的所有内容将被永久删除，无法恢复。确定继续？'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
                  ],
                ),
              );
              if (confirmed == true) {
                await widget.controller.emptyRecycleBin();
                _refresh();
              }
            },
            child: const Text('清空回收站'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }

  Future<void> _restore(api.EntryRow row) async {
    // Exclude the recycle bin itself (by UUID; its name is user-editable).
    final binUuid = widget.controller.meta?.recycleBinUuid;
    final groups = widget.controller.groups
        .where((g) => g.uuid != binUuid && g.name != 'Recycle Bin')
        .toList();
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('还原到分组'),
        children: [
          for (final group in groups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, group.uuid),
              child: Padding(
                padding: EdgeInsets.only(left: group.depth * 10.0),
                child: Text(group.name),
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    await widget.controller.restoreFromRecycle(row.uuid, chosen);
    _refresh();
  }
}
