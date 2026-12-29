import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/debt_limit.dart';
import '../../core/providers/asset_provider.dart';
import '../../core/providers/cash_account_provider.dart';
import '../../core/providers/current_standing.dart';
import '../../core/providers/payable_provider.dart';
import '../../core/providers/product_provider.dart';
import '../../core/providers/receivable_provider.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

Color debtLevelColor(DebtLevel level) => switch (level) {
      DebtLevel.safe => AppTheme.successColor,
      DebtLevel.high => const Color(0xFFFBC02D),
      DebtLevel.over => AppTheme.errorColor,
    };

/// The debts from sales on a gauge of the limit set for them.
/// While none is set, only their total and an offer to set one, if
/// [onSetLimit] is given.
class DebtLimitCard extends StatefulWidget {
  final VoidCallback? onTap;
  final VoidCallback? onSetLimit;

  const DebtLimitCard({super.key, this.onTap, this.onSetLimit});

  @override
  State<DebtLimitCard> createState() => _DebtLimitCardState();
}

class _DebtLimitCardState extends State<DebtLimitCard> {
  // Stays while records load again, as half of them would mislead.
  DebtLimit? _limit;
  bool _loaded = false;

  @override
  Widget build(BuildContext context) {
    final cash = context.watch<CashAccountProvider>();
    final products = context.watch<ProductProvider>();
    final receivables = context.watch<ReceivableProvider>();
    final payables = context.watch<PayableProvider>();
    final assets = context.watch<AssetProvider>();
    if (!(cash.loading ||
        products.loading ||
        receivables.loading ||
        payables.loading ||
        assets.loading)) {
      _loaded = true;
      final percent = receivables.debtLimitPercent;
      final standing = currentStanding(
          cash: cash,
          products: products,
          receivables: receivables,
          payables: payables,
          assets: assets);
      _limit = percent == null
          ? null
          : DebtLimit(
              debts: standing.saleDebts,
              value: standing.net,
              percent: percent);
    }
    final limit = _limit;
    if (limit == null) {
      if (!_loaded || widget.onSetLimit == null) {
        return const SizedBox.shrink();
      }
      return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Debts from sales',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(formatCurrency(receivables.totalDebts),
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('Set a limit to see them on a graph',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                    onPressed: widget.onSetLimit,
                    child: const Text('Set limit')),
              ],
            ),
          ),
        ),
      );
    }

    final level = limit.level;
    final color = debtLevelColor(level);
    final used = limit.used;
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Debt limit',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                        color: color, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      switch (level) {
                        DebtLevel.safe => 'Safe',
                        DebtLevel.high => 'Getting high',
                        DebtLevel.over => 'Over the limit',
                      },
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: level == DebtLevel.high
                              ? Colors.black87
                              : Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                  used == null
                      ? '${formatCurrency(limit.debts)} of debts from sales, with no '
                          'business value to cover it'
                      : '${formatCurrency(limit.debts)} of debts from sales, '
                          '${formatPercent(used)} of the business value',
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 10),
              _Gauge(limit),
              const SizedBox(height: 6),
              Text(
                  limit.left < -0.005
                      ? '${formatCurrency(-limit.left)} over the limit'
                      : '${formatCurrency(limit.left)} left before the limit',
                  style: grey),
            ],
          ),
        ),
      ),
    );
  }
}

/// Green, yellow and red, a third each: up to half of the limit, up to the
/// limit, and half as much again. The marker stops at the end beyond that.
class _Gauge extends StatelessWidget {
  final DebtLimit limit;

  const _Gauge(this.limit);

  @override
  Widget build(BuildContext context) {
    final used = limit.used;
    final at =
        used == null ? 1.0 : (used / (limit.percent * 1.5)).clamp(0.0, 1.0);
    String label(double p) => '${formatAmountInput(p)}%';
    final style = TextStyle(fontSize: 11, color: Colors.grey.shade600);
    return Column(
      children: [
        SizedBox(
          height: 20,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Row(
                  children: [
                    for (final l in DebtLevel.values)
                      Expanded(
                        child: Container(height: 10, color: debtLevelColor(l)),
                      ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment(at * 2 - 1, 0),
                child: Container(
                  width: 6,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        // Each figure ends the third above it.
        Row(
          children: [
            for (final p in [limit.percent / 2, limit.percent])
              Expanded(
                  child:
                      Text(label(p), textAlign: TextAlign.end, style: style)),
            const Expanded(child: SizedBox()),
          ],
        ),
      ],
    );
  }
}
