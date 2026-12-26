import 'package:material_ui/material_ui.dart';

import '../branding.dart';
import '../platform/biometric.dart';
import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/about_dialog.dart';
import '../widgets/common.dart';
import '../widgets/entry_detail_view.dart';
import '../widgets/entry_editor.dart';
import '../widgets/health_dialog.dart';
import '../widgets/keeshare_dialog.dart';
import '../widgets/maintenance_dialog.dart';
import '../widgets/recycle_bin_dialog.dart';
import '../widgets/secret_service_dialog.dart';
import '../widgets/ssh_agent_dialog.dart';
import '../widgets/yubikey_dialog.dart';
import '../widgets/vault_switch.dart';

class MobileShell extends StatefulWidget {
  final VaultController controller;

  const MobileShell({super.key, required this.controller});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  int _tab = 0;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => widget.controller.search(_search.text));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openDetail(String uuid) async {
    await widget.controller.openEntry(uuid);
    if (!mounted) return;
    final detail = widget.controller.detail;
    if (detail == null || detail.uuid != uuid) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EntryDetailView(controller: widget.controller, entry: detail),
      ),
    );
  }

  Future<void> _newEntry() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EntryEditorPage(controller: widget.controller),
      ),
    );
  }

  Future<void> _showGroupMenu(api.GroupNode group) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('重命名'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('删除'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    final c = widget.controller;
    if (action == 'rename') {
      final nameController = TextEditingController(text: group.name);
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('重命名分组'),
          content: TextField(controller: nameController, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, nameController.text.trim()), child: const Text('确定')),
          ],
        ),
      );
      if (name != null && name.isNotEmpty) await c.renameGroup(group.uuid, name);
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
      if (confirmed == true) await c.deleteGroup(group.uuid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: () => showDialog(
            context: context,
            builder: (_) => VaultSwitchDialog(controller: c),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.vpn_key_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.42),
                child: Text(
                  c.vaults.isEmpty ? appDisplayName : c.vaults.first.name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.expand_more_rounded, size: 18),
            ],
          ),
        ),
        actions: [
          IconButton(tooltip: '保存', icon: const Icon(Icons.save), onPressed: c.save),
          IconButton(tooltip: '锁定', icon: const Icon(Icons.lock), onPressed: c.lock),
        ],
      ),
      body: Column(
        children: [
          ErrorBanner(message: c.error),
          if (_tab == 0) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  hintText: '搜索密码…',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: c.groups.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return FilterChip(
                      label: const Text('全部'),
                      selected: c.selectedGroupUuid == null,
                      onSelected: (_) => c.selectGroup(null),
                    );
                  }
                  final group = c.groups[index - 1];
                  return FilterChip(
                    label: Text(group.name),
                    selected: c.selectedGroupUuid == group.uuid,
                    onSelected: (_) => c.selectGroup(group.uuid),
                  );
                },
              ),
            ),
            Expanded(
              child: c.rows.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off_rounded, size: 40, color: scheme.onSurfaceVariant),
                            const SizedBox(height: 10),
                            Text(
                              c.selectedGroupUuid == null ? '还没有条目' : '该分组没有条目',
                              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: c.rows.length,
                      itemBuilder: (context, index) {
                        final row = c.rows[index];
                        return ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.key, size: 18)),
                          title: Text(
                            row.title.isEmpty ? '(无标题)' : row.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(row.username, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (row.hasTotp) const Icon(Icons.timer, size: 16),
                              if (row.expired) const Icon(Icons.event_busy, color: Colors.red, size: 16),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                          onTap: () {
                            c.touch();
                            _openDetail(row.uuid);
                          },
                        );
                      },
                    ),
            ),
          ] else if (_tab == 1)
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: c.groups.length,
                itemBuilder: (context, index) {
                  final group = c.groups[index];
                  return ListTile(
                    leading: Icon(group.depth == 0 ? Icons.folder_special : Icons.folder_outlined),
                    title: Padding(
                      padding: EdgeInsets.only(left: group.depth * 12.0),
                      child: Text(group.name),
                    ),
                    trailing: Text('${group.entryCount}'),
                    onTap: () {
                      c.selectGroup(group.uuid);
                      setState(() => _tab = 0);
                    },
                    onLongPress: () => _showGroupMenu(group),
                  );
                },
              ),
            )
          else
            Expanded(child: _MobileSettings(controller: c)),
        ],
      ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton(
              onPressed: _newEntry,
              child: const Icon(Icons.add),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.list), label: '条目'),
          NavigationDestination(icon: Icon(Icons.folder), label: '分组'),
          NavigationDestination(icon: Icon(Icons.settings), label: '设置'),
        ],
        onDestinationSelected: (index) => setState(() => _tab = index),
      ),
    );
  }
}

