import 'package:material_ui/material_ui.dart';

import '../platform/biometric.dart';
import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/entry_detail_view.dart';
import '../widgets/entry_editor.dart';

class DesktopShell extends StatefulWidget {
  final VaultController controller;

  const DesktopShell({super.key, required this.controller});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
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

  Future<void> _newEntry() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EntryEditorPage(controller: widget.controller),
      ),
    );
  }

  Future<void> _settings() async {
    await showDialog(
      context: context,
      builder: (_) => SettingsDialog(controller: widget.controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final selected = c.detail;
    return Scaffold(
      body: Column(
        children: [
          ErrorBanner(message: c.error, onDismiss: () => c.error = null),
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline),
                const SizedBox(width: 10),
                Text(
                  c.vaults.isEmpty ? 'Gardecrin' : c.vaults.first.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(width: 24),
                SizedBox(
                  width: 360,
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      hintText: '搜索标题、用户名、网址、标签…',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                const Spacer(),
                if (c.busy)
                  const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                IconButton(tooltip: '保存', icon: const Icon(Icons.save), onPressed: c.save),
                IconButton(tooltip: '设置', icon: const Icon(Icons.settings), onPressed: _settings),
                IconButton(tooltip: '锁定', icon: const Icon(Icons.lock), onPressed: c.lock),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 240,
                  child: _GroupPane(controller: c),
                ),
                VerticalDivider(width: 1),
                SizedBox(
                  width: 420,
                  child: _EntryPane(controller: c, onNew: _newEntry),
                ),
                VerticalDivider(width: 1),
                Expanded(
                  child: selected == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.key, size: 72, color: Theme.of(context).disabledColor),
                              const SizedBox(height: 8),
                              Text('选择左侧条目查看详细信息', style: Theme.of(context).textTheme.titleMedium),
                            ],
                          ),
                        )
                      : EntryDetailView(controller: c, entry: selected, embedded: true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupPane extends StatelessWidget {
  final VaultController controller;

  const _GroupPane({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text('分组', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              IconButton(
                tooltip: '新建分组',
                icon: const Icon(Icons.create_new_folder_outlined),
                onPressed: () async {
                  final name = await _askName(context, '新建分组');
                  if (name != null) await controller.createGroup(name);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: controller.groups.length,
            itemBuilder: (context, index) {
              final group = controller.groups[index];
              final selected = group.uuid == controller.selectedGroupUuid && controller.query.isEmpty;
              return ListTile(
                selected: selected,
                leading: Icon(group.depth == 0 ? Icons.folder_special : Icons.folder_outlined),
                title: Padding(
                  padding: EdgeInsets.only(left: group.depth * 12.0),
                  child: Text(group.name),
                ),
                trailing: Text('${group.entryCount}'),
                onTap: () {
                  controller.touch();
                  controller.selectGroup(group.uuid);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EntryPane extends StatelessWidget {
  final VaultController controller;
  final VoidCallback onNew;

  const _EntryPane({required this.controller, required this.onNew});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text(
                controller.query.isEmpty ? '全部条目' : '搜索结果',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Spacer(),
              Text('${controller.rows.length}'),
              FilledButton.tonalIcon(
                onPressed: onNew,
                icon: const Icon(Icons.add),
                label: const Text('新建'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: controller.rows.length,
            itemBuilder: (context, index) {
              final row = controller.rows[index];
              final selected = controller.detail?.uuid == row.uuid;
              return ListTile(
                selected: selected,
                leading: const CircleAvatar(child: Icon(Icons.key, size: 18)),
                title: Text(row.title.isEmpty ? '(无标题)' : row.title),
                subtitle: Text(
                  [row.username, row.url].where((v) => v.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (row.hasTotp) const Icon(Icons.timer, size: 16),
                    if (row.expired)
                      const Icon(Icons.event_busy, color: Colors.red, size: 16),
                  ],
                ),
                onTap: () {
                  controller.touch();
                  controller.openEntry(row.uuid);
                },
              );
            },
          ),
        ),
      ],
    );
  }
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
  final _biometric = Biometric();
  bool _available = false;

  @override
  void initState() {
    super.initState();
    _biometric.isAvailable.then((v) {
      if (mounted) setState(() => _available = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Dialog(
      child: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('设置', style: Theme.of(context).textTheme.headlineSmall),
              const SectionTitle('自动锁定'),
              DropdownButton<int>(
                value: c.autoLockDelay.inMinutes,
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 分钟')),
                  DropdownMenuItem(value: 5, child: Text('5 分钟')),
                  DropdownMenuItem(value: 15, child: Text('15 分钟')),
                  DropdownMenuItem(value: 30, child: Text('30 分钟')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => c.autoLockDelay = Duration(minutes: v));
                },
              ),
              const SectionTitle('修改主密码'),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: '新主密码'),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _keyfile,
                      decoration: const InputDecoration(labelText: '密钥文件（可选）'),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.attach_file),
                    onPressed: () async {
                      final path = await AppPaths.pickKeyfile();
                      if (path != null) setState(() => _keyfile.text = path);
                    },
                  ),
                ],
              ),
              FilledButton.tonal(
                onPressed: () async {
                  await c.changePassword(
                    _password.text,
                    _keyfile.text.trim().isEmpty ? null : _keyfile.text.trim(),
                  );
                  if (mounted) Navigator.pop(context);
                },
                child: const Text('应用并保存'),
              ),
              if (_available) ...[
                const SectionTitle('生物识别'),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final ok = await _biometric.authenticate('确认启用生物识别');
                    if (ok) await _biometric.storeSecret(_password.text.isEmpty ? '' : _password.text);
                  },
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('为当前密码启用生物识别'),
                ),
              ],
              const SectionTitle('合并与导出'),
              TextField(
                controller: _mergePath,
                decoration: InputDecoration(
                  labelText: '要合并的 .kdbx 文件',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.file_open),
                    onPressed: () async {
                      final path = await AppPaths.pickDatabase();
                      if (path != null) setState(() => _mergePath.text = path);
                    },
                  ),
                ),
              ),
              TextField(
                controller: _mergePassword,
                obscureText: true,
                decoration: const InputDecoration(labelText: '待合并文件密码'),
              ),
              FilledButton.tonal(
                onPressed: () async {
                  final changes = await api.mergeDatabase(
                    id: c.activeId!,
                    path: _mergePath.text.trim(),
                    password: _mergePassword.text,
                  );
                  await c.loadEntries();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('合并完成：$changes 项变更')),
                    );
                  }
                },
                child: const Text('合并'),
              ),
              TextButton(
                onPressed: () async {
                  final csv = api.exportCsv(id: c.activeId!);
                  if (mounted) {
                    showDialog(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: const Text('CSV 导出'),
                        content: SizedBox(
                          width: 480,
                          height: 320,
                          child: SelectableText(csv),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
                        ],
                      ),
                    );
                  }
                },
                child: const Text('导出 CSV'),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
            ],
          ),
        ),
      ),
    );
  }
}
