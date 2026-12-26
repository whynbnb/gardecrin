import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../branding.dart';

Future<void> showGardecrinAbout(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const GardecrinAboutDialog(),
  );
}

class GardecrinAboutDialog extends StatelessWidget {
  const GardecrinAboutDialog({super.key});

  Future<void> _openUpstream(BuildContext context) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(appUpstreamUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!context.mounted) return;
    if (!opened) {
      await Clipboard.setData(const ClipboardData(text: appUpstreamUrl));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('无法打开浏览器，已复制上游地址'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _copyUpstream(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: appUpstreamUrl));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制上游地址'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showLicenses(BuildContext context) {
    showLicensePage(
      context: context,
      applicationName: appDisplayName,
      applicationVersion: 'v$appVersion ($appBuild)',
      applicationLegalese: '© 2026 Gardecrin contributors\n$appLicenseId · $appLicenseName\n$appUpstreamUrl',
      applicationIcon: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          'assets/icon/gardecrin.png',
          width: 48,
          height: 48,
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset(
                      'assets/icon/gardecrin.png',
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appDisplayName,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '版本 $appVersion (build $appBuild)',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          appTagline,
                          style: TextStyle(fontSize: 12, color: scheme.primary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                appDescription,
                style: TextStyle(fontSize: 13, height: 1.5, color: scheme.onSurface),
              ),
              const SizedBox(height: 14),
              _AboutCard(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.link_rounded, size: 18, color: scheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '上游仓库',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      appUpstreamUrl,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.primary,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => _openUpstream(context),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('打开仓库'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _copyUpstream(context),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('复制地址'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _AboutCard(
                child: Column(
                  children: [
                    _AboutDetailRow(
                      icon: Icons.description_outlined,
                      label: '开源协议',
                      value: '$appLicenseId · $appLicenseName',
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _showLicenses(context),
                        icon: const Icon(Icons.gavel_rounded, size: 16),
                        label: const Text('查看完整开源许可证'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _AboutCard(
                child: Column(
                  children: [
                    _AboutDetailRow(
                      icon: Icons.auto_awesome_outlined,
                      label: '开发方式',
                      value: appVibeCredit,
                    ),
                    const SizedBox(height: 10),
                    _AboutDetailRow(
                      icon: Icons.layers_outlined,
                      label: '技术架构',
                      value: 'Flutter UI · Rust 核心（flutter_rust_bridge 2.13.0）',
                    ),
                    const SizedBox(height: 10),
                    const _AboutDetailRow(
                      icon: Icons.folder_zip_outlined,
                      label: '兼容格式',
                      value: 'KDBX 3.1 / 4.x · AES / ChaCha20 / Twofish',
                    ),
                    const SizedBox(height: 10),
                    const _AboutDetailRow(
                      icon: Icons.devices_outlined,
                      label: '支持平台',
                      value: 'Windows · macOS · Linux · Android · iOS',
                    ),
                    const SizedBox(height: 10),
                    const _AboutDetailRow(
                      icon: Icons.block_outlined,
                      label: '未支持',
                      value: 'Web · 浏览器集成 / 自动填充 / passkeys',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _AboutCard({required this.child, this.padding = const EdgeInsets.all(12)});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: child,
    );
  }
}

class _AboutDetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _AboutDetailRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 17, color: scheme.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurface),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
