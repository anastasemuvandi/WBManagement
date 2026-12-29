import '../utils/report_period.dart';
import 'receivable.dart';
import 'sale.dart';
import 'sale_item.dart';

/// A sale as the list shows it: with what was sold and how its debt stands
/// now, repayments included.
class SaleEntry {
  final Sale sale;
  final List<SaleItem> items;
  // The debt the sale left, when it left one.
  final Receivable? debt;

  const SaleEntry(this.sale, {this.items = const [], this.debt});

  /// What the customer still owes for it.
  double get owed {
    if (sale.debtAmount <= 0) return 0;
    final left = debt?.balance ?? sale.debtAmount;
    return left < 0.005 ? 0 : left;
  }

  /// What came in for it, at the sale or as repayments since.
  double get received => sale.totalAmount - owed;

  /// The gross profit on it, whether or not it is paid yet. Null when the
  /// cost of any item is not known.
  double? get profit {
    if (items.isEmpty) return null;
    var sum = 0.0;
    for (final i in items) {
      final p = i.profit;
      if (p == null) return null;
      sum += p;
    }
    return sum;
  }

  bool get isSettled => owed == 0;

  /// Left a debt that has since been paid in full.
  bool get isDebtPaid => isSettled && sale.debtAmount > 0;

  bool get isOverdue => !isSettled && (debt?.isOverdue ?? false);

  /// A sale to somebody whose name was not taken.
  bool get isWalkIn {
    final name = sale.customerName?.trim().toUpperCase() ?? '';
    return name.isEmpty || name == 'UNKNOWN';
  }

  String get customer => isWalkIn ? 'Walk-in' : sale.customerName!.trim();

  /// What was sold, e.g. "PINE PLANK × 3, OAK BEAM × 1".
  String get products =>
      items.map((i) => '${i.productName} × ${i.quantity}').join(', ');

  /// Whether each word of [query] is in the customer's name or phone, a
  /// product or the notes, or starts the total.
  bool matches(String query) {
    final text = [
      customer,
      sale.customerPhone ?? '',
      for (final i in items) i.productName,
      sale.notes ?? '',
    ].join('\n').toLowerCase();
    final total = sale.totalAmount.round().toString();
    return query.toLowerCase().split(RegExp(r'\s+')).every((word) =>
        word.isEmpty ||
        text.contains(word) ||
        RegExp(r'^\d[\d,]*$').hasMatch(word) &&
            total.startsWith(word.replaceAll(',', '')));
  }
}

/// Sales listed together, under a day, a month or a customer.
class SaleGroup {
  final String title;
  final List<SaleEntry> entries;

  const SaleGroup(this.title, this.entries);

  double get total => entries.fold(0, (sum, e) => sum + e.sale.totalAmount);
  double get received => entries.fold(0, (sum, e) => sum + e.received);
  double get owed => entries.fold(0, (sum, e) => sum + e.owed);

  /// The gross profit on the sales where it is known, null when on none.
  double? get profit {
    final known = entries.map((e) => e.profit).nonNulls;
    return known.isEmpty ? null : known.reduce((a, b) => a + b);
  }
}

/// The [entries], latest first, by day or by month.
List<SaleGroup> salesByDate(List<SaleEntry> entries, DateTime now,
    {required bool monthly}) {
  final kind = monthly ? PeriodKind.monthly : PeriodKind.daily;
  final groups = <DateTime, SaleGroup>{};
  for (final e in entries) {
    (groups[periodRange(kind, e.sale.date).start] ??=
            SaleGroup(periodLabel(kind, e.sale.date, now), []))
        .entries
        .add(e);
  }
  return groups.values.toList();
}

/// The [entries] by customer, who bought most first. Sales without a name
/// are together at the end.
List<SaleGroup> salesByCustomer(List<SaleEntry> entries) {
  final people = <String, SaleGroup>{};
  for (final e in entries) {
    (people[e.isWalkIn ? '' : e.customer.toUpperCase()] ??=
            SaleGroup(e.customer, []))
        .entries
        .add(e);
  }
  final walkIn = people.remove('');
  return [
    ...people.values.toList()..sort((a, b) => b.total.compareTo(a.total)),
    if (walkIn != null) walkIn,
  ];
}
