import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../rust/api.dart' as api;

String fieldValue(api.EntryDetail entry, String key) {
  for (final f in entry.fields) {
    if (f.key == key) return f.value;
  }
  return '';
}

class ErrorBanner extends StatelessWidget {
  final String? message;
  final VoidCallback? onDismiss;

  const ErrorBanner({super.key, this.message, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    if (message == null || message!.isEmpty) return const SizedBox.shrink();
    return Container(
      color: Theme.of(context).colorScheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: Theme.of(context).colorScheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message!,
              style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: onDismiss,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
        ],
      ),
    );
  }
}

class CopyableField extends StatefulWidget {
  final String label;
  final String value;
  final bool secret;
  final bool multiline;
  final IconData icon;
  final VoidCallback? onTap;

  const CopyableField({
    super.key,
    required this.label,
    required this.value,
    this.secret = false,
    this.multiline = false,
    this.icon = Icons.text_fields,
    this.onTap,
  });

  @override
  State<CopyableField> createState() => _CopyableFieldState();
}

class _CopyableFieldState extends State<CopyableField> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _visible = !widget.secret;
  }

  @override
  void didUpdateWidget(CopyableField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _visible = !widget.secret;
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制：${widget.label}'), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final display = _visible || widget.value.isEmpty
        ? widget.value
        : '•' * (widget.value.length > 24 ? 24 : widget.value.length);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(widget.icon, size: 20),
        title: Text(
          widget.label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            display,
            maxLines: widget.multiline ? null : 1,
            overflow: widget.multiline ? null : TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamily: _visible && widget.secret ? 'monospace' : null,
                ),
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.secret)
              IconButton(
                tooltip: _visible ? '隐藏' : '显示',
                icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _visible = !_visible),
              ),
            IconButton(tooltip: '复制', icon: const Icon(Icons.copy), onPressed: _copy),
          ],
        ),
        onTap: widget.onTap,
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
      child: Row(
        children: [
          Text(text, style: Theme.of(context).textTheme.titleSmall),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
