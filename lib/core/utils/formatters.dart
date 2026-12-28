import 'package:flutter/services.dart';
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

final _amountInputFmt = NumberFormat('#,##0.##', 'en_US');

/// An amount as it should appear inside an input field: "1,500,000".
String formatAmountInput(double amount) => _amountInputFmt.format(amount);

/// Reads an amount typed with or without thousands separators.
double? parseAmount(String? text) =>
    text == null ? null : double.tryParse(text.replaceAll(',', '').trim());

/// What is wrong with a typed selling price: missing, or less than the typed
/// [purchase] price. Null when nothing is.
String? sellingPriceError(String? selling, String? purchase) {
  final sell = parseAmount(selling);
  if (sell == null) return 'Required';
  final buy = parseAmount(purchase);
  return buy != null && sell < buy ? 'Less than the purchase price' : null;
}

/// Groups the digits of an amount with commas as the user types, keeping
/// up to [decimals] digits after the decimal point.
/// Turns typed letters into capitals, the way names are saved.
class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}

class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  final int decimals;
  ThousandsSeparatorInputFormatter({this.decimals = 2});

  static final _group = NumberFormat('#,##0', 'en_US');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = newValue.text.replaceAll(',', '');
    if (raw.isEmpty) return newValue.copyWith(text: '');
    final valid = RegExp(decimals > 0 ? '^\\d*\\.?\\d{0,$decimals}\$' : r'^\d*$');
    if (!valid.hasMatch(raw)) return oldValue;

    final dot = raw.indexOf('.');
    final intPart = dot < 0 ? raw : raw.substring(0, dot);
    final rest = dot < 0 ? '' : raw.substring(dot);
    final grouped =
        intPart.isEmpty ? (rest.isEmpty ? '' : '0') : _group.format(int.parse(intPart));
    final text = grouped + rest;

    // Keep the cursor after the same number of digits/dots as before.
    final cursor = newValue.selection.end.clamp(0, newValue.text.length);
    final kept = newValue.text.substring(0, cursor).replaceAll(',', '').length;
    var pos = 0, seen = 0;
    while (pos < text.length && seen < kept) {
      if (text[pos] != ',') seen++;
      pos++;
    }
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: pos));
  }
}

String formatDate(DateTime date) => _dateFmt.format(date);

/// Whole days from today to [date], negative when it has passed.
int daysUntil(DateTime date) {
  final now = DateTime.now();
  // In UTC, where every day has 24 hours.
  return DateTime.utc(date.year, date.month, date.day)
      .difference(DateTime.utc(now.year, now.month, now.day))
      .inDays;
}

/// How a due date stands today: "Overdue by 3 days", "Due today", "Due in 5
/// days".
String dueLabel(DateTime due) {
  final days = daysUntil(due);
  String count(int n) => n == 1 ? '1 day' : '$n days';
  if (days < 0) return 'Overdue by ${count(-days)}';
  if (days == 0) return 'Due today';
  return 'Due in ${count(days)}';
}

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
