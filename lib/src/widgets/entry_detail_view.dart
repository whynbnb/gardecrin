import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../rust/api.dart' as api;
import '../state.dart';
import 'common.dart';
import 'entry_editor.dart';

class EntryDetailView extends StatefulWidget {
  final VaultController controller;
  final api.EntryDetail entry;
  final bool embedded;

  const EntryDetailView({
    super.key,
    required this.controller,
    required this.entry,
    this.embedded = false,
  });

  @override
  State<EntryDetailView> createState() => _EntryDetailViewState();
}

class _EntryDetailViewState extends State<EntryDetailView> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => widget.controller.tickTotp());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _edit() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EntryEditorPage(controller: widget.controller, existing: widget.entry),
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除条目'),
        content: const Text('条目将被移入回收站，可以在 KeePass/KeePassXC 中恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteEntry(widget.entry.uuid);
      if (!widget.embedded && mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.controller.detail ?? widget.entry;
    final totp = widget.controller.totp;
    final custom = entry.fields.where((f) {
      return !['Title', 'UserName', 'Password', 'URL', 'Notes'].contains(f.key);
    }).toList();
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(fieldValue(entry, 'Title').isEmpty ? '条目详情' : fieldValue(entry, 'Title')),
              actions: [
                IconButton(tooltip: '编辑', icon: const Icon(Icons.edit), onPressed: _edit),
                IconButton(tooltip: '删除', icon: const Icon(Icons.delete_outline), onPressed: _delete),
              ],
            ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.embedded)
            Row(
              children: [
                Expanded(
                  child: Text(
                    fieldValue(entry, 'Title'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                IconButton(tooltip: '编辑', icon: const Icon(Icons.edit), onPressed: _edit),
                IconButton(tooltip: '删除', icon: const Icon(Icons.delete_outline), onPressed: _delete),
              ],
            ),
          if (totp != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.timer),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('一次性验证码'),
                        Text(
                          totp.code,
                          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    CircleAvatar(
                      child: Text('${totp.secondsLeft}s'),
                    ),
                    IconButton(
                      tooltip: '复制验证码',
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                      importClipboard(totp.code);
                      },
                    ),
                  ],
                ),
              ),
            ),
          CopyableField(
            label: '用户名',
            value: fieldValue(entry, 'UserName'),
            icon: Icons.person,
          ),
          CopyableField(
            label: '密码',
            value: fieldValue(entry, 'Password'),
            secret: true,
            icon: Icons.password,
          ),
          CopyableField(
            label: '网址',
            value: fieldValue(entry, 'URL'),
            icon: Icons.link,
            onTap: () {
              final url = fieldValue(entry, 'URL');
              if (url.startsWith('http')) {
                // Intentionally no auto-launch; copy is the safe default.
                importClipboard(url);
              }
            },
          ),
          const SectionTitle('备注'),
          CopyableField(
            label: '备注',
            value: fieldValue(entry, 'Notes'),
            multiline: true,
            icon: Icons.notes,
          ),
          if (custom.isNotEmpty) const SectionTitle('自定义字段'),
          for (final field in custom)
            CopyableField(
              label: field.key,
              value: field.value,
              secret: field.protected,
              icon: field.protected ? Icons.lock : Icons.data_object,
            ),
          if (entry.attachments.isNotEmpty) const SectionTitle('附件'),
          for (final attachment in entry.attachments)
            ListTile(
              leading: const Icon(Icons.attachment),
              title: Text(attachment.name),
              subtitle: Text('${attachment.size} 字节'),
              onTap: () async {
                try {
                  final bytes = await api.getAttachment(
                    id: widget.controller.activeId!,
                    entryUuid: entry.uuid,
                    name: attachment.name,
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${attachment.name}：已读取 ${bytes.length} 字节')),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                  }
                }
              },
            ),
          if (entry.historyCount > 0)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('历史版本：${entry.historyCount}'),
            ),
        ],
      ),
    );
  }
}

void importClipboard(String value) {
  Clipboard.setData(ClipboardData(text: value));
}
