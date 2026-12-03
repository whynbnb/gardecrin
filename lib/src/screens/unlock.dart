import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../platform/biometric.dart';
import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/common.dart';

class UnlockScreen extends StatefulWidget {
  final VaultController controller;

  const UnlockScreen({super.key, required this.controller});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _pathController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController(text: '我的密码库');
  final _biometric = Biometric();
  bool _creating = false;
  bool _obscure = true;
  bool _remember = false;
  bool _biometricAvailable = false;
  bool _hasSecret = false;
  String? _keyfilePath;
  String _kdf = 'Argon2id';
  String _cipher = 'AES-256-CBC';
  int _memoryMb = 64;
  int _iterations = 2;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final dir = await AppPaths.databaseDirectory();
    _pathController.text = '$dir${Platform.pathSeparator}gardecrin.kdbx';
    final available = await _biometric.isAvailable;
    final hasSecret = available && await _biometric.hasSecret;
    if (mounted) {
      setState(() {
        _biometricAvailable = available;
        _hasSecret = hasSecret;
      });
    }
  }

  Future<void> _pickPath({required bool save}) async {
    final path = await AppPaths.pickDatabase(save: save, fileName: 'gardecrin.kdbx');
    if (path != null) setState(() => _pathController.text = path);
  }

  Future<void> _submit() async {
    final path = _pathController.text.trim();
    final password = _passwordController.text;
    if (path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请选择密码库文件'), behavior: SnackBarBehavior.floating),
      );
      return;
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
    if (widget.controller.activeId != null && _remember && _biometricAvailable) {
      final ok = await _biometric.authenticate('确认启用生物识别解锁');
      if (ok) await _biometric.storeSecret(password);
    }
  }

  Future<void> _biometricUnlock() async {
    final ok = await _biometric.authenticate('解锁密码库');
    if (!ok) return;
    final secret = await _biometric.loadSecret();
    if (secret == null) return;
    _passwordController.text = secret;
    await _submit();
  }

  @override
  void dispose() {
    _pathController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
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
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(Icons.lock_rounded, color: scheme.onPrimaryContainer, size: 26),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Gardecrin',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: scheme.onSurface),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'KeePass / KeePassXC 兼容密码库',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 22),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('打开')),
                        ButtonSegment(value: true, label: Text('新建')),
                      ],
                      selected: {_creating},
                      onSelectionChanged: (v) => setState(() => _creating = v.first),
                    ),
                    const SizedBox(height: 20),
                    ErrorBanner(message: c.error),
                    if (c.error != null) const SizedBox(height: 10),
                    _label('密码库文件'),
                    TextField(
                      controller: _pathController,
                      decoration: InputDecoration(
                        hintText: '选择 .kdbx 文件',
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
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.key_outlined, size: 17, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _keyfilePath == null ? '未选择密钥文件' : _keyfilePath!.split('/').last,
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
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: c.busy ? null : _submit,
                      icon: c.busy
                          ? const SizedBox.square(dimension: 17, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.login_rounded, size: 18),
                      label: Text(_creating ? '创建密码库' : '解锁'),
                    ),
                    if (_biometricAvailable && _hasSecret && !_creating)
                      TextButton.icon(
                        onPressed: _biometricUnlock,
                        icon: const Icon(Icons.fingerprint_rounded, size: 18),
                        label: const Text('生物识别解锁'),
                      ),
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
