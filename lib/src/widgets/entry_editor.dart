import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';
import 'generator.dart';
import 'icon_picker.dart';

class _EditableField {
  String key;
  String value;
  bool protected;
  bool obscured;
  late TextEditingController keyController;
  late TextEditingController valueController;

  _EditableField({required this.key, required this.value, required this.protected})
      : obscured = protected {
    keyController = TextEditingController(text: key);
    valueController = TextEditingController(text: value);
  }

  void dispose() {
    keyController.dispose();
    valueController.dispose();
  }
}

class EntryEditorPage extends StatefulWidget {
  final VaultController controller;
  final api.EntryDetail? existing;

  const EntryEditorPage({super.key, required this.controller, this.existing});

  @override
  State<EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends State<EntryEditorPage> {
  final _titleController = TextEditingController();
  final _tagsController = TextEditingController();
  final List<_EditableField> _fields = [];
  int _iconId = 0;
  bool _saving = false;
  bool _expires = false;
  DateTime _expiry = DateTime.now().add(const Duration(days: 30));
  String? _customIconUuid;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing == null) {
      for (final key in ['Title', 'UserName', 'Password', 'URL', 'Notes']) {
        _fields.add(_EditableField(key: key, value: '', protected: key == 'Password'));
      }
      _iconId = 0;
    } else {
      _iconId = existing.iconId;
      _tagsController.text = existing.tags;
      _expires = existing.expires;
      _customIconUuid = existing.customIconUuid;
      if (existing.expiry.isNotEmpty) {
        _expiry = DateTime.tryParse(existing.expiry) ?? _expiry;
      }
      for (final field in existing.fields) {
        _fields.add(_EditableField(
          key: field.key,
          value: field.value,
          protected: field.protected,
        ));
      }
      _titleController.text = _value('Title');
    }
    for (final f in _fields) {
      f.valueController.addListener(() => f.value = f.valueController.text);
    }
  }

  String _value(String key) {
    for (final f in _fields) {
      if (f.key == key) return f.valueController.text;
    }
    return '';
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final detail = api.EntryDetail(
        uuid: widget.existing?.uuid ?? '',
        groupUuid: widget.existing?.groupUuid ?? '',
        iconId: _iconId,
        tags: _tagsController.text,
        fields: _fields
            .where((f) => f.key.trim().isNotEmpty)
            .map((f) => api.FieldDto(key: f.key.trim(), value: f.value, protected: f.protected))
            .toList(),
        attachments: widget.existing?.attachments ?? const [],
        created: widget.existing?.created ?? '',
        modified: widget.existing?.modified ?? '',
        historyCount: widget.existing?.historyCount ?? 0,
        hasTotp: widget.existing?.hasTotp ?? false,
        expires: _expires,
        expiry: _expires ? _expiry.toUtc().toIso8601String() : (widget.existing?.expiry ?? ''),
        customIconUuid: _customIconUuid ?? '',
      );
      await widget.controller.upsertEntry(detail);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openGenerator(int index) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => GeneratorSheet(onGenerate: (value) => value),
    );
    if (result != null && mounted) {
      setState(() => _fields[index].valueController.text = result);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _tagsController.dispose();
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? '新建条目' : '编辑条目'),
        actions: [
          IconButton(
            tooltip: '保存',
            icon: _saving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(iconForId(_iconId), size: 20, color: scheme.onPrimaryContainer),
            ),
            title: const Text('条目图标', style: TextStyle(fontSize: 13)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final result = await showDialog<(int?, String?)>(
                context: context,
                builder: (_) => IconPickerDialog(
                  controller: widget.controller,
                  currentIconId: _iconId,
                  currentCustomUuid: _customIconUuid,
                ),
              );
              if (result != null) {
                setState(() {
                  if (result.$1 != null) _iconId = result.$1!;
                  _customIconUuid = result.$2;
                });
              }
            },
          ),
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(labelText: '标题', prefixIcon: Icon(Icons.title)),
            onChanged: (value) {
              final index = _fields.indexWhere((f) => f.key == 'Title');
              if (index >= 0) {
                _fields[index].value = value;
                _fields[index].valueController.text = value;
              }
            },
          ),
          TextField(
            controller: _tagsController,
            decoration: const InputDecoration(labelText: '标签（以逗号分隔）', prefixIcon: Icon(Icons.label)),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  value: _expires,
                  title: const Text('设置过期时间', style: TextStyle(fontSize: 13)),
                  secondary: const Icon(Icons.event_busy_outlined),
                  onChanged: (v) => setState(() => _expires = v),
                ),
                if (_expires)
                  ListTile(
                    title: Text(
                      '到期：${_expiry.toLocal().toString().split('.').first}',
                      style: const TextStyle(fontSize: 13),
                    ),
                    trailing: const Icon(Icons.calendar_today_outlined),
                    onTap: () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _expiry,
                        firstDate: DateTime.now().subtract(const Duration(days: 365)),
                        lastDate: DateTime.now().add(const Duration(days: 3650)),
                      );
                      if (date != null) setState(() => _expiry = date);
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Title is edited by the dedicated field above; don't render a
          // second, unsynchronised Title row.
          for (var i = 0; i < _fields.length; i++)
            if (_fields[i].key != 'Title') _fieldTile(i),
          TextButton.icon(
            onPressed: () {
              setState(() {
                _fields.add(_EditableField(key: '', value: '', protected: false));
              });
            },
            icon: const Icon(Icons.add),
            label: const Text('添加自定义字段'),
          ),
        ],
      ),
    );
  }

  Widget _fieldTile(int index) {
    final field = _fields[index];
    final keyField = TextField(
      controller: field.keyController,
      decoration: const InputDecoration(labelText: '字段名', isDense: true),
      onChanged: (v) => setState(() => field.key = v),
    );
    final valueField = TextField(
      controller: field.valueController,
      maxLines: field.key == 'Notes' ? 4 : 1,
      obscureText: field.protected && field.obscured,
      decoration: InputDecoration(
        labelText: '值',
        isDense: true,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (field.key == 'Password')
              IconButton(
                tooltip: '生成密码',
                icon: const Icon(Icons.casino),
                onPressed: () => _openGenerator(index),
              ),
            if (field.protected)
              IconButton(
                tooltip: field.obscured ? '显示' : '隐藏',
                icon: Icon(field.obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => field.obscured = !field.obscured),
              ),
          ],
        ),
      ),
    );
    final fieldActions = [
      IconButton(
        tooltip: field.protected ? '已保护' : '保护此字段',
        icon: Icon(field.protected ? Icons.lock : Icons.lock_outline),
        color: field.protected ? Theme.of(context).colorScheme.primary : null,
        onPressed: () => setState(() => field.protected = !field.protected),
      ),
      IconButton(
        tooltip: '删除字段',
        icon: const Icon(Icons.delete_outline),
        onPressed: () {
          setState(() {
            field.dispose();
            _fields.removeAt(index);
          });
        },
      ),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 560) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 140, child: keyField),
                  const SizedBox(width: 8),
                  Expanded(child: valueField),
                  ...fieldActions,
                ],
              );
            }
            // Portrait phones: stack key and value so controls have room to
            // breathe and the value never collapses to a sliver.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: keyField),
                    ...fieldActions,
                  ],
                ),
                const SizedBox(height: 8),
                valueField,
              ],
            );
          },
        ),
      ),
    );
  }
}
