import 'dart:math';

import 'package:flutter/material.dart';
import '../../../core/models/product_profit.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';

/// The gross profit on each product sold, as bars to compare them by. Losses
/// are in red.
class ProductProfitCard extends StatefulWidget {
  // The most profitable first.
  final List<ProductProfit> products;

  const ProductProfitCard(this.products, {super.key});

  @override
  State<ProductProfitCard> createState() => _ProductProfitCardState();
}

class _ProductProfitCardState extends State<ProductProfitCard> {
  static const _few = 8;

  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final products = widget.products;
    final total = products.fold(0.0, (sum, p) => sum + p.profit);
    // The bars are measured against the biggest profit or loss.
    final most = products.fold(0.0, (m, p) => max(m, p.profit.abs()));
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    Color color(double profit) =>
        profit < 0 ? AppTheme.errorColor : AppTheme.successColor;
    Widget line(String label, double profit, {bool bold = false}) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontWeight: bold ? FontWeight.bold : FontWeight.w500)),
            ),
            const SizedBox(width: 8),
            Text(formatCurrency(profit),
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: color(profit))),
          ],
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line('Gross profit', total, bold: true),
            Text('Sales less what the products cost, before expenses',
                style: grey),
            for (final p in _all ? products : products.take(_few)) ...[
              const SizedBox(height: 14),
              line(p.name, p.profit),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: most > 0 ? p.profit.abs() / most : 0,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: Colors.grey.shade200,
                color: color(p.profit),
              ),
              const SizedBox(height: 4),
              Text('${p.quantity} pcs  ·  Sold for ${formatCurrency(p.sold)}',
                  style: grey),
            ],
            if (products.length > _few)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all
                      ? 'Show fewer'
                      : 'Show all ${products.length} products'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
