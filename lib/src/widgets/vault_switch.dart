import 'package:material_ui/material_ui.dart';

import '../platform/vault_registry.dart';
import '../state.dart';
import '../widgets/common.dart';

/// Dialog that lists registered databases and unlocks the chosen one.
/// Opening a database always closes the active one first (single active vault).
class VaultSwitchDialog extends StatelessWidget {
  final VaultController controller;

  const VaultSwitchDialog({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.swap_horiz_rounded, size: 20),
              SizedBox(width: 10),
              Text('切换密码库'),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '一次只解锁一个库。选择后将关闭当前库并解锁目标库。',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
                ),
                ErrorBanner(message: c.error, onDismiss: () => c.clearError()),
                if (c.databases.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(child: Text('还没有已添加的密码库')),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: c.databases.length,
                      itemBuilder: (context, index) {
                        final record = c.databases[index];
                        final active = record.path == c.activePath;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: active ? scheme.primary : scheme.primaryContainer,
                            child: Icon(
                              active ? Icons.check_rounded : Icons.vpn_key_outlined,
                              size: 18,
                              color: active ? scheme.onPrimary : scheme.onPrimaryContainer,
                            ),
                          ),
                          title: Text(record.name),
                          subtitle: Text(
                            record.path + (record.hasYubiKey ? ' · YubiKey' : ''),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                          ),
                          trailing: active
                              ? Text('当前', style: TextStyle(fontSize: 11, color: scheme.primary))
                              : FilledButton.tonal(
                                  onPressed: c.busy ? null : () => _unlock(context, record),
                                  child: const Text('解锁'),
                                ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          ],
        );
      },
    );
  }

  Future<void> _unlock(BuildContext context, VaultRecord record) async {
    final passwordController = TextEditingController();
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
            if (record.hasYubiKey)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('该库启用了 YubiKey，请在解锁界面使用 YubiKey 解锁。', style: TextStyle(fontSize: 11)),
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
    if (password == null || !context.mounted) return;
    await controller.unlockRecord(record, password);
    if (context.mounted && controller.isUnlocked) Navigator.pop(context);
  }
}
