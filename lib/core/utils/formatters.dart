import 'package:intl/intl.dart';
import '../constants.dart';

final _currencyFmt = NumberFormat('#,##0', 'en_US');
final _dateFmt = DateFormat('dd MMM yyyy');
final _dateTimeFmt = DateFormat('dd MMM yyyy HH:mm');
final _monthFmt = DateFormat('MMM yyyy');
final _shortDateFmt = DateFormat('dd/MM/yyyy');

String formatCurrency(double amount) =>
    '${_currencyFmt.format(amount.round())} $kCurrencySymbol';

String formatCurrencyCompact(double amount) {
  if (amount >= 1000000) {
    return '${(amount / 1000000).toStringAsFixed(1)}M $kCurrencySymbol';
  } else if (amount >= 1000) {
    return '${(amount / 1000).toStringAsFixed(0)}K $kCurrencySymbol';
  }
  return formatCurrency(amount);
}

String formatDate(DateTime date) => _dateFmt.format(date);

String formatDateTime(DateTime dt) => _dateTimeFmt.format(dt);

String formatMonth(DateTime date) => _monthFmt.format(date);

String formatShortDate(DateTime date) => _shortDateFmt.format(date);

String formatPercent(double value) => '${value.toStringAsFixed(1)}%';

String capitalize(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

String statusLabel(String status) {
  switch (status) {
    case 'open':
      return 'Open';
    case 'partial':
      return 'Partial';
    case 'paid':
      return 'Paid';
    case 'active':
      return 'Active';
    case 'sold':
      return 'Sold';
    case 'disposed':
      return 'Disposed';
    default:
      return capitalize(status);
  }
}