class _MobileSettings extends StatefulWidget {
  final VaultController controller;

  const _MobileSettings({required this.controller});

  @override
  State<_MobileSettings> createState() => _MobileSettingsState();
}

class _MobileSettingsState extends State<_MobileSettings> {
  final _biometric = Biometric();
  bool _biometricAvailable = false;
  bool _hasBiometricSecret = false;

  @override
  void initState() {
    super.initState();
    _refreshBiometric();
  }

  Future<void> _refreshBiometric() async {
    final available = await _biometric.isAvailable;
    if (!mounted) return;
    if (!available) {
      setState(() {
        _biometricAvailable = false;
        _hasBiometricSecret = false;
      });
      return;
    }
    final hasSecret = await _biometric.hasSecret;
    if (!mounted) return;
    setState(() {
      _biometricAvailable = true;
      _hasBiometricSecret = hasSecret;
    });
  }

  Future<void> _enableBiometric() async {
    final entered = await showPasswordPrompt(
      context,
      title: '启用生物识别解锁',
      label: '当前主密码',
      icon: Icons.password_rounded,
      confirmLabel: '确认',
    );
    if (entered == null || !mounted) return;
    final ok = await _biometric.authenticate('确认启用生物识别解锁');
    if (!ok || !mounted) return;
    final stored = await _biometric.storeSecret(entered);
    if (!mounted) return;
    setState(() => _hasBiometricSecret = stored);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(stored ? '已启用生物识别解锁' : '生物识别存储失败')),
    );
  }

  Future<void> _manageBiometric() async {
    if (!_hasBiometricSecret) {
      await _enableBiometric();
      return;
    }
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('生物识别解锁'),
        content: const Text('已启用。解锁时验证一次指纹/面容后会自动进入密码库。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'disable'),
            child: const Text('关闭'),
          ),
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'reset'),
            child: const Text('重新设置'),
          ),
        ],
      ),
    );
    if (action == 'disable') {
      await _biometric.deleteSecret();
      if (mounted) {
        setState(() => _hasBiometricSecret = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已关闭生物识别解锁')),
        );
      }
    } else if (action == 'reset') {
      await _enableBiometric();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final items = <Widget>[
      Card(
        child: ListTile(
          leading: const Icon(Icons.fingerprint_rounded),
          title: const Text('生物识别解锁'),
          subtitle: Text(
            !_biometricAvailable
                ? '此设备不支持或尚未录入指纹/面容'
                : _hasBiometricSecret
                    ? '已启用 · 验证一次后自动进入'
                    : '未启用 · 点击设置',
          ),
          trailing: _biometricAvailable
              ? Icon(_hasBiometricSecret ? Icons.check_circle_rounded : Icons.chevron_right_rounded)
              : null,
          onTap: _biometricAvailable ? _manageBiometric : null,
        ),
      ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.group_add_rounded),
            title: const Text('KeeShare 分组共享'),
            subtitle: const Text('导出 / 导入共享分组'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => KeeShareDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.vpn_lock_rounded),
            title: const Text('Secret Service'),
            subtitle: const Text('同步到系统钥匙串（Linux）'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => SecretServiceDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.security_rounded),
            title: const Text('YubiKey 解锁'),
            subtitle: const Text('HMAC-SHA1 挑战响应'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => YubiKeyDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.key_rounded),
            title: const Text('SSH Agent'),
            subtitle: const Text('管理加载到 ssh-agent 的密钥'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => SshAgentDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.build_circle_outlined),
            title: const Text('数据库维护'),
            subtitle: const Text('信息、另存为、密钥文件、校验'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => DatabaseMaintenanceDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.health_and_safety_rounded),
            title: const Text('密码健康报告'),
            subtitle: const Text('弱密码、重复使用、过期条目'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => HealthDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.delete_sweep_rounded),
            title: const Text('回收站'),
            subtitle: const Text('浏览与还原已删除的条目'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => RecycleBinDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.swap_horiz_rounded),
            title: const Text('切换密码库'),
            subtitle: Text('一次只解锁一个库 · 共 ${c.databases.length} 个'),
            onTap: () => showDialog(
              context: context,
              builder: (_) => VaultSwitchDialog(controller: c),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.timer),
            title: const Text('自动锁定'),
            subtitle: Text('${c.autoLockDelay.inMinutes} 分钟'),
            trailing: DropdownButton<int>(
              value: c.autoLockDelay.inMinutes,
              items: const [
                DropdownMenuItem(value: 1, child: Text('1')),
                DropdownMenuItem(value: 5, child: Text('5')),
                DropdownMenuItem(value: 15, child: Text('15')),
                DropdownMenuItem(value: 30, child: Text('30')),
              ],
              onChanged: (v) {
                if (v != null) c.setAutoLockDelay(Duration(minutes: v));
              },
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.file_upload),
            title: const Text('导入 CSV'),
            subtitle: const Text('KeePassXC CSV 格式'),
            onTap: () async {
              final path = await AppPaths.pickCsv();
              if (path == null) return;
              final count = await c.importCsv(path);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导入 $count 个条目')));
              }
            },
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.file_download),
            title: const Text('导出 CSV'),
            onTap: () async {
              final path = await AppPaths.pickExportSave('csv');
              if (path == null) return;
              await c.exportToFile('csv', path);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV 已导出')));
              }
            },
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.html),
            title: const Text('导出 HTML'),
            onTap: () async {
              final path = await AppPaths.pickExportSave('html');
              if (path == null) return;
              await c.exportToFile('html', path);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('HTML 已导出')));
              }
            },
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.merge_type),
            title: const Text('合并其他密码库'),
            onTap: () async {
              final path = await AppPaths.pickDatabase();
              if (path == null || !context.mounted) return;
              final input = await showDialog<_MergeInput>(
                context: context,
                builder: (_) => const _MergeInputDialog(),
              );
              if (input == null) return;
              final changes = await c.merge(path, input.password, input.keyfilePath);
              if (context.mounted && changes != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('合并完成：$changes 项变更')),
                );
              }
            },
          ),
        ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.info_outline_rounded),
          title: const Text('关于 $appDisplayName'),
          subtitle: const Text('版本 $appVersion · 开源协议 · 上游仓库'),
          onTap: () => showGardecrinAbout(context),
        ),
      ),
      const ListTile(
        leading: Icon(Icons.verified_user_outlined),
        title: Text('兼容 KDBX 3.1 / 4.x'),
        subtitle: Text('数据仅在本机解密；Rust 负责全部密码学逻辑。'),
      ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, index) => items[index],
    );
  }
}

class _MergeInput {
  final String password;
  final String? keyfilePath;

  const _MergeInput(this.password, this.keyfilePath);
}

class _MergeInputDialog extends StatefulWidget {
  const _MergeInputDialog();

  @override
  State<_MergeInputDialog> createState() => _MergeInputDialogState();
}

class _MergeInputDialogState extends State<_MergeInputDialog> {
  final _password = TextEditingController();
  String? _keyfilePath;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('合并其他密码库'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: '待合并文件密码'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _keyfilePath == null ? '未选择密钥文件' : AppPaths.displayName(_keyfilePath!),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final picked = await AppPaths.pickKeyfile();
                  if (picked != null && mounted) setState(() => _keyfilePath = picked);
                },
                child: const Text('密钥文件'),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _MergeInput(_password.text, _keyfilePath)),
          child: const Text('合并'),
        ),
      ],
    );
  }
}
