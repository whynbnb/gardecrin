import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;

class GeneratorSheet extends StatefulWidget {
  final ValueChanged<String> onGenerate;

  const GeneratorSheet({super.key, required this.onGenerate});

  @override
  State<GeneratorSheet> createState() => _GeneratorSheetState();
}

class _GeneratorSheetState extends State<GeneratorSheet> {
  bool _passphrase = false;
  int _length = 20;
  bool _lower = true;
  bool _upper = true;
  bool _digits = true;
  bool _symbols = true;
  bool _ambiguous = false;
  int _words = 4;
  String _separator = '-';
  final _separatorController = TextEditingController(text: '-');
  String _capitalization = 'lower';
  String _value = '';

  @override
  void dispose() {
    _separatorController.dispose();
    super.dispose();
  }

  api.GeneratorRequest get _request => api.GeneratorRequest(
        length: _length,
        lower: _lower,
        upper: _upper,
        digits: _digits,
        symbols: _symbols,
        ambiguous: _ambiguous,
        words: _words,
        separator: _separator,
        capitalization: _capitalization,
      );

  @override
  void initState() {
    super.initState();
    _generate();
  }

  void _generate() {
    setState(() {
      _value = _passphrase ? api.generatePassphrase(req: _request) : api.generatePassword(req: _request);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strength = api.passwordStrength(text: _value);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('密码生成器', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('随机')),
                    ButtonSegment(value: true, label: Text('短语')),
                  ],
                  selected: {_passphrase},
                  onSelectionChanged: (v) {
                    setState(() => _passphrase = v.first);
                    _generate();
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                _value,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: strength.score / 100,
              color: strength.score > 80
                  ? Colors.green
                  : strength.score > 50
                      ? Colors.orange
                      : Colors.red,
            ),
            Text('强度：${strength.label} (${strength.score}/100)'),
            const SizedBox(height: 16),
            if (!_passphrase) ...[
              ListTile(
                leading: const Icon(Icons.numbers),
                title: const Text('长度'),
                trailing: Text('$_length'),
              ),
              Slider(
                value: _length.toDouble(),
                min: 4,
                max: 64,
                divisions: 60,
                label: '$_length',
                onChanged: (v) {
                  setState(() => _length = v.round());
                  _generate();
                },
              ),
              Wrap(
                spacing: 4,
                children: [
                  _chip('小写', _lower, (v) => _toggle(() => _lower = v)),
                  _chip('大写', _upper, (v) => _toggle(() => _upper = v)),
                  _chip('数字', _digits, (v) => _toggle(() => _digits = v)),
                  _chip('符号', _symbols, (v) => _toggle(() => _symbols = v)),
                  _chip('包含易混淆字符', _ambiguous, (v) => _toggle(() => _ambiguous = v)),
                ],
              ),
            ] else ...[
              ListTile(
                leading: const Icon(Icons.layers),
                title: const Text('单词数量'),
                trailing: Text('$_words'),
              ),
              Slider(
                value: _words.toDouble(),
                min: 2,
                max: 10,
                divisions: 8,
                label: '$_words',
                onChanged: (v) {
                  setState(() => _words = v.round());
                  _generate();
                },
              ),
              TextField(
                controller: _separatorController,
                decoration: const InputDecoration(labelText: '分隔符', border: InputBorder.none),
                onChanged: (v) {
                  _separator = v;
                  _generate();
                },
              ),
              DropdownButton<String>(
                value: _capitalization,
                items: const [
                  DropdownMenuItem(value: 'lower', child: Text('小写')),
                  DropdownMenuItem(value: 'upper', child: Text('大写')),
                  DropdownMenuItem(value: 'title', child: Text('首字母大写')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _capitalization = v);
                  _generate();
                },
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _generate,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重新生成'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () {
                    widget.onGenerate(_value);
                    Navigator.pop(context, _value);
                  },
                  icon: const Icon(Icons.check),
                  label: const Text('使用'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, ValueChanged<bool> onChanged) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onChanged,
    );
  }

  void _toggle(void Function() update) {
    update();
    _generate();
  }
}
