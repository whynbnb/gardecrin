import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../platform/paths.dart';
import '../rust/api.dart' as api;
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/entry_editor.dart';
import '../widgets/history_dialog.dart';
import '../widgets/move_entry_dialog.dart';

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

  Future<void> _move() async {
    await showDialog(
      context: context,
      builder: (_) => MoveEntryDialog(controller: widget.controller, entry: widget.entry),
    );
  }

  Future<void> _clone() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('克隆条目'),
        content: const Text('将创建一个内容相同的新条目，标题追加「(副本)」。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('克隆')),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.cloneEntry(widget.entry, ' (副本)');
    }
  }

  Future<void> _delete() async {
    final recycleEnabled = widget.controller.meta?.recycleBinEnabled ?? true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除条目'),
        content: Text(recycleEnabled
            ? '条目将被移入回收站，可以在 KeePass / KeePassXC 中恢复。'
            : '回收站已禁用，条目将被永久删除，无法恢复。'),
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
    final scheme = Theme.of(context).colorScheme;
    final custom = entry.fields.where((f) {
      return !['Title', 'UserName', 'Password', 'URL', 'Notes'].contains(f.key);
    }).toList();

    final content = ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
      children: [
        _HeaderCard(
          entry: entry,
          onEdit: _edit,
          onDelete: _delete,
          onMove: _move,
          onClone: _clone,
          onAutoType: (Platform.isAndroid || Platform.isIOS)
              ? null
              : () async {
                  final username = fieldValue(entry, 'UserName');
                  final password = fieldValue(entry, 'Password');
                  if (password.isEmpty) return;
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('自动输入'),
                      content: const Text('将在 2 秒后向当前聚焦窗口输入用户名和密码。请先切换到目标窗口。'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('开始')),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  await Future.delayed(const Duration(seconds: 2));
                  try {
                    await AppPaths.autoType(username, password);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('自动输入失败：$e')),
                      );
                    }
                  }
                },
        ),
        if (totp != null) const SizedBox(height: 14),
        if (totp != null) _TotpCard(code: totp.code, secondsLeft: totp.secondsLeft),
        const SizedBox(height: 18),
        _Section(
          title: '凭据',
          children: [
            CopyableField(
              label: '用户名',
              value: fieldValue(entry, 'UserName'),
              icon: Icons.person_outline_rounded,
            ),
            CopyableField(
              label: '密码',
              value: fieldValue(entry, 'Password'),
              secret: true,
              icon: Icons.password_rounded,
            ),
          ],
        ),
        _Section(
          title: '位置',
          children: [
            CopyableField(
              label: '网址',
              value: fieldValue(entry, 'URL'),
              icon: Icons.link_rounded,
              onTap: fieldValue(entry, 'URL').isEmpty
                  ? null
                  : () async {
                      final url = fieldValue(entry, 'URL');
                      try {
                        if (Platform.isAndroid || Platform.isIOS) {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('网址已复制，请在浏览器打开')),
                            );
                          }
                        } else {
                          await AppPaths.openUrl(url);
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('无法打开链接：$e')),
                          );
                        }
                      }
                    },
            ),
          ],
        ),
        _Section(
          title: '备注',
          children: [
            CopyableField(
              label: '备注',
              value: fieldValue(entry, 'Notes'),
              multiline: true,
              icon: Icons.notes_rounded,
            ),
          ],
        ),
        if (custom.isNotEmpty)
          _Section(
            title: '自定义字段',
            children: [
              for (final field in custom)
                CopyableField(
                  label: field.key,
                  value: field.value,
                  secret: field.protected,
                  icon: field.protected ? Icons.lock_outline_rounded : Icons.data_object_rounded,
                ),
            ],
          ),
        _Section(
          title: '附件',
            children: [
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: scheme.secondaryContainer,
                  child: Icon(Icons.attach_file_rounded, size: 18, color: scheme.onSecondaryContainer),
                ),
                title: const Text('添加附件'),
                onTap: () async {
                  final picked = await AppPaths.pickAttachment();
                  if (picked == null) return;
                  await widget.controller.addAttachment(entry.uuid, AppPaths.displayName(picked.path), picked.bytes);
                },
              ),
              for (final attachment in entry.attachments)
                ListTile(
                  leading: const Icon(Icons.attachment_rounded),
                  title: Text(attachment.name),
                  subtitle: Text('${attachment.size} 字节'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '保存到文件',
                        icon: const Icon(Icons.save_alt_rounded, size: 18),
                        onPressed: () async {
                          try {
                            final bytes = await api.getAttachment(
                              id: widget.controller.activeId!,
                              entryUuid: entry.uuid,
                              name: attachment.name,
                            );
                            final target = await AppPaths.pickAttachmentSave(attachment.name);
                            if (target == null) return;
                            await File(target).writeAsBytes(bytes);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('附件已保存')),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                            }
                          }
                        },
                      ),
                      IconButton(
                        tooltip: '删除附件',
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('删除附件'),
                              content: Text('确定删除附件 ${attachment.name}？'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            await widget.controller.deleteAttachment(entry.uuid, attachment.name);
                          }
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (entry.historyCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 14, left: 4),
            child: TextButton.icon(
              icon: const Icon(Icons.history_rounded, size: 16),
              label: Text('历史版本 ${entry.historyCount} 个 · 查看与恢复'),
              onPressed: () async {
                await showDialog(
                  context: context,
                  builder: (_) => HistoryDialog(controller: widget.controller, entry: entry),
                );
              },
            ),
          ),
      ],
    );

    if (widget.embedded) return content;
    return Scaffold(
      appBar: AppBar(
        title: Text(fieldValue(entry, 'Title').isEmpty ? '条目详情' : fieldValue(entry, 'Title')),
        actions: [
          IconButton(tooltip: '编辑', icon: const Icon(Icons.edit_outlined), onPressed: _edit),
          IconButton(tooltip: '删除', icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
        ],
      ),
      body: content,
    );
  }
}

