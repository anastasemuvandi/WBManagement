import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'family_style.dart';

/// Opens a calculator keypad. Returns the computed amount when the user taps
/// "Use amount", or null if dismissed. [initial] pre-fills the expression.
Future<double?> showCalculatorSheet(BuildContext context, {double? initial}) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _CalculatorSheet(initial: initial),
  );
}

const _ops = ['+', '−', '×', '÷'];

/// Evaluates an expression of numbers and + − × ÷ with normal precedence
/// (× ÷ before + −). Returns null when incomplete or invalid (e.g. ÷ 0).
/// A trailing operator is ignored so a live result can be shown while typing.
double? evaluateExpression(String expr) {
  var tokens = <String>[];
  var num = '';
  for (final ch in expr.split('')) {
    if (_ops.contains(ch)) {
      if (num.isEmpty) return null;
      tokens.add(num);
      tokens.add(ch);
      num = '';
    } else {
      num += ch;
    }
  }
  if (num.isNotEmpty) {
    tokens.add(num);
  } else if (tokens.isNotEmpty) {
    tokens = tokens.sublist(0, tokens.length - 1); // drop trailing operator
  }
  if (tokens.isEmpty) return null;

  // First pass: × and ÷.
  final terms = <Object>[]; // double or '+'/'−'
  double? current = double.tryParse(tokens[0]);
  if (current == null) return null;
  for (var i = 1; i < tokens.length; i += 2) {
    final op = tokens[i];
    final next = double.tryParse(tokens[i + 1]);
    if (next == null) return null;
    if (op == '×') {
      current = current! * next;
    } else if (op == '÷') {
      if (next == 0) return null;
      current = current! / next;
    } else {
      terms
        ..add(current!)
        ..add(op);
      current = next;
    }
  }
  terms.add(current!);

  // Second pass: + and −.
  var result = terms[0] as double;
  for (var i = 1; i < terms.length; i += 2) {
    final n = terms[i + 1] as double;
    result = terms[i] == '+' ? result + n : result - n;
  }
  return (result * 100).roundToDouble() / 100;
}

final _group = NumberFormat('#,##0.##', 'en_US');

String _fmt(double v) => _group.format(v);

/// Shows the expression with thousand separators on each number.
String _pretty(String expr) => expr.splitMapJoin(
      RegExp(r'\d+(\.\d*)?'),
      onMatch: (m) {
        final s = m[0]!;
        final dot = s.indexOf('.');
        final intPart = dot == -1 ? s : s.substring(0, dot);
        final grouped = intPart.length > 15
            ? intPart
            : NumberFormat('#,##0', 'en_US').format(int.parse(intPart));
        return dot == -1 ? grouped : grouped + s.substring(dot);
      },
      onNonMatch: (s) => s.split('').map((c) => ' $c ').join(),
    );

class _CalculatorSheet extends StatefulWidget {
  final double? initial;
  const _CalculatorSheet({this.initial});

  @override
  State<_CalculatorSheet> createState() => _CalculatorSheetState();
}

class _CalculatorSheetState extends State<_CalculatorSheet> {
  late String _expr;

  @override
  void initState() {
    super.initState();
    final v = widget.initial;
    _expr = (v == null || v <= 0)
        ? ''
        : (v == v.truncateToDouble() ? v.toInt().toString() : v.toString());
  }

  String get _lastNumber {
    final i = _expr.lastIndexOf(RegExp('[+−×÷]'));
    return i == -1 ? _expr : _expr.substring(i + 1);
  }

  void _press(String key) {
    if (key == '00') {
      _press('0');
      _press('0');
      return;
    }
    setState(() {
      switch (key) {
        case 'C':
          _expr = '';
        case '⌫':
          if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1);
        case '=':
          final r = evaluateExpression(_expr);
          if (r != null && r >= 0) {
            _expr =
                r == r.truncateToDouble() ? r.toInt().toString() : r.toString();
          }
        case '.':
          if (_lastNumber.contains('.')) return;
          _expr += _lastNumber.isEmpty ? '0.' : '.';
        default:
          if (_ops.contains(key)) {
            if (_expr.isEmpty) return;
            // Replace a trailing operator instead of stacking two.
            if (_ops.contains(_expr[_expr.length - 1])) {
              _expr = _expr.substring(0, _expr.length - 1);
            }
            _expr += key;
          } else {
            // Digit: max 2 decimals, max 15 integer digits per number.
            final n = _lastNumber;
            final dot = n.indexOf('.');
            if (dot != -1 && n.length - dot > 2) return;
            if (dot == -1 && n.length >= 15) return;
            if (n == '0') _expr = _expr.substring(0, _expr.length - 1);
            _expr += key;
          }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = evaluateExpression(_expr);
    final hasOp = _expr.contains(RegExp('[+−×÷]'));
    final canUse = result != null && result > 0;

    Widget key(String k, {Color? color, Color? bg, int flex = 1}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Material(
              color: bg ?? const Color(0xFFF1F3F5),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _press(k),
                child: SizedBox(
                  height: 56,
                  child: Center(
                    child: k == '⌫'
                        ? Icon(Icons.backspace_outlined,
                            color: color ?? kTextPrimary, size: 22)
                        : Text(k,
                            style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                                color: color ?? kTextPrimary)),
                  ),
                ),
              ),
            ),
          ),
        );

    const opBg = kPrimaryLight;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: kDivider, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kPrimaryLight,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _expr.isEmpty ? '0' : _pretty(_expr),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: hasOp ? 18 : 30,
                        fontWeight: hasOp ? FontWeight.w500 : FontWeight.w700,
                        color: hasOp ? kTextSecondary : kTextPrimary),
                  ),
                  if (hasOp) ...[
                    const SizedBox(height: 4),
                    Text(
                      result == null ? '—' : '= ${_fmt(result)} RWF',
                      style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: result != null && result < 0
                              ? kDanger
                              : kPrimary),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              key('C', color: kDanger),
              key('⌫'),
              key('÷', color: kPrimary, bg: opBg),
              key('×', color: kPrimary, bg: opBg),
            ]),
            Row(children: [
              key('7'),
              key('8'),
              key('9'),
              key('−', color: kPrimary, bg: opBg),
            ]),
            Row(children: [
              key('4'),
              key('5'),
              key('6'),
              key('+', color: kPrimary, bg: opBg),
            ]),
            Row(children: [
              key('1'),
              key('2'),
              key('3'),
              key('=', color: kPrimary, bg: opBg),
            ]),
            Row(children: [
              key('0', flex: 2),
              key('.'),
              key('00'),
            ]),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: canUse ? () => Navigator.pop(context, result) : null,
                icon: const Icon(Icons.check),
                label: Text(canUse
                    ? 'Use ${_fmt(result)} RWF'
                    : result != null && result < 0
                        ? 'Result can\'t be negative'
                        : 'Use amount'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
