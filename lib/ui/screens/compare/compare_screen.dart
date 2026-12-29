import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/utils/report_period.dart';
import '../../theme/app_theme.dart';
import '../../widgets/period_bar.dart';

/// What is compared: the business's standing at the end of two periods, or
/// what was sold, spent and earned over them.
enum CompareSubject { standing, reports }

/// Whether more of a figure is good for the business.
enum _Better { higher, lower, neither }

class _Figure {
  final String label;
  final double value;
  final _Better better;
  final bool isTotal;

  const _Figure(this.label, this.value,
      {this.better = _Better.higher, this.isTotal = false});
}

class _PeriodFigures {
  final List<_Figure> figures;
  // Assets left out because when they were sold is not known.
  final int undatedAssets;

  const _PeriodFigures(this.figures, {this.undatedAssets = 0});
}

/// Opens the comparison from an app bar, starting with the period on show.
class CompareButton extends StatelessWidget {
  final CompareSubject subject;
  final PeriodSelection selection;

  const CompareButton(
      {super.key, required this.subject, required this.selection});

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CompareScreen(
            subject: subject,
            // Days of one's own have no period before them to start with.
            initial: selection.kind == null
                ? PeriodSelection.current(PeriodKind.monthly)
                : selection,
          ),
        ),
      ),
      icon: const Icon(Icons.compare_arrows, color: Colors.white),
      label: const Text('Compare', style: TextStyle(color: Colors.white)),
    );
  }
}

/// Any two days, weeks, months or years side by side.
class CompareScreen extends StatefulWidget {
  final CompareSubject subject;
  final PeriodSelection initial;

  const CompareScreen(
      {super.key, required this.subject, required this.initial});

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  final _db = DatabaseHelper();
  late PeriodKind _kind = widget.initial.kind!;
  late DateTime _first = widget.initial.anchor;
  late DateTime _second = shiftPeriod(_kind, _first, -1);
  _PeriodFigures? _firstFigures;
  _PeriodFigures? _secondFigures;
  bool _failed = false;
  // Counts loads, so a slower earlier one never overwrites a later one.
  int _loadCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final load = ++_loadCount;
    try {
      final figures =
          await Future.wait([_figuresFor(_first), _figuresFor(_second)]);
      if (!mounted || load != _loadCount) return;
      setState(() {
        _failed = false;
        _firstFigures = figures[0];
        _secondFigures = figures[1];
      });
    } catch (e) {
      debugPrint('Could not compare periods: $e');
      if (!mounted || load != _loadCount) return;
      setState(() => _failed = true);
    }
  }

  void _change(VoidCallback change) {
    setState(() {
      change();
      _failed = false;
      _firstFigures = _secondFigures = null;
    });
    _load();
  }

  Future<_PeriodFigures> _figuresFor(DateTime anchor) {
    final range = periodRange(_kind, anchor);
    return switch (widget.subject) {
      CompareSubject.standing => _standingFigures(range),
      CompareSubject.reports => _reportFigures(range),
    };
  }

  Future<_PeriodFigures> _standingFigures(DateTimeRange range) async {
    final now = DateTime.now();
    final s =
        await _db.getStandingBefore(range.end.isAfter(now) ? now : range.end);
    return _PeriodFigures([
      _Figure('Liquid cash', s.cash),
      _Figure('Stock value', s.stockValue),
      _Figure('Receivables', s.receivables),
      _Figure('Business saving', s.savingPlaced),
      _Figure('Investments', s.investments),
      _Figure('Assets', s.assetValue),
      _Figure('Payables', s.payables, better: _Better.lower),
      _Figure('Net position', s.net, isTotal: true),
    ], undatedAssets: s.undatedAssetCount);
  }

  Future<_PeriodFigures> _reportFigures(DateTimeRange range) async {
    final (start, end) = (range.start, range.end);
    final (sales, cogs, expenses, losses) = await (
      _db.getSalesTotalsForPeriod(start, end),
      _db.getCostOfGoodsSoldForPeriod(start, end),
      _db.getExpensesTotalForPeriod(start, end),
      _db.getStockLossesForPeriod(start, end),
    ).wait;
    final revenue = sales['total'] ?? 0;
    return _PeriodFigures([
      _Figure('Revenue', revenue),
      _Figure('Paid', sales['cash'] ?? 0),
      _Figure('Credit', sales['debt'] ?? 0, better: _Better.neither),
      // Grows along with sales, so more of it is not bad in itself.
      _Figure('Cost of goods sold', cogs, better: _Better.neither),
      _Figure('Expenses', expenses, better: _Better.lower),
      _Figure('Stock losses', losses, better: _Better.lower),
      _Figure('Net profit', revenue - cogs - expenses - losses, isTotal: true),
    ]);
  }

  String _label(DateTime anchor) =>
      periodLabel(_kind, anchor, DateTime.now());

  Future<void> _pick(DateTime anchor, ValueChanged<DateTime> set) async {
    final picked = await pickPeriod(context, _kind, anchor);
    if (picked != null && mounted) _change(() => set(picked));
  }

  @override
  Widget build(BuildContext context) {
    final standing = widget.subject == CompareSubject.standing;
    return Scaffold(
      appBar: AppBar(
        title: Text(standing ? 'Compare Standing' : 'Compare Reports'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  for (final kind in PeriodKind.values) ...[
                    PeriodChip(
                      label: periodKindLabel(kind),
                      selected: kind == _kind,
                      onTap: () => _change(() {
                        _kind = kind;
                        _first = DateTime.now();
                        _second = shiftPeriod(kind, _first, -1);
                      }),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  _periodRow(_first, (d) => _first = d),
                  Text('compared with',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                  _periodRow(_second, (d) => _second = d),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _results(standing),
        ],
      ),
    );
  }

  Widget _periodRow(DateTime anchor, ValueChanged<DateTime> set) {
    return PeriodNavigator(
      label: _label(anchor),
      subLabel: periodSubLabel(_kind, anchor),
      color: Theme.of(context).colorScheme.onSurface,
      onTap: () => _pick(anchor, set),
      onPrevious: () => _change(() => set(shiftPeriod(_kind, anchor, -1))),
      onNext: isCurrentOrLater(_kind, anchor, DateTime.now())
          ? null
          : () => _change(() => set(shiftPeriod(_kind, anchor, 1))),
    );
  }

  Widget _results(bool standing) {
    if (_failed) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Text('These periods could not be compared.'),
            TextButton(
                onPressed: () => _change(() {}), child: const Text('Try again')),
          ],
        ),
      );
    }
    final a = _firstFigures, b = _secondFigures;
    if (a == null || b == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final now = DateTime.now();
    final ongoing = {
      for (final d in [_first, _second])
        if (isCurrentOrLater(_kind, d, now)) _label(d),
    };
    final undated = a.undatedAssets > b.undatedAssets
        ? a.undatedAssets
        : b.undatedAssets;
    final notes = [
      'Amounts in $kCurrencySymbol. Difference is ${_label(_first)} minus '
          '${_label(_second)}: green is better for the business, red is worse.',
      if (standing) 'Each column is the standing at the end of its period.',
      for (final label in ongoing)
        '$label is not over yet, so its figures are so far.',
      if (undated > 0)
        '$undated sold or disposed ${undated == 1 ? 'asset is' : 'assets are'} '
            'left out, as the date is not known.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              children: [
                _columns([
                  for (final h in [
                    _label(_first),
                    _label(_second),
                    'Difference'
                  ])
                    Text(h,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[700])),
                ]),
                for (var i = 0; i < a.figures.length; i++) ...[
                  const Divider(height: 20),
                  _FigureRow(first: a.figures[i], second: b.figures[i]),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(note,
                style: TextStyle(fontSize: 12, color: Colors.grey[600])),
          ),
      ],
    );
  }
}

