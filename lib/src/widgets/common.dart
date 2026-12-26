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
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message!,
              style: TextStyle(fontSize: 12, color: scheme.onErrorContainer),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 17),
              onPressed: onDismiss,
              color: scheme.onErrorContainer,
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
    this.icon = Icons.text_fields_rounded,
    this.onTap,
  });

  @override
  State<CopyableField> createState() => _CopyableFieldState();
}

class _CopyableFieldState extends State<CopyableField> {
  late bool _visible;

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
      SnackBar(
        content: Text('已复制：${widget.label}'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final display = _visible || widget.value.isEmpty
        ? widget.value
        : '•' * (widget.value.length > 24 ? 24 : widget.value.length);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(widget.icon, size: 18, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 5),
                      SelectableText(
                        display.isEmpty ? '—' : display,
                        maxLines: widget.multiline ? null : 1,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurface,
                          fontFamily: _visible && widget.secret ? 'monospace' : null,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.secret)
                  IconButton(
                    tooltip: _visible ? '隐藏' : '显示',
                    icon: Icon(_visible ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                    onPressed: () => setState(() => _visible = !_visible),
                  ),
                IconButton(
                  tooltip: '复制',
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  onPressed: _copy,
                ),
              ],
            ),
          ),
        ),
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

/// Password prompt dialog that owns its TextEditingController for the whole
/// route lifetime (disposing right after showDialog returns crashes the exit
/// transition). Optionally offers a single-prompt biometric unlock button.
Future<String?> showPasswordPrompt(
  BuildContext context, {
  required String title,
  String label = '主密码',
  IconData icon = Icons.password_outlined,
  String? helperText,
  bool autofocus = true,
  String confirmLabel = '解锁',
  String? biometricLabel,
  Future<String?> Function()? onBiometric,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PasswordPromptDialog(
      title: title,
      label: label,
      icon: icon,
      helperText: helperText,
      autofocus: autofocus,
      confirmLabel: confirmLabel,
      biometricLabel: biometricLabel,
      onBiometric: onBiometric,
    ),
  );
}

class _PasswordPromptDialog extends StatefulWidget {
  final String title;
  final String label;
  final IconData icon;
  final String? helperText;
  final bool autofocus;
  final String confirmLabel;
  final String? biometricLabel;
  final Future<String?> Function()? onBiometric;

  const _PasswordPromptDialog({
    required this.title,
    required this.label,
    required this.icon,
    required this.helperText,
    required this.autofocus,
    required this.confirmLabel,
    required this.biometricLabel,
    required this.onBiometric,
  });

  @override
  State<_PasswordPromptDialog> createState() => _PasswordPromptDialogState();
}

class _PasswordPromptDialogState extends State<_PasswordPromptDialog> {
  final _controller = TextEditingController();
  bool _biometricBusy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runBiometric() async {
    final action = widget.onBiometric;
    if (action == null || _biometricBusy) return;
    setState(() => _biometricBusy = true);
    final secret = await action();
    if (!mounted) return;
    setState(() => _biometricBusy = false);
    if (secret != null) Navigator.pop(context, secret);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            obscureText: true,
            autofocus: widget.autofocus,
            decoration: InputDecoration(
              labelText: widget.label,
              prefixIcon: Icon(widget.icon),
            ),
            onSubmitted: (value) => Navigator.pop(context, value),
          ),
          if (widget.helperText != null) ...[
            const SizedBox(height: 8),
            Text(widget.helperText!, style: const TextStyle(fontSize: 11)),
          ],
          if (widget.biometricLabel != null && widget.onBiometric != null)
            TextButton.icon(
              onPressed: _biometricBusy ? null : _runBiometric,
              icon: _biometricBusy
                  ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.fingerprint_rounded, size: 18),
              label: Text(widget.biometricLabel!),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
