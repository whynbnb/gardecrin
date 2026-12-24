import 'package:material_ui/material_ui.dart';

/// Prominent warning + explicit checkbox confirmation before creating or
/// changing a vault to use an empty master password. Empty passwords are only
/// allowed after the user acknowledges the risk here.
class EmptyPasswordWarning extends StatefulWidget {
  final bool withKeyfile;
  final bool changing;

  const EmptyPasswordWarning({super.key, this.withKeyfile = false, this.changing = false});

  @override
  State<EmptyPasswordWarning> createState() => _EmptyPasswordWarningState();
}

class _EmptyPasswordWarningState extends State<EmptyPasswordWarning> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = widget.changing
        ? (widget.withKeyfile ? '将主密码改为空（仅密钥文件保护）？' : '将主密码改为空？')
        : (widget.withKeyfile ? '仅用密钥文件保护密码库？' : '创建无密码密码库？');
    final warning = widget.changing
        ? (widget.withKeyfile
            ? '修改后主密码为空，密码库将只靠密钥文件保护。任何拿到该密钥文件的人都能直接打开你的全部密码。'
            : '修改后主密码为空且没有密钥文件，密码库文件将不设任何保护。任何拿到 .kdbx 文件的人都能直接读取你的全部密码。')
        : (widget.withKeyfile
            ? '主密码为空，密码库将只靠密钥文件保护。任何拿到该密钥文件的人都能直接打开你的全部密码。'
            : '主密码为空且没有密钥文件，密码库文件将不设任何保护。任何拿到 .kdbx 文件的人都能直接读取你的全部密码。');
    return AlertDialog(
      icon: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.warning_amber_rounded, color: scheme.onErrorContainer, size: 30),
      ),
      title: Text(
        title,
        style: TextStyle(color: scheme.error, fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.errorContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
              ),
              child: Text(
                warning,
                style: TextStyle(fontSize: 13, color: scheme.onErrorContainer, height: 1.5),
              ),
            ),
            const SizedBox(height: 14),
            Text('继续之前请确认：', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            Text('• 你已理解上述风险，并自行承担后果', style: TextStyle(fontSize: 12, color: scheme.onSurface)),
            Text('• 这台设备和保存位置由你掌控', style: TextStyle(fontSize: 12, color: scheme.onSurface)),
            const SizedBox(height: 14),
            CheckboxListTile(
              value: _checked,
              contentPadding: EdgeInsets.zero,
              onChanged: (v) => setState(() => _checked = v ?? false),
              title: Text(
                widget.changing ? '我已知晓风险，仍要改为空密码' : '我已知晓风险，仍要创建',
                style: TextStyle(fontSize: 13, color: scheme.error, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: _checked ? () => Navigator.pop(context, true) : null,
          child: Text(widget.changing ? '确认改为空密码' : '确认创建无密码库'),
        ),
      ],
    );
  }
}
