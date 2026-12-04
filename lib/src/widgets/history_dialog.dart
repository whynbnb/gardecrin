import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// Shows the stored history snapshots of an entry and lets the user restore
/// one. Rust keeps the current state in history when restoring is applied.
class HistoryDialog extends StatelessWidget {
  final VaultController controller;
  final api.EntryDetail entry;

  const HistoryDialog({super.key, required this.controller, required this.entry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final history = controller.getHistory(entry.uuid);
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.history_rounded, size: 20),
          SizedBox(width: 10),
          Text('历史版本'),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: history.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: Text('该条目还没有历史版本')),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: ListView.builder(
                  itemCount: history.length,
                  itemBuilder: (context, index) {
                    // Newest first.
                    final snapshot = history[history.length - 1 - index];
                    final originalIndex = history.length - 1 - index;
                    final title = _field(snapshot, 'Title');
                    final password = _field(snapshot, 'Password');
                    final modified = snapshot.modified;
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: scheme.secondaryContainer,
                          child: Icon(Icons.restore_rounded, size: 18, color: scheme.onSecondaryContainer),
                        ),
                        title: Text(title.isEmpty ? '(无标题)' : title),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (modified.isNotEmpty)
                              Text(modified, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                            if (password.isNotEmpty)
                              Text('密码：${'•' * password.length.clamp(0, 12)}',
                                  style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                          ],
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () => _restore(context, originalIndex),
                          child: const Text('恢复'),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }

  String _field(api.EntryDetail detail, String key) {
    for (final f in detail.fields) {
      if (f.key == key) return f.value;
    }
    return '';
  }

  Future<void> _restore(BuildContext context, int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复历史版本'),
        content: const Text('当前条目内容会被该历史快照覆盖，确定继续？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('恢复')),
        ],
      ),
    );
    if (confirmed != true) return;
    await controller.restoreHistory(entry.uuid, index);
    if (context.mounted) Navigator.pop(context);
  }
}
