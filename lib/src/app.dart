import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'branding.dart';
import 'screens/desktop.dart';
import 'screens/mobile.dart';
import 'screens/unlock.dart';
import 'state.dart';
import 'theme.dart';

class GardecrinApp extends StatefulWidget {
  const GardecrinApp({super.key});

  @override
  State<GardecrinApp> createState() => _GardecrinAppState();
}

class _GardecrinAppState extends State<GardecrinApp> {
  final VaultController controller = VaultController();

  @override
  void initState() {
    super.initState();
    controller.addListener(() {
      if (mounted) setState(() {});
    });
    controller.onLocked = () {
      if (mounted) setState(() {});
    };
    controller.initialize();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  static bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appDisplayName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: controller.isUnlocked
          ? (_isMobile
              ? MobileShell(controller: controller)
              : DesktopShell(controller: controller))
          : UnlockScreen(controller: controller),
    );
  }
}
