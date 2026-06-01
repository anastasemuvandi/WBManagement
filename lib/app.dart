import 'package:flutter/material.dart';
import 'ui/theme/app_theme.dart';
import 'ui/screens/main_screen.dart';

class WBManagementApp extends StatelessWidget {
  const WBManagementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WB Management',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const MainScreen(),
    );
  }
}
