import 'package:flutter/material.dart';
import 'ui/theme/app_theme.dart';
import 'ui/screens/main_screen.dart';

class TimberBManagementApp extends StatelessWidget {
  const TimberBManagementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TimberB Management',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const MainScreen(),
    );
  }
}
