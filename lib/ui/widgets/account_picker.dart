import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import '../../core/models/cash_account.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

/// Which account of [type] receives a payment, shown only when there is more
/// than one to choose from. Otherwise the payment goes to the only account,
/// or to a new one opened for it.
class AccountPicker extends StatelessWidget {
  final String type;
  final List<CashAccount> accounts;
  final int? selectedId;
  final ValueChanged<int> onChanged;

  const AccountPicker({
    super.key,
    required this.type,
    required this.accounts,
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final options = accounts.where((a) => a.type == type).toList();
    if (options.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DropdownButtonFormField<int>(
        initialValue: selectedId ?? options.first.id,
        isDense: true,
        decoration: const InputDecoration(
          labelText: 'Into account',
          isDense: true,
        ),
        items: [
          for (final a in options)
            DropdownMenuItem(value: a.id, child: Text(a.name)),
        ],
        onChanged: (id) {
          if (id != null) onChanged(id);
        },
      ),
    );
  }
}

/// Warns, under an amount to take out of an account of [type], when that
/// account — [selectedId], else the first of its type — holds less than
/// [amount]. Saving is then refused, as no account may go below zero.
class OverdrawHint extends StatelessWidget {
  final String type;
  final List<CashAccount> accounts;
  final int? selectedId;
  final double amount;

  const OverdrawHint({
    super.key,
    required this.type,
    required this.accounts,
    required this.selectedId,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    final options = accounts.where((a) => a.type == type).toList();
    final account = options.firstWhereOrNull((a) => a.id == selectedId) ??
        options.firstOrNull;
    final balance = account?.balance ?? 0;
    if (amount <= balance + 0.005) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        account == null
            ? 'No ${type == 'cash' ? 'cash' : type == 'momo' ? 'MoMo' : 'bank'} '
                'account holds money yet'
            : 'Only ${formatCurrency(balance)} in ${account.name}',
        style: const TextStyle(fontSize: 11, color: AppTheme.debtColor),
      ),
    );
  }
}
