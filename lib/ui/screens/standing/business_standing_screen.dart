import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/business_standing.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/report_period.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/period_bar.dart';
import '../compare/compare_screen.dart';
import 'standing_trend_card.dart';

/// What the business has and owes at the end of the period chosen, or now
/// while that period is still going on, and how that changed over it.
class BusinessStandingScreen extends StatefulWidget {
  const BusinessStandingScreen({super.key});

  @override
  State<BusinessStandingScreen> createState() => _BusinessStandingScreenState();
}

class _BusinessStandingScreenState extends State<BusinessStandingScreen> {
  final _db = DatabaseHelper();
  PeriodSelection _selection = PeriodSelection.current(PeriodKind.monthly);
  // The standing as the period started, and as it ended if it has.
  BusinessStanding? _opening;
  BusinessStanding? _closing;
  // What the graph shows, with the net position as each step starts; the
  // last one ends in the standing shown.
  List<PeriodStep> _steps = const [];
  List<double>? _trend;
  // Counts loads, so a slower earlier one never overwrites a later one.
  int _loadCount = 0;

  late final CashAccountProvider _cash;
  late final ProductProvider _products;
  late final ReceivableProvider _receivables;
  late final PayableProvider _payables;
  late final AssetProvider _assets;
  late final Listenable _sources;

  bool get _isPast => !_selection.range.end.isAfter(DateTime.now());

  @override
  void initState() {
    super.initState();
    _cash = context.read<CashAccountProvider>();
    _products = context.read<ProductProvider>();
    _receivables = context.read<ReceivableProvider>();
    _payables = context.read<PayableProvider>();
    _assets = context.read<AssetProvider>();
    _sources =
        Listenable.merge([_cash, _products, _receivables, _payables, _assets]);
    _sources.addListener(_onDataChanged);
    _load();
  }

  @override
  void dispose() {
    _sources.removeListener(_onDataChanged);
    super.dispose();
  }

  bool get _sourcesLoading =>
      _cash.loading ||
      _products.loading ||
      _receivables.loading ||
      _payables.loading ||
      _assets.loading;

  void _onDataChanged() {
    // The last of them to finish loading notifies again.
    if (!_sourcesLoading) _load();
  }

  Future<void> _load() async {
    final load = ++_loadCount;
    final range = _selection.range;
    final past = _isPast;
    final opening = await _db.getStandingBefore(range.start);
    final closing = past ? await _db.getStandingBefore(range.end) : null;
    if (!mounted || load != _loadCount) return;
    setState(() {
      _opening = opening;
      _closing = closing;
    });
    final steps = periodSteps(_selection, DateTime.now());
    final trend = <double>[];
    for (final step in steps) {
      final standing = step.start == range.start
          ? opening
          : await _db.getStandingBefore(step.start);
      if (!mounted || load != _loadCount) return;
      trend.add(standing.net);
    }
    setState(() {
      _steps = steps;
      _trend = trend;
    });
  }

  void _select(PeriodSelection selection) {
    setState(() {
      _selection = selection;
      _opening = _closing = null;
      _trend = null;
    });
    _load();
  }

  Future<void> _refresh() async {
    await Future.wait([
      _cash.load(),
      _products.load(),
      _receivables.load(),
      _payables.load(),
      _assets.load(),
    ]);
  }

