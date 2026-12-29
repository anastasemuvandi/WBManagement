import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../core/family/family_provider.dart';
import '../core/providers/asset_provider.dart';
import '../core/providers/cash_account_provider.dart';
import '../core/providers/dashboard_provider.dart';
import '../core/providers/expense_provider.dart';
import '../core/providers/payable_provider.dart';
import '../core/providers/product_provider.dart';
import '../core/providers/receivable_provider.dart';
import '../core/providers/reserve_provider.dart';
import '../core/providers/sale_provider.dart';

/// Reads everything from the database again, after all of it changed.
Future<void> reloadAllProviders(BuildContext context) => Future.wait([
      context.read<ProductProvider>().load(),
      context.read<SaleProvider>().load(),
      context.read<ExpenseProvider>().load(),
      context.read<ReceivableProvider>().load(),
      context.read<PayableProvider>().load(),
      context.read<AssetProvider>().load(),
      context.read<DashboardProvider>().load(),
      context.read<CashAccountProvider>().load(),
      context.read<FamilyProvider>().loadAll(),
      context.read<ReserveProvider>().load(),
    ]);
