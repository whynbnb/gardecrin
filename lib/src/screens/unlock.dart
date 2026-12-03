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
    if (mounted) setState(() {
      _biometricAvailable = available;
      _hasSecret = hasSecret;
    });
  }

  Future<void> _pickPath({required bool save}) async {
    final path = await AppPaths.pickDatabase(save: save, fileName: 'gardecrin.kdbx');
    if (path != null) setState(() => _pathController.text = path);
  }

  Future<void> _submit() async {
    final path = _pathController.text.trim();
    final password = _passwordController.text;
    if (path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请选择文件')));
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

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.key_off, size: 64, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 8),
                Text(
                  'Gardecrin',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                Text(
                  'KeePass / KeePassXC 兼容密码库',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('打开')),
                    ButtonSegment(value: true, label: Text('新建')),
                  ],
                  selected: {_creating},
                  onSelectionChanged: (v) => setState(() => _creating = v.first),
                ),
                const SizedBox(height: 20),
                ErrorBanner(message: controller.error),
                TextField(
                  controller: _pathController,
                  decoration: InputDecoration(
                    labelText: '密码库文件',
                    prefixIcon: const Icon(Icons.folder_open),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.browse_gallery),
                      onPressed: () => _pickPath(save: _creating),
                    ),
                  ),
                ),
                if (_creating) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: '数据库名称'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _kdf,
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
                          value: _cipher,
                          decoration: const InputDecoration(labelText: '加密算法'),
                          items: api.supportedCiphers()
                              .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                              .toList(),
                          onChanged: (v) => setState(() => _cipher = v ?? _cipher),
                        ),
                      ),
                    ],
                  ),
                  if (_kdf != 'AES-KDF')
                    Slider(
                      value: _memoryMb.toDouble(),
                      min: 16,
                      max: 256,
                      divisions: 15,
                      label: '$_memoryMb MB',
                      onChanged: (v) => setState(() => _memoryMb = v.round()),
                    ),
                  Slider(
                    value: _iterations.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    label: '$_iterations 轮',
                    onChanged: (v) => setState(() => _iterations = v.round()),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: '主密码',
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _keyfilePath == null ? '密钥文件：未选择' : '密钥文件：${_keyfilePath!.split('/').last}',
                        overflow: TextOverflow.ellipsis,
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
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() => _keyfilePath = null),
                      ),
                  ],
                ),
                if (_biometricAvailable)
                  CheckboxListTile(
                    value: _remember,
                    onChanged: (v) => setState(() => _remember = v ?? false),
                    title: const Text('使用生物识别记住主密码'),
                  ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: controller.busy ? null : _submit,
                  icon: controller.busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login),
                  label: Text(_creating ? '创建密码库' : '解锁'),
                ),
                if (_biometricAvailable && _hasSecret && !_creating)
                  TextButton.icon(
                    onPressed: _biometricUnlock,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('生物识别解锁'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
