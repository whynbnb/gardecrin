import 'package:material_ui/material_ui.dart';

import '../branding.dart';
import '../platform/biometric.dart';
import '../platform/paths.dart';
import '../platform/vault_registry.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/about_dialog.dart';
import '../widgets/common.dart';
import '../widgets/empty_password_warning.dart';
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
  bool _hasBiometricSecret = false;
  bool _unlocking = false;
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
    // Rebuild so the confirm-password field and strength meter react to typing.
    _passwordController.addListener(_onPasswordChanged);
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

  void _onPasswordChanged() {
    if (mounted) setState(() {});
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
      _confirmController.clear();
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
    if (_unlocking) return;
    final controller = widget.controller;
    if (_biometricAvailable && _hasBiometricSecret) {
      // loadSecret performs the platform authentication itself (single prompt).
      final secret = await _biometric.loadSecret();
      if (!mounted) return;
      if (secret != null) {
        setState(() => _unlocking = true);
        await controller.unlockRecord(record, secret);
        if (!mounted) return;
        setState(() => _unlocking = false);
        if (controller.isUnlocked) return;
        // The stored secret no longer opens this vault (e.g. the master
        // password was changed). Drop it and fall back to the password prompt.
        await _biometric.deleteSecret();
        if (mounted) setState(() => _hasBiometricSecret = false);
        if (!mounted) return;
      }
    }
    await _promptPassword(record);
  }

  Future<void> _promptPassword(VaultRecord record) async {
    final controller = widget.controller;
    final hasSecret = _biometricAvailable && _hasBiometricSecret;
    final password = await showPasswordPrompt(
      context,
      title: '解锁 ${record.name}',
      helperText: record.keyfilePath == null
          ? null
          : '密钥文件：${record.keyfilePath!.split(RegExp(r'[\\/]')).last}',
      autofocus: !hasSecret,
      biometricLabel: hasSecret ? '使用指纹解锁' : null,
      onBiometric: hasSecret ? () => _biometric.loadSecret() : null,
    );
    if (password == null || !mounted) return;
    setState(() => _unlocking = true);
    await controller.unlockRecord(record, password);
    if (mounted) setState(() => _unlocking = false);
  }

  Future<void> _submit() async {
    final controller = widget.controller;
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
          builder: (_) => EmptyPasswordWarning(withKeyfile: _keyfilePath != null),
        );
        if (confirmed != true) return;
      }
    }

    if (_creating) {
      await controller.create(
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
      await controller.open(path, password, _keyfilePath);
    }
    if (controller.isUnlocked && _remember && _biometricAvailable) {
      final ok = await _biometric.authenticate('确认启用生物识别解锁');
      if (ok) {
        final stored = await _biometric.storeSecret(password);
        if (mounted) {
          if (stored) {
            setState(() => _hasBiometricSecret = true);
          } else {
            _showError('生物识别存储失败');
          }
        }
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
                              Text(appDisplayName, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                              const SizedBox(height: 2),
                              Text('KeePass / KeePassXC 兼容密码库', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '关于 $appDisplayName',
                          icon: const Icon(Icons.info_outline_rounded),
                          onPressed: () => showGardecrinAbout(context),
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
                                  onTap: _unlocking ? null : () => _unlockRecord(record),
                                  leading: CircleAvatar(
                                    backgroundColor: scheme.primaryContainer,
                                    child: Icon(Icons.vpn_key_outlined, size: 19, color: scheme.onPrimaryContainer),
                                  ),
                                  title: Text(record.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(record.path, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                                  trailing: _unlocking
                                      ? const Padding(
                                          padding: EdgeInsets.all(12),
                                          child: SizedBox.square(
                                            dimension: 20,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          ),
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: _hasBiometricSecret ? '指纹解锁' : '解锁',
                                              icon: Icon(
                                                _hasBiometricSecret
                                                    ? Icons.fingerprint_rounded
                                                    : Icons.login_rounded,
                                              ),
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
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final addButton = FilledButton.tonalIcon(
                            onPressed: () => _openForm(creating: false),
                            icon: const Icon(Icons.folder_open_rounded, size: 18),
                            label: const Text('添加已有库', maxLines: 1, softWrap: false),
                          );
                          final createButton = FilledButton.icon(
                            onPressed: () => _openForm(creating: true),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('新建密码库', maxLines: 1, softWrap: false),
                          );
                          // Narrow portrait phones: stack full-width buttons so
                          // labels never wrap or collapse into two lines.
                          if (constraints.maxWidth < 360) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                addButton,
                                const SizedBox(height: 10),
                                createButton,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: addButton),
                              const SizedBox(width: 12),
                              Expanded(child: createButton),
                            ],
                          );
                        },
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
                          label: const Text('使用 YubiKey 解锁', maxLines: 1, softWrap: false),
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
                        onTap: () => _pickPath(save: _creating),
                        decoration: InputDecoration(
                          hintText: _creating ? '选择保存位置' : '选择 .kdbx 文件',
                          prefixIcon: const Icon(Icons.folder_open_rounded, size: 19),
                          suffixIcon: TextButton(
                            onPressed: () => _pickPath(save: _creating),
                            child: const Text('浏览'),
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
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final kdfField = DropdownButtonFormField<String>(
                              initialValue: _kdf,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'KDF'),
                              items: api.supportedKdfs()
                                  .map((v) => DropdownMenuItem(value: v, child: Text(v, overflow: TextOverflow.ellipsis)))
                                  .toList(),
                              onChanged: (v) => setState(() => _kdf = v ?? _kdf),
                            );
                            final cipherField = DropdownButtonFormField<String>(
                              initialValue: _cipher,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: '加密算法'),
                              items: api.supportedCiphers()
                                  .map((v) => DropdownMenuItem(value: v, child: Text(v, overflow: TextOverflow.ellipsis)))
                                  .toList(),
                              onChanged: (v) => setState(() => _cipher = v ?? _cipher),
                            );
                            if (constraints.maxWidth < 420) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  kdfField,
                                  const SizedBox(height: 12),
                                  cipherField,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: kdfField),
                                const SizedBox(width: 12),
                                Expanded(child: cipherField),
                              ],
                            );
                          },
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
