import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/sale_provider.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

/// A gross profit, or a loss in red. Null when the cost is not known.
class ProfitText extends StatelessWidget {
  final double? profit;
  final double fontSize;
  // Says that it is a gross one.
  final bool gross;

  const ProfitText(this.profit,
      {super.key, this.fontSize = 12, this.gross = false});

  @override
  Widget build(BuildContext context) {
    final amount = profit?.round();
    final (text, color) = switch (amount) {
      null => ('${gross ? 'Gross profit' : 'Profit'} unknown', Colors.grey.shade600),
      < 0 => (
          '${gross ? 'Gross loss' : 'Loss'} ${formatCurrency(-profit!)}',
          AppTheme.errorColor
        ),
      _ => (
          '${gross ? 'Gross profit' : 'Profit'} ${formatCurrency(profit!)}',
          AppTheme.successColor
        ),
    };
    return Text(text,
        style: TextStyle(
            fontSize: fontSize, fontWeight: FontWeight.w600, color: color));
  }
}

/// Shows or hides the profits on every sales screen.
class ProfitButton extends StatelessWidget {
  const ProfitButton({super.key});

  @override
  Widget build(BuildContext context) {
    final shown = context.select<SaleProvider, bool>((p) => p.showProfits);
    return OutlinedButton.icon(
      onPressed: context.read<SaleProvider>().toggleProfits,
      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
      icon: Icon(
          shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          size: 18),
      label: Text(shown ? 'Hide profit' : 'Show profit'),
    );
  }
}