Widget _columns(List<Widget> cells) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: cells[i]),
        ],
      ],
    );

final _amountFmt = NumberFormat('#,##0', 'en_US');

/// A figure's name over its two amounts and their difference.
class _FigureRow extends StatelessWidget {
  final _Figure first;
  final _Figure second;

  const _FigureRow({required this.first, required this.second});

  @override
  Widget build(BuildContext context) {
    // Rounded first, so the difference always matches the amounts shown.
    final a = first.value.round(), b = second.value.round();
    final diff = a - b;
    final good = first.better == _Better.lower ? diff < 0 : diff > 0;
    final color = diff == 0 || first.better == _Better.neither
        ? Theme.of(context).colorScheme.onSurface
        : good
            ? AppTheme.successColor
            : AppTheme.errorColor;
    final sign = diff > 0 ? '+' : '';
    final weight = first.isTotal ? FontWeight.bold : FontWeight.w500;

    Widget amount(String text, [Color? color]) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(text,
              maxLines: 1,
              style:
                  TextStyle(fontSize: 14, fontWeight: weight, color: color)),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(first.label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: first.isTotal ? FontWeight.bold : null)),
        const SizedBox(height: 4),
        _columns([
          Align(
              alignment: Alignment.centerRight,
              child: amount(_amountFmt.format(a))),
          Align(
              alignment: Alignment.centerRight,
              child: amount(_amountFmt.format(b))),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              amount('$sign${_amountFmt.format(diff)}', color),
              if (b != 0 && diff != 0)
                Text('$sign${(diff / b.abs() * 100).toStringAsFixed(1)}%',
                    style: TextStyle(fontSize: 11, color: color)),
            ],
          ),
        ]),
      ],
    );
  }
}
