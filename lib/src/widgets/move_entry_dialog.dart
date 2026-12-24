import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// Lets the user move the current entry to another group.
class MoveEntryDialog extends StatelessWidget {
  final VaultController controller;
  final api.EntryDetail entry;

  const MoveEntryDialog({super.key, required this.controller, required this.entry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.move_down_rounded, size: 20),
          SizedBox(width: 10),
          Text('移动条目'),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 380),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: controller.groups.where((g) => g.uuid != controller.meta?.recycleBinUuid).length,
            itemBuilder: (context, index) {
              final group = controller.groups
                  .where((g) => g.uuid != controller.meta?.recycleBinUuid)
                  .elementAt(index);
              final active = group.uuid == entry.groupUuid;
              return ListTile(
                leading: Icon(
                  group.depth == 0 ? Icons.folder_special_outlined : Icons.folder_outlined,
                  size: 18,
                  color: active ? scheme.primary : scheme.onSurfaceVariant,
                ),
                title: Padding(
                  padding: EdgeInsets.only(left: group.depth * 10.0),
                  child: Text(group.name),
                ),
                trailing: active ? const Icon(Icons.check_rounded) : null,
                onTap: () async {
                  if (!active) await controller.moveEntry(entry.uuid, group.uuid);
                  if (context.mounted) Navigator.pop(context);
                },
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      ],
    );
  }
}
