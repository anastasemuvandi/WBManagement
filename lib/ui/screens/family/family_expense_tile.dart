import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/family/family_models.dart';
import '../../../core/family/family_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import 'family_style.dart';
import 'category_badge.dart';

class FamilyExpenseTile extends StatelessWidget {
  final FamilyExpense expense;
  final VoidCallback? onTap;

  const FamilyExpenseTile({super.key, required this.expense, this.onTap});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    final cat = provider.categoryById(expense.categoryId);
    final catName = cat?.name ?? 'Unknown';
    final refunded = provider.refundedFor(expense.id);
    final accountNames = context
        .watch<CashAccountProvider>()
        .accounts
        .where((a) => expense.payments.containsKey(a.id))
        .map((a) => a.name)
        .join(' + ');
    final subtitle = [
      if (accountNames.isNotEmpty) accountNames,
      if (expense.note != null && expense.note!.isNotEmpty) expense.note!,
    ].join(' · ');
    final colorIndex =
        provider.categories.indexWhere((c) => c.id == expense.categoryId);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            CategoryBadge(name: catName, colorIndex: colorIndex),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(catName,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: kTextPrimary)),
                  if (subtitle.isNotEmpty)
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: kTextSecondary)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatCurrency(provider.netAmount(expense)),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: kTextPrimary),
                ),
                if (refunded > 0)
                  Text('${formatCurrency(refunded)} refunded',
                      style: const TextStyle(fontSize: 11, color: kSuccess)),
                Text(formatDateShort(expense.date),
                    style:
                        const TextStyle(fontSize: 11, color: kTextSecondary)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
