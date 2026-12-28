import 'package:flutter/material.dart';
import '../../core/models/cash_account.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';
import 'account_picker.dart';
import 'amount_field.dart';

/// Whether money moved through the accounts and, when it did, how [total]
/// splits: typed MoMo and bank parts, with cash as the rest. Each part with
/// more than one account of its method gets a picker writing to
/// [accountIds]. Turned off, no account is touched.
class PaymentSplit extends StatelessWidget {
  final String title;
  final double total;
  final bool useAccounts;
  // Null leaves the switch out, when it always goes through the accounts.
  final ValueChanged<bool>? onUseAccountsChanged;
  final TextEditingController momoCtrl;
  final TextEditingController bankCtrl;
  final List<CashAccount> accounts;
  final Map<String, int> accountIds;
  // Called whenever a typed amount or picked account changes.
  final VoidCallback onChanged;
  // Set when the money comes out of the accounts, to warn about any part
  // larger than its account holds.
  final bool withdrawal;
  // Shown under the switch when it is off.
  final String offSubtitle;

  const PaymentSplit({
    super.key,
    this.title = '',
    required this.total,
    this.useAccounts = true,
    this.onUseAccountsChanged,
    required this.momoCtrl,
    required this.bankCtrl,
    required this.accounts,
    required this.accountIds,
    required this.onChanged,
    this.withdrawal = false,
    this.offSubtitle = 'No account',
  });

  static double amount(TextEditingController c) => parseAmount(c.text) ?? 0;

  /// The cash part: whatever of [total] MoMo and bank do not cover. Negative
  /// when they cover more than [total].
  static double cashOf(double total, TextEditingController momo,
          TextEditingController bank) =>
      total - amount(momo) - amount(bank);

  @override
  Widget build(BuildContext context) {
    final cash = cashOf(total, momoCtrl, bankCtrl);
    Widget picker(String type) => Column(
          children: [
            AccountPicker(
              type: type,
              accounts: accounts,
              selectedId: accountIds[type],
              onChanged: (id) {
                accountIds[type] = id;
                onChanged();
              },
            ),
            if (withdrawal)
              Align(
                alignment: Alignment.centerLeft,
                child: OverdrawHint(
                  type: type,
                  accounts: accounts,
                  selectedId: accountIds[type],
                  amount: switch (type) {
                    'momo' => amount(momoCtrl),
                    'bank' => amount(bankCtrl),
                    _ => cash,
                  },
                ),
              ),
          ],
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onUseAccountsChanged != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            subtitle: Text(
              useAccounts ? 'Split across Cash, MoMo and Bank' : offSubtitle,
              style: const TextStyle(fontSize: 12),
            ),
            value: useAccounts,
            onChanged: onUseAccountsChanged,
          ),
        if (useAccounts) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: [
                    AmountField(
                      controller: momoCtrl,
                      label: 'MoMo',
                      onChanged: (_) => onChanged(),
                    ),
                    if (amount(momoCtrl) > 0) picker('momo'),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  children: [
                    AmountField(
                      controller: bankCtrl,
                      label: 'Bank',
                      onChanged: (_) => onChanged(),
                    ),
                    if (amount(bankCtrl) > 0) picker('bank'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.payments_outlined,
                  size: 18,
                  color: cash < 0 ? AppTheme.debtColor : AppTheme.cashColor),
              const SizedBox(width: 8),
              const Expanded(child: Text('Cash (the rest)')),
              Text(
                formatCurrency(cash),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: cash < 0 ? AppTheme.debtColor : AppTheme.cashColor,
                ),
              ),
            ],
          ),
          if (cash < 0)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'MoMo and bank are more than the amount',
                style: TextStyle(fontSize: 12, color: AppTheme.debtColor),
              ),
            ),
          if (cash > 0) picker('cash'),
        ],
      ],
    );
  }
}
