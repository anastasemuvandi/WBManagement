import 'cash_account.dart';

/// What the business has and owes at one moment.
class BusinessStanding {
  /// The accounts there were, each with its balance at that moment.
  final List<CashAccount> accounts;
  final double stockValue;
  final int stockPieces;
  final int productCount;
  final double saleDebts;
  // Advances to suppliers and money lent.
  final double otherDebts;
  // Business saving placed, neither a debt nor an investment.
  final double savingPlaced;
  final double investments;
  final int investmentCount;
  final double assetValue;
  final int assetCount;
  // Assets left out because when they were sold or disposed is not known.
  final int undatedAssetCount;
  final double payables;
  final int payableCount;

  const BusinessStanding({
    required this.accounts,
    required this.stockValue,
    required this.stockPieces,
    required this.productCount,
    required this.saleDebts,
    required this.otherDebts,
    this.savingPlaced = 0,
    required this.investments,
    required this.investmentCount,
    required this.assetValue,
    required this.assetCount,
    this.undatedAssetCount = 0,
    required this.payables,
    required this.payableCount,
  });

  double get cash => accounts.fold(0, (sum, a) => sum + a.balance);

  double get receivables => saleDebts + otherDebts;

  double get net =>
      cash +
      stockValue +
      receivables +
      savingPlaced +
      investments +
      assetValue -
      payables;
}
