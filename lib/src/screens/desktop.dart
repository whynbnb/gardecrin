import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/biometric.dart';
import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/empty_password_warning.dart';
import '../widgets/entry_detail_view.dart';
import '../widgets/entry_editor.dart';
import '../widgets/keeshare_dialog.dart';
import '../widgets/health_dialog.dart';
import '../widgets/maintenance_dialog.dart';
import '../widgets/recycle_bin_dialog.dart';
import '../widgets/secret_service_dialog.dart';
import '../widgets/ssh_agent_dialog.dart';
import '../widgets/yubikey_dialog.dart';
import '../widgets/vault_switch.dart';

class DesktopShell extends StatefulWidget {
  final VaultController controller;

  const DesktopShell({super.key, required this.controller});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => widget.controller.search(_search.text));
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _focusSearch() {
    _searchFocus.requestFocus();
    _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
  }

  Future<void> _newEntry() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EntryEditorPage(controller: widget.controller)),
    );
  }

  Future<void> _settings() async {
    await showDialog(
      context: context,
      builder: (_) => SettingsDialog(controller: widget.controller),
    );
  }

  Future<void> _switchVault() async {
    await showDialog(
      context: context,
      builder: (_) => VaultSwitchDialog(controller: widget.controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final selected = c.detail;

    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _focusSearch,
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): _focusSearch,
        },
        child: Column(
          children: [
            ErrorBanner(message: c.error, onDismiss: () => c.clearError()),
              _TopBar(
                controller: c,
                search: _search,
                searchFocus: _searchFocus,
                onSettings: _settings,
                onSwitchVault: _switchVault,
              ),
              Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 1180;
                    final groupWidth = compact ? 210.0 : 252.0;
                    final listWidth = compact ? 340.0 : 420.0;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: groupWidth,
                          child: _GroupPane(controller: c),
                        ),
                        Container(width: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
                        SizedBox(
                          width: listWidth,
                          child: _EntryPane(controller: c, onNew: _newEntry),
                        ),
                        Container(width: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
                        Expanded(
                          child: selected == null
                              ? const _EmptyDetail()
                              : EntryDetailView(controller: c, entry: selected, embedded: true),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final VaultController controller;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback onSettings;
  final VoidCallback onSwitchVault;

  const _TopBar({
    required this.controller,
    required this.search,
    required this.searchFocus,
    required this.onSettings,
    required this.onSwitchVault,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final vault = controller.vaults.isEmpty ? null : controller.vaults.first;
    final meta = controller.meta;

    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      color: scheme.surface,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.lock_rounded, color: scheme.onPrimaryContainer, size: 21),
          ),
          const SizedBox(width: 12),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                vault?.name ?? 'Gardecrin',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  vault?.version ?? '',
                  vault?.cipher ?? '',
                  '${vault?.entryCount ?? 0} 个条目',
                ].where((v) => v.isNotEmpty).join(' · '),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(width: 32),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: TextField(
                  controller: search,
                  focusNode: searchFocus,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: '搜索：标题、用户名、标签…（支持 title: / user: / tag: / url: / notes:）',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: search.text.isEmpty
                        ? Align(
                            widthFactor: 1,
                            heightFactor: 1,
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
                                ),
                                child: Text(
                                  Platform.isMacOS ? '⌘ K' : 'Ctrl K',
                                  style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                                ),
                              ),
                            ),
                          )
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => search.clear(),
                          ),
                    isDense: true,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 32),
          if (controller.busy)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: scheme.primary),
              ),
            ),
          _ActionButton(
            icon: Icons.swap_horiz_rounded,
            tooltip: '切换密码库',
            onPressed: onSwitchVault,
          ),
          _ActionButton(
            icon: Icons.save_rounded,
            tooltip: '保存到文件',
            onPressed: controller.save,
          ),
          _ActionButton(
            icon: Icons.settings_rounded,
            tooltip: '设置',
            onPressed: onSettings,
          ),
          Container(width: 1, height: 24, color: scheme.outlineVariant.withValues(alpha: 0.7)),
          const SizedBox(width: 8),
          _ActionButton(
            icon: Icons.lock_rounded,
            tooltip: '锁定密码库',
            onPressed: controller.lock,
            filled: true,
          ),
          if (meta != null && meta.generator.isNotEmpty) const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool filled;

  const _ActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Ink(
          decoration: BoxDecoration(
            color: filled ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: IconButton(
            icon: Icon(icon, size: 20),
            color: filled ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}

class _GroupPane extends StatelessWidget {
  final VaultController controller;

  const _GroupPane({required this.controller});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 10, 12),
          child: Row(
            children: [
              Text(
                '分组',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Tooltip(
                message: '新建分组',
                child: IconButton(
                  icon: const Icon(Icons.create_new_folder_outlined, size: 19),
                  onPressed: () async {
                    final name = await _askName(context, '新建分组');
                    if (name != null) await controller.createGroup(name);
                  },
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemCount: controller.groups.length,
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemBuilder: (context, index) {
              final group = controller.groups[index];
              final selected = group.uuid == controller.selectedGroupUuid && controller.query.isEmpty;
              return _NavTile(
                selected: selected,
                icon: group.depth == 0 ? Icons.folder_special_rounded : Icons.folder_outlined,
                label: group.name,
                indent: group.depth * 14.0,
                badge: '${group.entryCount}',
                onTap: () {
                  controller.touch();
                  controller.selectGroup(group.uuid);
                },
                onSecondaryTapDown: (details) =>
                    _showGroupMenu(context, controller, group, details.globalPosition),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
          ),
          child: Row(
            children: [
              Icon(Icons.timer_outlined, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Text(
                '自动锁定 · ${controller.autoLockDelay.inMinutes} 分钟',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NavTile extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final double indent;
  final String badge;
  final VoidCallback onTap;
  final void Function(TapDownDetails)? onSecondaryTapDown;
  final VoidCallback? onLongPress;

  const _NavTile({
    required this.selected,
    required this.icon,
    required this.label,
    required this.indent,
    required this.badge,
    required this.onTap,
    this.onSecondaryTapDown,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer.withValues(alpha: 0.55) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onSecondaryTapDown: onSecondaryTapDown,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.only(left: 8 + indent, right: 10, top: 10, bottom: 10),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge,
                  style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryPane extends StatelessWidget {
  final VaultController controller;
  final VoidCallback onNew;

  const _EntryPane({required this.controller, required this.onNew});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = controller.query.isEmpty ? '全部条目' : '搜索结果';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 14, 12),
          child: Row(
            children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${controller.rows.length}',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: onNew,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: const Size(0, 36),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: controller.rows.isEmpty
              ? _EmptyList(onNew: onNew)
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  itemCount: controller.rows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 2),
                  itemBuilder: (context, index) {
                    final row = controller.rows[index];
                    final selected = controller.detail?.uuid == row.uuid;
                    return Material(
                      color: selected ? scheme.primaryContainer.withValues(alpha: 0.5) : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          controller.touch();
                          controller.openEntry(row.uuid);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: selected
                                    ? scheme.primary
                                    : scheme.surfaceContainerHighest,
                                child: Text(
                                  row.title.isEmpty ? '?' : row.title.substring(0, 1).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      row.title.isEmpty ? '(无标题)' : row.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      [row.username, row.url].where((v) => v.isNotEmpty).join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              if (row.hasTotp || row.expired) ...[
                                const SizedBox(width: 6),
                                if (row.hasTotp)
                                  Icon(Icons.timer_rounded, size: 15, color: scheme.primary),
                                if (row.expired)
                                  Icon(Icons.event_busy_rounded, size: 15, color: scheme.error),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _EmptyList extends StatelessWidget {
  final VoidCallback onNew;

  const _EmptyList({required this.onNew});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined, size: 40, color: scheme.onSurfaceVariant.withValues(alpha: 0.6)),
            const SizedBox(height: 12),
            Text(
              '这里还没有条目',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              '新建一个条目，或者换个关键词搜索',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: onNew,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新建条目'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDetail extends StatelessWidget {
  const _EmptyDetail();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Icon(Icons.key_rounded, size: 38, color: scheme.primary.withValues(alpha: 0.75)),
            ),
            const SizedBox(height: 20),
            Text(
              '选择条目查看详情',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: scheme.onSurface),
            ),
            const SizedBox(height: 8),
            Text(
              '密码、用户名、网址和一次性验证码都会显示在这里。所有解密都在本机完成。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

void _showGroupMenu(BuildContext context, VaultController controller, api.GroupNode group, Offset position) {
  showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx, position.dy),
    items: const [
      PopupMenuItem(value: 'rename', child: Text('重命名')),
      PopupMenuItem(value: 'delete', child: Text('删除')),
    ],
  ).then((action) async {
    if (action == 'rename') {
      final name = await _askName(context, '重命名分组');
      if (name != null && name.isNotEmpty) await controller.renameGroup(group.uuid, name);
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('删除分组'),
          content: Text('确定删除分组「${group.name}」及其中的条目？条目会进入回收站。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
          ],
        ),
      );
      if (confirmed == true) await controller.deleteGroup(group.uuid);
    }
  });
}

Future<String?> _askName(BuildContext context, String title) async {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: '名称')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

class SettingsDialog extends StatefulWidget {
  final VaultController controller;

  const SettingsDialog({super.key, required this.controller});

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  final _password = TextEditingController();
  final _keyfile = TextEditingController();
  final _mergePath = TextEditingController();
  final _mergePassword = TextEditingController();
  final _mergeKeyfile = TextEditingController();
  final _biometric = Biometric();
  bool _available = false;

  @override
  void initState() {
    super.initState();
    // Pre-fill the current keyfile so changing the master password does not
    // silently drop existing keyfile protection.
    _keyfile.text = widget.controller.activeKeyfilePath ?? '';
    _biometric.isAvailable.then((v) {
      if (mounted) setState(() => _available = v);
    });
  }

  @override
  void dispose() {
    _password.dispose();
    _keyfile.dispose();
    _mergePath.dispose();
    _mergePassword.dispose();
    _mergeKeyfile.dispose();
    super.dispose();
  }

  Future<void> _enableBiometric(VaultController c) async {
    final passwordController = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('启用生物识别'),
        content: TextField(
          controller: passwordController,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: '当前主密码'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, passwordController.text),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    passwordController.dispose();
    if (entered == null) return;
    final ok = await _biometric.authenticate('确认启用生物识别');
    if (!ok) return;
    final stored = await _biometric.storeSecret(entered);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(stored ? '已为当前密码启用生物识别' : '生物识别存储失败')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text('设置', style: Theme.of(context).textTheme.headlineSmall),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ErrorBanner(message: c.error, onDismiss: () => c.clearError()),
              if (c.error != null) const SizedBox(height: 8),
              _SettingsSection(
                title: '自动锁定',
                icon: Icons.timer_outlined,
                child: Wrap(
                  spacing: 8,
                  children: [1, 5, 15, 30].map((minutes) {
                    final selected = c.autoLockDelay.inMinutes == minutes;
                    return ChoiceChip(
                      label: Text('$minutes 分钟'),
                      selected: selected,
                      onSelected: (_) => setState(() {
                        c.touch();
                        c.setAutoLockDelay(Duration(minutes: minutes));
                      }),
                    );
                  }).toList(),
                ),
              ),
              _SettingsSection(
                title: 'KeeShare 分组共享',
                icon: Icons.group_add_rounded,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => KeeShareDialog(controller: c),
                    ),
                    child: const Text('导出 / 导入分组'),
                  ),
                ),
              ),
              _SettingsSection(
                title: 'Secret Service',
                icon: Icons.vpn_lock_rounded,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => SecretServiceDialog(controller: c),
                    ),
                    child: const Text('同步到系统钥匙串'),
                  ),
                ),
              ),
              _SettingsSection(
                title: 'YubiKey',
                icon: Icons.security_rounded,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => YubiKeyDialog(controller: c),
                    ),
                    child: const Text('挑战响应解锁'),
                  ),
                ),
              ),
              _SettingsSection(
                title: 'SSH Agent',
                icon: Icons.key_rounded,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => SshAgentDialog(controller: c),
                    ),
                    child: const Text('管理密钥'),
                  ),
                ),
              ),
              _SettingsSection(
                title: '数据库维护',
                icon: Icons.build_circle_outlined,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => DatabaseMaintenanceDialog(controller: c),
                    ),
                    child: const Text('信息 / 另存为 / 密钥 / 校验'),
                  ),
                ),
              ),
              _SettingsSection(
                title: '密码健康报告',
                icon: Icons.health_and_safety_rounded,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => HealthDialog(controller: c),
                    ),
                    child: const Text('生成报告'),
                  ),
                ),
              ),
              _SettingsSection(
                title: '回收站',
                icon: Icons.delete_sweep_rounded,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => RecycleBinDialog(controller: c),
                    ),
                    child: const Text('浏览与还原'),
                  ),
                ),
              ),
              _SettingsSection(
                title: '修改主密码',
                icon: Icons.password_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: '新主密码'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _keyfile,
                            decoration: const InputDecoration(labelText: '密钥文件（可选）'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: '选择密钥文件',
                          icon: const Icon(Icons.attach_file_rounded),
                          onPressed: () async {
                            final path = await AppPaths.pickKeyfile();
                            if (path != null) setState(() => _keyfile.text = path);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonal(
                        onPressed: () async {
                          final keyfile = _keyfile.text.trim().isEmpty ? null : _keyfile.text.trim();
                          if (_password.text.isEmpty) {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => EmptyPasswordWarning(withKeyfile: keyfile != null, changing: true),
                            );
                            if (confirmed != true) return;
                          }
                          await c.changePassword(_password.text, keyfile);
                          if (mounted && c.error == null) Navigator.pop(context);
                        },
                        child: const Text('应用并保存'),
                      ),
                    ),
                  ],
                ),
              ),
              if (_available)
                _SettingsSection(
                  title: '生物识别',
                  icon: Icons.fingerprint_rounded,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _enableBiometric(c),
                      icon: const Icon(Icons.fingerprint_rounded, size: 18),
                      label: const Text('为当前密码启用生物识别'),
                    ),
                  ),
                ),
              _SettingsSection(
                title: '合并与导出',
                icon: Icons.merge_type_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _mergePath,
                      decoration: InputDecoration(
                        labelText: '要合并的 .kdbx 文件',
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.file_open_rounded),
                          onPressed: () async {
                            final path = await AppPaths.pickDatabase();
                            if (path != null) setState(() => _mergePath.text = path);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _mergePassword,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: '待合并文件密码'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _mergeKeyfile,
                            decoration: const InputDecoration(labelText: '待合并文件的密钥文件（可选）'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: '选择密钥文件',
                          icon: const Icon(Icons.attach_file_rounded),
                          onPressed: () async {
                            final path = await AppPaths.pickKeyfile();
                            if (path != null) setState(() => _mergeKeyfile.text = path);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonal(
                        onPressed: () async {
                          final changes = await c.merge(
                            _mergePath.text.trim(),
                            _mergePassword.text,
                            _mergeKeyfile.text.trim().isEmpty ? null : _mergeKeyfile.text.trim(),
                          );
                          if (mounted && changes != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('合并完成：$changes 项变更')),
                            );
                          }
                        },
                        child: const Text('合并'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: () async {
                            final path = await AppPaths.pickCsv();
                            if (path == null) return;
                            final count = await c.importCsv(path);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('已导入 $count 个条目')),
                              );
                            }
                          },
                          child: const Text('导入 CSV'),
                        ),
                        FilledButton.tonal(
                          onPressed: () async {
                            final path = await AppPaths.pickExportSave('csv');
                            if (path == null) return;
                            await c.exportToFile('csv', path);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('CSV 已导出')),
                              );
                            }
                          },
                          child: const Text('导出 CSV'),
                        ),
                        FilledButton.tonal(
                          onPressed: () async {
                            final path = await AppPaths.pickExportSave('html');
                            if (path == null) return;
                            await c.exportToFile('html', path);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('HTML 已导出')),
                              );
                            }
                          },
                          child: const Text('导出 HTML'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;

  const _SettingsSection({required this.title, required this.icon, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
