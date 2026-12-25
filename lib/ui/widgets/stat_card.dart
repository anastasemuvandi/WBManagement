import 'package:flutter/material.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  // Shown in a tooltip on hover/tap when [value] is abbreviated.
  final String? fullValue;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const StatCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    this.fullValue,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.grey.shade500,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (fullValue == null || fullValue == value) return card;
    return Tooltip(
      message: fullValue!,
      triggerMode:
          onTap == null ? TooltipTriggerMode.tap : TooltipTriggerMode.longPress,
      child: card,
    );
  }
}

class MiniStatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const MiniStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color.withValues(alpha: 0.8),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

/// The period's stock losses (stock stolen, damaged or used, less stock
/// found), which count against profit. Shown as a gain when more stock was
/// added by hand than taken out.
class StockLossesCard extends StatelessWidget {
  final double amount;

  const StockLossesCard({super.key, required this.amount});

  @override
  Widget build(BuildContext context) {
    final gain = amount < 0;
    return StatCard(
      title: gain ? 'Stock Gains' : 'Stock Losses',
      value: formatCurrencyCompact(amount.abs()),
      fullValue: formatCurrency(amount.abs()),
      subtitle:
          gain ? 'Stock found, added to profit' : 'Stolen, damaged or used',
      icon: Icons.report_gmailerrorred_outlined,
      color: gain ? AppTheme.successColor : AppTheme.errorColor,
    );
  }
}
