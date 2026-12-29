import 'package:flutter/material.dart';
import 'ui/theme/app_theme.dart';
import 'ui/screens/main_screen.dart';
import 'ui/screens/security/app_lock_gate.dart';

class TimberBManagementApp extends StatelessWidget {
  const TimberBManagementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AppLockGate(
      child: MaterialApp(
        title: 'TimberB Management',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        // Over every screen and dialog.
        builder: (_, child) => AppLockCover(child: child!),
        home: const MainScreen(),
      ),
    );
  }
}