  BusinessStanding _current() {
    final active = _products.activeProducts;
    final debts = _receivables.openDebtReceivables;
    return BusinessStanding(
      accounts: _cash.accounts,
      stockValue: _products.totalStockValue,
      stockPieces: active.fold(0, (s, p) => s + p.quantityInPieces),
      productCount: active.length,
      saleDebts: debts
          .where((r) => r.category == 'sale')
          .fold(0, (s, r) => s + r.balance),
      otherDebts: debts
          .where((r) => r.category != 'sale')
          .fold(0, (s, r) => s + r.balance),
      savingPlaced: _receivables.totalSavings,
      investments: _receivables.totalInvestments,
      investmentCount: _receivables.openInvestments.length,
      assetValue: _assets.totalCurrentValue,
      assetCount: _assets.activeAssets.length,
      payables: _payables.totalOutstanding,
      payableCount: _payables.openPayables.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final past = _isPast;
    final end = _selection.range.end;
    final asOf =
        past ? DateTime(end.year, end.month, end.day - 1) : DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Business Standing'),
            Text(
              'As of ${formatDate(asOf)}',
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                  color: Colors.white70),
            ),
          ],
        ),
        actions: [
          CompareButton(
              subject: CompareSubject.standing, selection: _selection),
        ],
        bottom: PeriodBar(selection: _selection, onChanged: _select),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListenableBuilder(
          listenable: _sources,
          builder: (_, __) {
            final standing = past ? _closing : _current();
            if (standing == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return _buildStanding(standing, past: past);
          },
        ),
      ),
    );
  }

  Widget _buildStanding(BusinessStanding s, {required bool past}) {
    final opening = _opening;
    final trend = _trend;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Section(
          title: 'LIQUID CASH',
          icon: Icons.account_balance_wallet_outlined,
          color: AppTheme.cashColor,
          rows: [
            ...s.accounts.map((a) => _Row(
                  label: a.name,
                  sublabel: a.typeLabel,
                  value: a.balance,
                )),
            if (s.accounts.isEmpty)
              _EmptyRow(
                  label: past
                      ? 'No accounts yet'
                      : 'No accounts — add in Finance → Accounts'),
          ],
          total: s.cash,
          showTotal: s.accounts.length > 1,
        ),
        const SizedBox(height: 12),
        _Section(
          title: 'STOCK (GOODS)',
          icon: Icons.inventory_2_outlined,
          color: Colors.blue,
          rows: [
            _Row(
              label: 'Inventory value',
              sublabel:
                  '${s.stockPieces} pcs across ${s.productCount} product(s)',
              value: s.stockValue,
            ),
          ],
          total: s.stockValue,
          showTotal: false,
        ),
        const SizedBox(height: 12),
        _Section(
          title: 'RECEIVABLES (OWED TO YOU)',
          icon: Icons.call_received_outlined,
          color: AppTheme.infoColor,
          rows: [
            if (s.saleDebts > 0)
              _Row(label: 'From debt sales', value: s.saleDebts),
            if (s.otherDebts > 0)
              _Row(label: 'Advances & loans given', value: s.otherDebts),
            if (s.receivables <= 0)
              const _EmptyRow(label: 'Nothing outstanding'),
          ],
          total: s.receivables,
          showTotal: s.saleDebts > 0 && s.otherDebts > 0,
        ),
        const SizedBox(height: 12),
        if (s.savingPlaced > 0) ...[
          _Section(
            title: 'BUSINESS SAVING',
            icon: Icons.account_balance_outlined,
            color: Colors.indigo,
            rows: [_Row(label: 'Saving placed', value: s.savingPlaced)],
            total: s.savingPlaced,
            showTotal: false,
          ),
          const SizedBox(height: 12),
        ],
        if (s.investmentCount > 0) ...[
          _Section(
            title: 'INVESTMENTS',
            icon: Icons.savings_outlined,
            color: Colors.teal,
            rows: [
              _Row(
                label: 'Capital invested',
                sublabel: '${s.investmentCount} investment(s)',
                value: s.investments,
              ),
            ],
            total: s.investments,
            showTotal: false,
          ),
          const SizedBox(height: 12),
        ],
        _Section(
          title: 'ASSETS',
          icon: Icons.business_outlined,
          color: Colors.purple,
          rows: [
            _Row(
              label: 'Total asset value',
              sublabel: '${s.assetCount} active asset(s)',
              value: s.assetValue,
            ),
            if (s.undatedAssetCount > 0)
              _EmptyRow(
                  label: '${s.undatedAssetCount} sold or disposed asset(s) '
                      'not counted: the date they left is not recorded'),
          ],
          total: s.assetValue,
          showTotal: false,
        ),
        const SizedBox(height: 12),
        _Section(
          title: 'PAYABLES (YOU OWE)',
          icon: Icons.call_made_outlined,
          color: AppTheme.debtColor,
          isNegative: true,
          rows: [
            _Row(
              label: 'Total owed to creditors',
              sublabel: '${s.payableCount} outstanding payable(s)',
              value: s.payables,
              negative: true,
            ),
            if (s.payableCount == 0)
              const _EmptyRow(label: 'No outstanding payables'),
          ],
          total: s.payables,
          showTotal: false,
        ),
        const SizedBox(height: 16),
        _NetPositionCard(
          standing: s,
          change: opening == null ? null : s.net - opening.net,
        ),
        const SizedBox(height: 12),
        if (trend == null)
          const SizedBox(
              height: 200, child: Center(child: CircularProgressIndicator()))
        else
          StandingTrendCard(
            title: _selection.kind == PeriodKind.daily
                ? 'INCREASE AND DECREASE, LAST 7 DAYS'
                : 'INCREASE AND DECREASE',
            steps: _steps,
            values: [...trend, s.net],
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ── Net Position card ────────────────────────────────────────────────────────

class _NetPositionCard extends StatelessWidget {
  final BusinessStanding standing;
  // How much the net position moved over the period; null until known.
  final double? change;

  const _NetPositionCard({required this.standing, this.change});

  @override
  Widget build(BuildContext context) {
    final net = standing.net;

    return Card(
      color: net >= 0
          ? AppTheme.cashColor.withAlpha(25)
          : AppTheme.debtColor.withAlpha(25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: net >= 0 ? AppTheme.cashColor : AppTheme.debtColor,
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  net >= 0 ? Icons.trending_up : Icons.trending_down,
                  color: net >= 0 ? AppTheme.cashColor : AppTheme.debtColor,
                ),
                const SizedBox(width: 8),
                Text(
                  'NET BUSINESS POSITION',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: net >= 0 ? AppTheme.cashColor : AppTheme.debtColor,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _CalcRow(label: 'Liquid cash', value: standing.cash, sign: '+'),
            _CalcRow(
                label: 'Stock value', value: standing.stockValue, sign: '+'),
            _CalcRow(
                label: 'Receivables', value: standing.receivables, sign: '+'),
            if (standing.savingPlaced > 0)
              _CalcRow(
                  label: 'Business saving',
                  value: standing.savingPlaced,
                  sign: '+'),
            if (standing.investments > 0)
              _CalcRow(
                  label: 'Investments', value: standing.investments, sign: '+'),
            _CalcRow(label: 'Assets', value: standing.assetValue, sign: '+'),
            _CalcRow(label: 'Payables', value: standing.payables, sign: '−'),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('TOTAL',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                Text(
                  formatCurrency(net),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: net >= 0 ? AppTheme.cashColor : AppTheme.debtColor,
                  ),
                ),
              ],
            ),
            if (change != null) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                      child: Text('Change over this period',
                          style: TextStyle(fontSize: 13))),
                  Text(
                    '${change! > 0 ? '+' : ''}${formatCurrency(change!)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: change! >= 0
                          ? AppTheme.cashColor
                          : AppTheme.debtColor,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CalcRow extends StatelessWidget {
  final String label;
  final double value;
  final String sign;

  const _CalcRow(
      {required this.label, required this.value, required this.sign});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(sign,
              style: TextStyle(
                  color: sign == '−' ? AppTheme.debtColor : Colors.grey,
                  fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          Text(
            formatCurrency(value),
            style: TextStyle(
              fontSize: 13,
              color: sign == '−' ? AppTheme.debtColor : null,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Section widget ───────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<Widget> rows;
  final double total;
  final bool showTotal;
  final bool isNegative;

  const _Section({
    required this.title,
    required this.icon,
    required this.color,
    required this.rows,
    required this.total,
    required this.showTotal,
    this.isNegative = false,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  isNegative
                      ? '(${formatCurrency(total)})'
                      : formatCurrency(total),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isNegative ? AppTheme.debtColor : color,
                  ),
                ),
              ],
            ),
            if (rows.isNotEmpty) ...[
              const Divider(height: 16),
              ...rows,
              if (showTotal) ...[
                const Divider(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('Total: ${formatCurrency(total)}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String? sublabel;
  final double value;
  final bool negative;

  const _Row({
    required this.label,
    this.sublabel,
    required this.value,
    this.negative = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13)),
                if (sublabel != null)
                  Text(sublabel!,
                      style:
                          TextStyle(fontSize: 11, color: Colors.grey.shade500)),
              ],
            ),
          ),
          Text(
            formatCurrency(value),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: negative ? AppTheme.debtColor : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyRow extends StatelessWidget {
  final String label;
  const _EmptyRow({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(label,
          style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade400,
              fontStyle: FontStyle.italic)),
    );
  }
}