class _HeaderCard extends StatelessWidget {
  final api.EntryDetail entry;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onMove;
  final VoidCallback onClone;
  final VoidCallback? onAutoType;

  const _HeaderCard({
    required this.entry,
    required this.onEdit,
    required this.onDelete,
    required this.onMove,
    required this.onClone,
    this.onAutoType,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = fieldValue(entry, 'Title');
    final username = fieldValue(entry, 'UserName');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: scheme.primary,
                child: Icon(Icons.key_rounded, color: scheme.onPrimary, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? '(无标题)' : title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      username.isEmpty ? '未设置用户名' : username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Keep actions on their own row so narrow portrait screens give the
          // title the full width instead of squeezing it one character wide.
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 2,
            runSpacing: 2,
            children: [
              Tooltip(
                message: '复制标题',
                child: IconButton(
                  icon: const Icon(Icons.copy_all_outlined, size: 19),
                  onPressed: () => _copy(title),
                ),
              ),
              if (onAutoType != null)
                Tooltip(
                  message: '自动输入（聚焦目标窗口后点击）',
                  child: IconButton(
                    icon: const Icon(Icons.keyboard_rounded, size: 19),
                    onPressed: onAutoType,
                  ),
                ),
              Tooltip(
                message: '克隆条目',
                child: IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 19),
                  onPressed: onClone,
                ),
              ),
              Tooltip(
                message: '移动条目',
                child: IconButton(
                  icon: const Icon(Icons.move_down_rounded, size: 19),
                  onPressed: onMove,
                ),
              ),
              Tooltip(
                message: '编辑条目',
                child: IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: onEdit,
                ),
              ),
              Tooltip(
                message: '删除条目',
                child: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 19),
                  onPressed: onDelete,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
  }
}

class _TotpCard extends StatelessWidget {
  final String code;
  final int secondsLeft;

  const _TotpCard({required this.code, required this.secondsLeft});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.secondary.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_rounded, color: scheme.onSecondaryContainer),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '一次性验证码',
                style: TextStyle(fontSize: 11, color: scheme.onSecondaryContainer.withValues(alpha: 0.8)),
              ),
              const SizedBox(height: 2),
              Text(
                code,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('${secondsLeft}s', style: TextStyle(fontSize: 12, color: scheme.onSurface)),
          ),
          IconButton(
            tooltip: '复制验证码',
            icon: const Icon(Icons.copy_rounded, size: 19),
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
