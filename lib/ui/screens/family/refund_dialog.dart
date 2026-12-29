import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/family/family_models.dart';
import '../../../core/family/family_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import 'family_style.dart';
import '../../widgets/closed_year.dart';

/// Records a refund against [expense]. The amount is capped at what has not
/// been refunded yet. Returns true when a refund was saved.
Future<bool> showAddRefundDialog(
    BuildContext context, FamilyExpense expense) async {
  final provider = context.read<FamilyProvider>();
  final remaining = expense.amount - provider.refundedFor(expense.id);
  if (remaining <= 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('This expense is already fully refunded')),
    );
    return false;
  }

  final accounts = context.read<CashAccountProvider>();
  // Offered first: the account that paid the most.
  int? accountId;
  for (final a in accounts.accounts) {
    if ((expense.payments[a.id] ?? 0) > (expense.payments[accountId] ?? 0)) {
      accountId = a.id;
    }
  }

  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final formKey = GlobalKey<FormState>();
  final today = DateTime.now();
  var date = DateTime(today.year, today.month, today.day);
  final firstDate =
      DateTime(expense.date.year, expense.date.month, expense.date.day);

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Add refund'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Up to ${formatCurrency(remaining)} can be refunded.',
                  style: const TextStyle(fontSize: 12, color: kTextSecondary)),
              const SizedBox(height: 8),
              TextFormField(
                controller: amountCtrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: InputDecoration(
                  labelText: 'Amount (RWF)',
                  suffixIcon: TextButton(
                    onPressed: () =>
                        amountCtrl.text = formatAmountInput(remaining),
                    child: const Text('Full'),
                  ),
                ),
                validator: (v) {
                  final n = parseAmount(v);
                  if (n == null || n <= 0) return 'Enter a valid amount';
                  if (n > remaining + 0.001) {
                    return 'Max ${formatCurrency(remaining)}';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: accountId,
                decoration: const InputDecoration(labelText: 'Returned to'),
                items: [
                  for (final a in accounts.accounts)
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                validator: (v) => v == null ? 'Choose an account' : null,
                onChanged: (v) => accountId = v,
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: firstDate.isAfter(date) ? date : firstDate,
                    lastDate: DateTime(today.year, today.month, today.day),
                  );
                  if (picked != null) setState(() => date = picked);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Date'),
                  child: Text(formatDate(date)),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: noteCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    hintText: 'e.g. Returned item'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Add refund'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  if (!await confirmClosedYear(context, [date])) return false;

  final note = noteCtrl.text.trim();
  final saved = await provider.addRefund(Refund(
    expenseId: expense.id!,
    amount: parseAmount(amountCtrl.text)!,
    date: date,
    note: note.isEmpty ? null : note,
    accountId: accountId,
  ));
  accounts.load();
  if (!saved && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not save the refund'))));
  }
  return saved;
}
