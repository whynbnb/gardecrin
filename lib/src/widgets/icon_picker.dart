import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// KeePass standard icon ids mapped to close Material icons.
const Map<int, IconData> kStandardIcons = {
  0: Icons.key_rounded,
  1: Icons.home_rounded,
  2: Icons.work_rounded,
  3: Icons.credit_card_rounded,
  4: Icons.mail_rounded,
  5: Icons.folder_rounded,
  6: Icons.lock_rounded,
  7: Icons.person_rounded,
  8: Icons.business_rounded,
  9: Icons.event_rounded,
  10: Icons.code_rounded,
  11: Icons.camera_alt_rounded,
  12: Icons.confirmation_number_rounded,
  13: Icons.contacts_rounded,
  14: Icons.history_rounded,
  15: Icons.security_rounded,
  16: Icons.network_check_rounded,
  17: Icons.terminal_rounded,
  18: Icons.account_circle_rounded,
  19: Icons.desktop_windows_rounded,
  20: Icons.public_rounded,
  21: Icons.chat_rounded,
  22: Icons.phone_rounded,
  23: Icons.smartphone_rounded,
  24: Icons.tablet_rounded,
  25: Icons.computer_rounded,
  26: Icons.email_rounded,
  27: Icons.message_rounded,
  28: Icons.groups_rounded,
  29: Icons.star_rounded,
  30: Icons.favorite_rounded,
  31: Icons.flag_rounded,
  32: Icons.bookmark_rounded,
  33: Icons.help_outline_rounded,
  34: Icons.info_outline_rounded,
  35: Icons.warning_amber_rounded,
  36: Icons.power_settings_new_rounded,
  37: Icons.settings_rounded,
  38: Icons.tune_rounded,
  39: Icons.build_rounded,
  40: Icons.design_services_rounded,
  41: Icons.palette_rounded,
  42: Icons.photo_library_rounded,
  43: Icons.music_note_rounded,
  44: Icons.play_circle_outline_rounded,
  45: Icons.sports_soccer_rounded,
  46: Icons.shopping_cart_rounded,
  47: Icons.monetization_on_rounded,
  48: Icons.folder_special_rounded,
  49: Icons.delete_rounded,
  50: Icons.loop_rounded,
  51: Icons.print_rounded,
  52: Icons.archive_rounded,
  53: Icons.cloud_rounded,
  54: Icons.download_rounded,
  55: Icons.upload_rounded,
  56: Icons.search_rounded,
  57: Icons.calculate_rounded,
  58: Icons.date_range_rounded,
  59: Icons.edit_rounded,
  60: Icons.format_list_bulleted_rounded,
  61: Icons.view_list_rounded,
  62: Icons.dashboard_rounded,
  63: Icons.extension_rounded,
  64: Icons.rocket_launch_rounded,
  65: Icons.science_rounded,
  66: Icons.psychology_rounded,
  67: Icons.health_and_safety_rounded,
  68: Icons.vpn_key_rounded,
};

IconData iconForId(int id) => kStandardIcons[id] ?? Icons.key_rounded;

/// Dialog for choosing a standard or custom icon for an entry.
class IconPickerDialog extends StatefulWidget {
  final VaultController controller;
  final int currentIconId;
  final String? currentCustomUuid;

  const IconPickerDialog({
    super.key,
    required this.controller,
    required this.currentIconId,
    this.currentCustomUuid,
  });

  @override
  State<IconPickerDialog> createState() => _IconPickerDialogState();
}

class _IconPickerDialogState extends State<IconPickerDialog> {
  late List<api.CustomIconDto> _custom;

  @override
  void initState() {
    super.initState();
    _custom = widget.controller.customIcons();
  }

  Future<void> _addCustom() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png'],
      withData: true,
    );
    final file = result?.files.single;
    if (file?.bytes == null) return;
    final uuid = await widget.controller.addCustomIcon(file!.bytes!);
    if (uuid.isNotEmpty) {
      setState(() => _custom = widget.controller.customIcons());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('选择图标'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('标准图标', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = (constraints.maxWidth / 48).floor().clamp(5, 8);
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                    ),
                    itemCount: kStandardIcons.length,
                    itemBuilder: (context, index) {
                      final id = kStandardIcons.keys.elementAt(index);
                      final selected = widget.currentCustomUuid == null && widget.currentIconId == id;
                      return InkWell(
                        onTap: () => Navigator.pop(context, (id, null)),
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.4)),
                          ),
                          child: Icon(iconForId(id), size: 20, color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('自定义图标', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
                  const Spacer(),
                  TextButton.icon(onPressed: _addCustom, icon: const Icon(Icons.add, size: 16), label: const Text('添加 PNG')),
                ],
              ),
              if (_custom.isEmpty)
                Text('暂无自定义图标', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant))
              else
                Wrap(
                  spacing: 8,
                  children: [
                    for (final icon in _custom)
                      GestureDetector(
                        onTap: () => Navigator.pop(context, (null, icon.uuid)),
                        child: Container(
                          width: 40,
                          height: 40,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: widget.currentCustomUuid == icon.uuid ? scheme.primaryContainer : scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: widget.currentCustomUuid == icon.uuid ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.4)),
                          ),
                          child: Image.memory(
                            base64Decode(icon.dataB64),
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                Icon(Icons.broken_image_outlined, size: 18, color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      ],
    );
  }
}
