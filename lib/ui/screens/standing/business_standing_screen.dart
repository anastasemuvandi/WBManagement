import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';

class BusinessStandingScreen extends StatelessWidget {
  const BusinessStandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Business Standing'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                formatDate(DateTime.now()),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(context),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ── Liquid Cash ─────────────────────────────────────────────
            Consumer<CashAccountProvider>(
              builder: (_, p, __) => _Section(
                title: 'LIQUID CASH',
                icon: Icons.account_balance_wallet_outlined,
                color: AppTheme.cashColor,
                rows: [
                  ...p.accounts.map((a) => _Row(
                        label: a.name,
                        sublabel: a.typeLabel,
                        value: a.balance,
                      )),
                  if (p.accounts.isEmpty)
                    const _EmptyRow(
                        label: 'No accounts — add in Finance → Accounts'),
                ],
                total: p.totalBalance,
                showTotal: p.accounts.length > 1,
              ),
            ),
            const SizedBox(height: 12),

            // ── Stock / Goods ────────────────────────────────────────────
            Consumer<ProductProvider>(
              builder: (_, p, __) => _Section(
                title: 'STOCK (GOODS)',
                icon: Icons.inventory_2_outlined,
                color: Colors.blue,
                rows: [
                  _Row(
                    label: 'Inventory value',
                    sublabel:
                        '${p.activeProducts.fold(0, (s, a) => s + a.quantityInPieces)} pcs across ${p.activeProducts.length} product(s)',
                    value: p.totalStockValue,
                  ),
                ],
                total: p.totalStockValue,
                showTotal: false,
              ),
            ),
            const SizedBox(height: 12),

            // ── Receivables ──────────────────────────────────────────────
            Consumer<ReceivableProvider>(
              builder: (_, p, __) {
                final salesTotal = p.openDebtReceivables
                    .where((r) => r.category == 'sale')
                    .fold(0.0, (s, r) => s + r.balance);
                final otherTotal = p.openDebtReceivables
                    .where((r) => r.category != 'sale')
                    .fold(0.0, (s, r) => s + r.balance);
                return _Section(
                  title: 'RECEIVABLES (OWED TO YOU)',
                  icon: Icons.call_received_outlined,
                  color: AppTheme.infoColor,
                  rows: [
                    if (salesTotal > 0)
                      _Row(label: 'From debt sales', value: salesTotal),
                    if (otherTotal > 0)
                      _Row(
                          label: 'Advances & loans given',
                          value: otherTotal),
                    if (p.openDebtReceivables.isEmpty)
                      const _EmptyRow(label: 'Nothing outstanding'),
                  ],
                  total: p.totalOutstanding,
                  showTotal: salesTotal > 0 && otherTotal > 0,
                );
              },
            ),
            const SizedBox(height: 12),

            // ── Investments ──────────────────────────────────────────────
            Consumer<ReceivableProvider>(
              builder: (_, p, __) => p.openInvestments.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _Section(
                        title: 'INVESTMENTS',
                        icon: Icons.savings_outlined,
                        color: Colors.teal,
                        rows: [
                          _Row(
                            label: 'Capital invested',
                            sublabel:
                                '${p.openInvestments.length} investment(s)',
                            value: p.totalInvestments,
                          ),
                        ],
                        total: p.totalInvestments,
                        showTotal: false,
                      ),
                    ),
            ),

            // ── Assets ───────────────────────────────────────────────────
            Consumer<AssetProvider>(
              builder: (_, p, __) => _Section(
                title: 'ASSETS',
                icon: Icons.business_outlined,
                color: Colors.purple,
                rows: [
                  _Row(
                    label: 'Total asset value',
                    sublabel:
                        '${p.assets.where((a) => a.status == 'active').length} active asset(s)',
                    value: p.totalCurrentValue,
                  ),
                ],
                total: p.totalCurrentValue,
                showTotal: false,
              ),
            ),
            const SizedBox(height: 12),

            // ── Payables ─────────────────────────────────────────────────
            Consumer<PayableProvider>(
              builder: (_, p, __) => _Section(
                title: 'PAYABLES (YOU OWE)',
                icon: Icons.call_made_outlined,
                color: AppTheme.debtColor,
                isNegative: true,
                rows: [
                  _Row(
                    label: 'Total owed to creditors',
                    sublabel:
                        '${p.openPayables.length} outstanding payable(s)',
                    value: p.totalOutstanding,
                    negative: true,
                  ),
                  if (p.openPayables.isEmpty)
                    const _EmptyRow(label: 'No outstanding payables'),
                ],
                total: p.totalOutstanding,
                showTotal: false,
              ),
            ),
            const SizedBox(height: 16),

            // ── Net Position ─────────────────────────────────────────────
            _NetPositionCard(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<CashAccountProvider>().load(),
      context.read<ProductProvider>().load(),
      context.read<ReceivableProvider>().load(),
      context.read<PayableProvider>().load(),
      context.read<AssetProvider>().load(),
    ]);
  }
}

// ── Net Position card ────────────────────────────────────────────────────────

class _NetPositionCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Consumer5<CashAccountProvider, ProductProvider, ReceivableProvider,
        PayableProvider, AssetProvider>(
      builder: (_, cash, products, receivables, payables, assets, __) {
        final liquid = cash.totalBalance;
        final goods = products.totalStockValue;
        final owed = receivables.totalOutstanding;
        final invested = receivables.totalInvestments;
        final liabilities = payables.totalOutstanding;
        final assetVal = assets.totalCurrentValue;
        final net = liquid + goods + owed + invested + assetVal - liabilities;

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
                      net >= 0
                          ? Icons.trending_up
                          : Icons.trending_down,
                      color: net >= 0
                          ? AppTheme.cashColor
                          : AppTheme.debtColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'NET BUSINESS POSITION',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: net >= 0
                            ? AppTheme.cashColor
                            : AppTheme.debtColor,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _CalcRow(
                    label: 'Liquid cash', value: liquid, sign: '+'),
                _CalcRow(label: 'Stock value', value: goods, sign: '+'),
                _CalcRow(
                    label: 'Receivables', value: owed, sign: '+'),
                if (invested > 0)
                  _CalcRow(
                      label: 'Investments', value: invested, sign: '+'),
                _CalcRow(
                    label: 'Assets', value: assetVal, sign: '+'),
                _CalcRow(
                    label: 'Payables', value: liabilities, sign: '−'),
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
                        color: net >= 0
                            ? AppTheme.cashColor
                            : AppTheme.debtColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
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
          Expanded(
              child:
                  Text(label, style: const TextStyle(fontSize: 13))),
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
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color,
                    letterSpacing: 0.5,
                  ),
                ),
                const Spacer(),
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
                        style: const TextStyle(
                            fontWeight: FontWeight.bold)),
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
                      style: TextStyle(
                          fontSize: 11, color: Colors.grey.shade500)),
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
