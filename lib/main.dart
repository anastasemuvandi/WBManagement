import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'core/family/family_provider.dart';
import 'core/providers/product_provider.dart';
import 'core/providers/sale_provider.dart';
import 'core/providers/expense_provider.dart';
import 'core/providers/receivable_provider.dart';
import 'core/providers/payable_provider.dart';
import 'core/providers/asset_provider.dart';
import 'core/providers/dashboard_provider.dart';
import 'core/providers/cash_account_provider.dart';
import 'core/providers/reserve_provider.dart';
import 'core/security/app_lock.dart';
import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppLock()..load(), lazy: false),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => SaleProvider()),
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
        ChangeNotifierProvider(create: (_) => ReceivableProvider()),
        ChangeNotifierProvider(create: (_) => PayableProvider()),
        ChangeNotifierProvider(create: (_) => AssetProvider()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
        ChangeNotifierProvider(create: (_) => CashAccountProvider()),
        ChangeNotifierProvider(create: (_) => FamilyProvider()),
        ChangeNotifierProvider(create: (_) => ReserveProvider()),
      ],
      child: const TimberBManagementApp(),
    ),
  );
}
