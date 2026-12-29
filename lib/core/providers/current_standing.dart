import '../models/business_standing.dart';
import 'asset_provider.dart';
import 'cash_account_provider.dart';
import 'payable_provider.dart';
import 'product_provider.dart';
import 'receivable_provider.dart';

/// What the business has and owes now, from what is loaded.
BusinessStanding currentStanding({
  required CashAccountProvider cash,
  required ProductProvider products,
  required ReceivableProvider receivables,
  required PayableProvider payables,
  required AssetProvider assets,
}) {
  final active = products.activeProducts;
  final debts = receivables.openDebtReceivables;
  return BusinessStanding(
    accounts: cash.accounts,
    stockValue: products.totalStockValue,
    stockPieces: active.fold(0, (s, p) => s + p.quantityInPieces),
    productCount: active.length,
    saleDebts: debts
        .where((r) => r.category == 'sale')
        .fold(0, (s, r) => s + r.balance),
    otherDebts: debts
        .where((r) => r.category != 'sale')
        .fold(0, (s, r) => s + r.balance),
    savingPlaced: receivables.totalSavings,
    investments: receivables.totalInvestments,
    investmentCount: receivables.openInvestments.length,
    assetValue: assets.totalCurrentValue,
    assetCount: assets.activeAssets.length,
    payables: payables.totalOutstanding,
    payableCount: payables.openPayables.length,
  );
}
