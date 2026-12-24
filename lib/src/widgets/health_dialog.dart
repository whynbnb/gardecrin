import 'package:material_ui/material_ui.dart';

import '../rust/api.dart' as api;
import '../state.dart';

/// Password health report: weak, reused, empty, expired entries and stats.
class HealthDialog extends StatefulWidget {
  final VaultController controller;

  const HealthDialog({super.key, required this.controller});

  @override
  State<HealthDialog> createState() => _HealthDialogState();
}

class _HealthDialogState extends State<HealthDialog> {
  late api.HealthReport _report;

  @override
  void initState() {
    super.initState();
    _report = widget.controller.healthReport();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.health_and_safety_rounded, size: 20),
          SizedBox(width: 10),
          Text('密码健康报告'),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _Stat(label: '条目总数', value: '${_report.totalEntries}', color: scheme.primary),
                _Stat(label: '弱密码', value: '${_report.weak}', color: scheme.error),
                _Stat(label: '常见密码', value: '${_report.common}', color: scheme.error),
                _Stat(label: '重复使用', value: '${_report.reused}', color: scheme.tertiary),
                _Stat(label: '空密码', value: '${_report.empty}', color: scheme.error),
                _Stat(label: '已过期', value: '${_report.expired}', color: scheme.tertiary),
                _Stat(label: '无用户名', value: '${_report.noUsername}', color: scheme.onSurfaceVariant),
              ],
            ),
            const SizedBox(height: 16),
            if (_report.issues.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('未发现问题')),
              )
            else ...[
              Text('问题条目（${_report.issues.length}）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _report.issues.length,
                  itemBuilder: (context, index) {
                    final issue = _report.issues[index];
                    final color = issue.kind == 'weak' || issue.kind == 'empty' || issue.kind == 'common'
                        ? scheme.error
                        : scheme.tertiary;
                    return ListTile(
                      dense: true,
                      leading: Icon(Icons.warning_amber_rounded, size: 18, color: color),
                      title: Text(issue.title.isEmpty ? '(无标题)' : issue.title, style: const TextStyle(fontSize: 13)),
                      subtitle: Text(issue.detail, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                      onTap: () async {
                        await widget.controller.openEntry(issue.uuid);
                        if (context.mounted) Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _Stat({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
