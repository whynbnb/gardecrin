import 'package:material_ui/material_ui.dart';

import '../platform/paths.dart';
import '../state.dart';
import 'common.dart';

/// Database maintenance: metadata, save-as, keyfile creation and integrity check.
class DatabaseMaintenanceDialog extends StatefulWidget {
  final VaultController controller;

  const DatabaseMaintenanceDialog({super.key, required this.controller});

  @override
  State<DatabaseMaintenanceDialog> createState() => _DatabaseMaintenanceDialogState();
}

class _DatabaseMaintenanceDialogState extends State<DatabaseMaintenanceDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _defaultUser;
  late bool _recycleBin;
  late int _historyMax;
  final _verifyPassword = TextEditingController();
  String? _verifyResult;

  @override
  void initState() {
    super.initState();
    final meta = widget.controller.meta;
    _name = TextEditingController(text: meta?.name ?? '');
    _description = TextEditingController(text: meta?.description ?? '');
    _defaultUser = TextEditingController(text: meta?.defaultUserName ?? '');
    _recycleBin = meta?.recycleBinEnabled ?? true;
    _historyMax = meta?.historyMaxItems ?? 10;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _defaultUser.dispose();
    _verifyPassword.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.build_circle_outlined, size: 20),
          SizedBox(width: 10),
          Text('数据库维护'),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ErrorBanner(message: c.error, onDismiss: () => c.clearError()),
              if (c.error != null) const SizedBox(height: 8),
              Text('数据库信息', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
              const SizedBox(height: 8),
              TextField(controller: _name, decoration: const InputDecoration(labelText: '库名称')),
              const SizedBox(height: 8),
              TextField(controller: _description, decoration: const InputDecoration(labelText: '描述')),
              const SizedBox(height: 8),
              TextField(controller: _defaultUser, decoration: const InputDecoration(labelText: '默认用户名')),
              const SizedBox(height: 8),
              SwitchListTile(
                value: _recycleBin,
                contentPadding: EdgeInsets.zero,
                title: const Text('启用回收站', style: TextStyle(fontSize: 13)),
                onChanged: (v) => setState(() => _recycleBin = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('历史版本保留数量', style: TextStyle(fontSize: 13)),
                trailing: DropdownButton<int>(
                  value: _historyMax,
                  items: const [5, 10, 20, 50].map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(),
                  onChanged: (v) => setState(() => _historyMax = v ?? 10),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  onPressed: () async {
                    await c.updateMeta(
                      name: _name.text.trim(),
                      description: _description.text.trim(),
                      defaultUserName: _defaultUser.text.trim(),
                      recycleBinEnabled: _recycleBin,
                      historyMaxItems: _historyMax,
                    );
                    _toast('数据库信息已更新');
                  },
                  child: const Text('保存信息'),
                ),
              ),
              const Divider(height: 28),
              Text('文件与密钥', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () async {
                      final path = await AppPaths.pickDatabaseSave(fileName: 'vault-copy');
                      if (path == null) return;
                      if (await c.saveAs(path)) _toast('已另存为');
                    },
                    child: const Text('另存为'),
                  ),
                  FilledButton.tonal(
                    onPressed: () async {
                      final path = await AppPaths.pickExportSave('key', baseName: 'gardecrin');
                      if (path == null) return;
                      await c.createKeyfile(path);
                      _toast('密钥文件已生成');
                    },
                    child: const Text('生成密钥文件'),
                  ),
                ],
              ),
              const Divider(height: 28),
              Text('完整性校验', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.primary)),
              const SizedBox(height: 8),
              TextField(
                controller: _verifyPassword,
                obscureText: true,
                decoration: const InputDecoration(labelText: '主密码', hintText: '输入当前库的主密码'),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  onPressed: () async {
                    if (c.activePath == null) return;
                    final ok = await c.verifyDatabase(c.activePath!, _verifyPassword.text, c.activeKeyfilePath);
                    setState(() => _verifyResult = ok ? '校验通过：密码正确，文件可正常解密' : '校验失败：密码错误、密钥文件不匹配或文件损坏');
                  },
                  child: const Text('校验'),
                ),
              ),
              if (_verifyResult != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_verifyResult!, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}
