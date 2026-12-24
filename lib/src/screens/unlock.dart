import 'package:material_ui/material_ui.dart';

import '../platform/biometric.dart';
import '../platform/paths.dart';
import '../platform/vault_registry.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/yubikey_dialog.dart';

/// Entry point for choosing a database. Registered databases are listed for
/// quick unlock; adding or creating always requires an explicit path choice.
class UnlockScreen extends StatefulWidget {
  final VaultController controller;

  const UnlockScreen({super.key, required this.controller});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _biometric = Biometric();
  bool _biometricAvailable = false;
  bool _showForm = false;
  bool _creating = false;
  bool _obscure = true;
  bool _remember = false;
  final _pathController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _nameController = TextEditingController(text: '我的密码库');
  String? _keyfilePath;
  String _kdf = 'Argon2id';
  String _cipher = 'AES-256-CBC';
  int _memoryMb = 64;
  int _iterations = 2;

  @override
  void initState() {
    super.initState();
    _biometric.isAvailable.then((available) {
      if (mounted) setState(() => _biometricAvailable = available);
    });
  }

  @override
  void dispose() {
    _pathController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _openForm({required bool creating, String? path, String? keyfile}) {
    setState(() {
      _showForm = true;
      _creating = creating;
      _pathController.text = path ?? '';
      _keyfilePath = keyfile;
      _passwordController.clear();
      _obscure = true;
    });
  }

  Future<void> _pickPath({required bool save}) async {
    final path = save
        ? await AppPaths.pickDatabaseSave(
            fileName: _nameController.text.trim().isEmpty ? 'vault' : _nameController.text.trim(),
          )
        : await AppPaths.pickDatabase();
    if (path != null) setState(() => _pathController.text = path);
  }

  Future<void> _unlockRecord(VaultRecord record) async {
    final passwordController = TextEditingController();
    final hasSecret = _biometricAvailable && await _biometric.hasSecret;
    final password = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('解锁 ${record.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: passwordController,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: '主密码', prefixIcon: Icon(Icons.password_outlined)),
              onSubmitted: (value) => Navigator.pop(context, value),
            ),
            if (record.keyfilePath != null) ...[
              const SizedBox(height: 8),
              Text('密钥文件：${record.keyfilePath!.split(RegExp(r'[\\/]')).last}',
                  style: const TextStyle(fontSize: 11)),
            ],
            if (hasSecret)
              TextButton.icon(
                onPressed: () async {
                  if (!await _biometric.authenticate('解锁密码库')) return;
                  final secret = await _biometric.loadSecret();
                  if (secret != null) passwordController.text = secret;
                },
                icon: const Icon(Icons.fingerprint_rounded, size: 18),
                label: const Text('生物识别填入'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, passwordController.text),
            child: const Text('解锁'),
          ),
        ],
      ),
    );
    passwordController.dispose();
    if (password == null) return;
    await widget.controller.unlockRecord(record, password);
  }

  Future<void> _submit() async {
    final path = _pathController.text.trim();
    if (path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请选择密码库文件'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    final password = _passwordController.text;

    if (_creating) {
      if (password.isNotEmpty && _confirmController.text != password) {
        _showError('两次输入的主密码不一致');
        return;
      }
      if (password.isEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _EmptyPasswordWarning(withKeyfile: _keyfilePath != null),
        );
        if (confirmed != true) return;
      }
    }

    if (_creating) {
      await widget.controller.create(
        path: path,
        password: password,
        name: _nameController.text.trim().isEmpty ? '我的密码库' : _nameController.text.trim(),
        keyfilePath: _keyfilePath,
        kdf: _kdf,
        cipher: _cipher,
        memoryMb: _memoryMb,
        iterations: _iterations,
      );
    } else {
      await widget.controller.open(path, password, _keyfilePath);
    }
    if (widget.controller.isUnlocked && _remember && _biometricAvailable) {
      final ok = await _biometric.authenticate('确认启用生物识别解锁');
      if (ok) {
        final stored = await _biometric.storeSecret(password);
        if (!stored && mounted) _showError('生物识别存储失败');
      }
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(Icons.lock_rounded, color: scheme.onPrimaryContainer, size: 25),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Gardecrin', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                              const SizedBox(height: 2),
                              Text('KeePass / KeePassXC 兼容密码库', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        if (_showForm)
                          IconButton(
                            tooltip: '返回库列表',
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => setState(() => _showForm = false),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    ErrorBanner(message: c.error, onDismiss: () => c.clearError()),
                    if (c.error != null) const SizedBox(height: 10),
                    if (!_showForm) ...[
                      SectionTitle('选择密码库'),
                      if (c.databases.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(
                            children: [
                              Icon(Icons.folder_off_outlined, size: 40, color: scheme.onSurfaceVariant),
                              const SizedBox(height: 10),
                              Text('还没有添加密码库', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                              const SizedBox(height: 4),
                              Text('添加已有库或新建一个，位置由你选择',
                                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        )
                      else
                        Column(
                          children: [
                            for (final record in c.databases)
                              Card(
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: scheme.primaryContainer,
                                    child: Icon(Icons.vpn_key_outlined, size: 19, color: scheme.onPrimaryContainer),
                                  ),
                                  title: Text(record.name, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(record.path, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: '解锁',
                                        icon: const Icon(Icons.login_rounded),
                                        onPressed: () => _unlockRecord(record),
                                      ),
                                      IconButton(
                                        tooltip: '从列表移除',
                                        icon: const Icon(Icons.delete_outline_rounded),
                                        onPressed: () => c.forget(record),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _openForm(creating: false),
                              icon: const Icon(Icons.folder_open_rounded, size: 18),
                              label: const Text('添加已有库'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _openForm(creating: true),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('新建密码库'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => showDialog(
                            context: context,
                            builder: (_) => YubiKeyDialog(controller: c),
                          ),
                          icon: const Icon(Icons.security_rounded, size: 18),
                          label: const Text('使用 YubiKey 解锁'),
                        ),
                      ),
                    ] else ...[
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('打开')),
                          ButtonSegment(value: true, label: Text('新建')),
                        ],
                        selected: {_creating},
                        onSelectionChanged: (v) => setState(() => _creating = v.first),
                      ),
                      const SizedBox(height: 18),
                      _label(_creating ? '保存位置（由你选择）' : '密码库文件（由你选择）'),
                      TextField(
                        controller: _pathController,
                        readOnly: true,
                        decoration: InputDecoration(
                          hintText: _creating ? '点击右侧按钮选择保存位置' : '点击右侧按钮选择 .kdbx 文件',
                          prefixIcon: const Icon(Icons.folder_open_rounded, size: 19),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.browse_gallery_rounded, size: 19),
                            tooltip: '浏览',
                            onPressed: () => _pickPath(save: _creating),
                          ),
                        ),
                      ),
                      if (_creating) ...[
                        const SizedBox(height: 16),
                        _label('数据库名称'),
                        TextField(
                          controller: _nameController,
                          decoration: const InputDecoration(prefixIcon: Icon(Icons.label_outlined, size: 19)),
                        ),
                        const SizedBox(height: 16),
                        _label('安全参数'),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _kdf,
                                decoration: const InputDecoration(labelText: 'KDF'),
                                items: api.supportedKdfs()
                                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                                    .toList(),
                                onChanged: (v) => setState(() => _kdf = v ?? _kdf),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _cipher,
                                decoration: const InputDecoration(labelText: '加密算法'),
                                items: api.supportedCiphers()
                                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                                    .toList(),
                                onChanged: (v) => setState(() => _cipher = v ?? _cipher),
                              ),
                            ),
                          ],
                        ),
                        if (_kdf != 'AES-KDF') ...[
                          const SizedBox(height: 8),
                          Slider(
                            value: _memoryMb.toDouble(),
                            min: 16,
                            max: 256,
                            divisions: 15,
                            label: '$_memoryMb MB',
                            onChanged: (v) => setState(() => _memoryMb = v.round()),
                          ),
                        ],
                        Slider(
                          value: _iterations.toDouble(),
                          min: 1,
                          max: 10,
                          divisions: 9,
                          label: '$_iterations 轮',
                          onChanged: (v) => setState(() => _iterations = v.round()),
                        ),
                      ],
                      const SizedBox(height: 16),
                      _label('主密码'),
                      TextField(
                        controller: _passwordController,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                          hintText: '输入主密码',
                          prefixIcon: const Icon(Icons.password_rounded, size: 19),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 19),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                      if (_creating)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '留空将创建无密码库（需二次确认）；也可仅用密钥文件保护。',
                            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                          ),
                        ),
                      if (_creating && _passwordController.text.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _label('确认主密码'),
                        TextField(
                          controller: _confirmController,
                          obscureText: _obscure,
                          decoration: InputDecoration(
                            hintText: '再次输入主密码',
                            prefixIcon: const Icon(Icons.password_rounded, size: 19),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 10),
                        _PasswordStrength(text: _passwordController.text),
                      ],
                      const SizedBox(height: 12),
                      if (_biometricAvailable)
                        CheckboxListTile(
                          value: _remember,
                          contentPadding: EdgeInsets.zero,
                          onChanged: (v) => setState(() => _remember = v ?? false),
                          title: Text(
                            '使用生物识别记住主密码',
                            style: TextStyle(fontSize: 12, color: scheme.onSurface),
                          ),
                        ),
                      Row(
                        children: [
                          Icon(Icons.key_outlined, size: 17, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _keyfilePath == null ? '未选择密钥文件' : _keyfilePath!.split(RegExp(r'[\\/]')).last,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final path = await AppPaths.pickKeyfile();
                              if (path != null) setState(() => _keyfilePath = path);
                            },
                            child: const Text('选择'),
                          ),
                          if (_keyfilePath != null)
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 17),
                              onPressed: () => setState(() => _keyfilePath = null),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: c.busy ? null : _submit,
                        icon: c.busy
                            ? const SizedBox.square(dimension: 17, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.login_rounded, size: 18),
                        label: Text(_creating ? '创建密码库' : '解锁'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyPasswordWarning extends StatefulWidget {
  final bool withKeyfile;

  const _EmptyPasswordWarning({this.withKeyfile = false});

  @override
  State<_EmptyPasswordWarning> createState() => _EmptyPasswordWarningState();
}

class _EmptyPasswordWarningState extends State<_EmptyPasswordWarning> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
        widget.withKeyfile ? '仅用密钥文件保护密码库？' : '创建无密码密码库？',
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
                widget.withKeyfile
                    ? '主密码为空，密码库将只靠密钥文件保护。任何拿到该密钥文件的人都能直接打开你的全部密码。'
                    : '主密码为空且没有密钥文件，密码库文件将不设任何保护。任何拿到 .kdbx 文件的人都能直接读取你的全部密码。',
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
              title: Text('我已知晓风险，仍要创建', style: TextStyle(fontSize: 13, color: scheme.error, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: _checked ? () => Navigator.pop(context, true) : null,
          child: const Text('确认创建无密码库'),
        ),
      ],
    );
  }
}

class _PasswordStrength extends StatelessWidget {
  final String text;

  const _PasswordStrength({required this.text});

  @override
  Widget build(BuildContext context) {
    final strength = api.passwordStrength(text: text);
    final scheme = Theme.of(context).colorScheme;
    final fraction = (strength.score / 100).clamp(0.0, 1.0);
    final color = strength.score < 35
        ? scheme.error
        : strength.score < 65
            ? scheme.tertiary
            : scheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 4,
            backgroundColor: scheme.surfaceContainerHighest,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '强度：${strength.label}',
          style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
