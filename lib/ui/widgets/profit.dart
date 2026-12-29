import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/sale_provider.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

/// A gross profit, or a loss in red. Null when the cost is not known.
class ProfitText extends StatelessWidget {
  final double? profit;
  final double fontSize;

  const ProfitText(this.profit, {super.key, this.fontSize = 12});

  @override
  Widget build(BuildContext context) {
    final amount = profit?.round();
    final (text, color) = switch (amount) {
      null => ('Profit unknown', Colors.grey.shade600),
      < 0 => ('Loss ${formatCurrency(-profit!)}', AppTheme.errorColor),
      _ => ('Profit ${formatCurrency(profit!)}', AppTheme.successColor),
    };
    return Text(text,
        style: TextStyle(
            fontSize: fontSize, fontWeight: FontWeight.w600, color: color));
  }
}

/// Shows or hides the profits on every sales screen, for an app bar.
class ProfitToggle extends StatelessWidget {
  const ProfitToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final shown = context.select<SaleProvider, bool>((p) => p.showProfits);
    return IconButton(
      icon: Icon(
          shown ? Icons.visibility_outlined : Icons.visibility_off_outlined),
      tooltip: shown ? 'Hide gross profit' : 'Show gross profit',
      onPressed: context.read<SaleProvider>().toggleProfits,
    );
  }
}
