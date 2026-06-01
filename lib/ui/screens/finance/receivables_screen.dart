import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/receivable.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
import 'receivable_detail_screen.dart';

class ReceivablesScreen extends StatelessWidget {
  const ReceivablesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ReceivableProvider>(
      builder: (context, provider, _) {
        if (provider.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        final receivables = provider.receivables;

        return Scaffold(
          body: Column(
            children: [
              // Summary bar
              if (provider.openReceivables.isNotEmpty)
                Container(
                  color: AppTheme.infoColor.withOpacity(0.08),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline,
                          size: 16, color: AppTheme.infoColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Outstanding: ${formatCurrency(provider.totalOutstanding)} from ${provider.openReceivables.length} debtor(s)',
                          style: const TextStyle(
                              color: AppTheme.infoColor,
                              fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),

              Expanded(
                child: receivables.isEmpty
                    ? const EmptyState(
                        icon: Icons.call_received_outlined,
                        title: 'No receivables',
                        subtitle:
                            'Debt sales will appear here automatically',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: receivables.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 4),
                        itemBuilder: (ctx, i) => _ReceivableTile(
                          receivable: receivables[i],
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ReceivableDetailScreen(
                                receivableId: receivables[i].id!,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ReceivableTile extends StatelessWidget {
  final Receivable receivable;
  final VoidCallback onTap;

  const _ReceivableTile({required this.receivable, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = receivable;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppTheme.infoColor.withOpacity(0.1),
                child: Text(
                  r.debtorName.isNotEmpty
                      ? r.debtorName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: AppTheme.infoColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            r.debtorName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        StatusChip(status: r.status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatDate(r.date),
                      style: TextStyle(
                          fontSize: 11, color: Colors.grey.shade500),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            value: r.originalAmount > 0
                                ? r.amountPaid / r.originalAmount
                                : 0,
                            backgroundColor:
                                Colors.grey.shade200,
                            valueColor:
                                const AlwaysStoppedAnimation<Color>(
                                    AppTheme.cashColor),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${r.paymentPercentage.toStringAsFixed(0)}%',
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCurrency(r.balance),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: r.isPaid
                          ? AppTheme.cashColor
                          : AppTheme.debtColor,
                    ),
                  ),
                  Text(
                    'of ${formatCurrency(r.originalAmount)}',
                    style: TextStyle(
                        fontSize: 10, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
