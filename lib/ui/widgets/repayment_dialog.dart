import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/providers/cash_account_provider.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';
import 'payment_split.dart';

/// What was entered in [showRepaymentDialog].
typedef Repayment = ({
  double amount,
  bool useAccounts,
  double momoAmount,
  double bankAmount,
  Map<String, int> accountIds,
  DateTime date,
});

/// Asks for a repayment of up to [balance]: its amount, its date and, unless
/// switched off, how it splits across Cash, MoMo and Bank. [accountsTitle]
/// says which way the money moves, e.g. 'Received into an account'. Returns
/// null when cancelled.
Future<Repayment?> showRepaymentDialog(
  BuildContext context, {
  required String balanceLabel,
  required double balance,
  required String accountsTitle,
  bool withdrawal = false,
}) =>
    showDialog<Repayment>(
      context: context,
      builder: (_) => _RepaymentDialog(
        balanceLabel: balanceLabel,
        balance: balance,
        accountsTitle: accountsTitle,
        withdrawal: withdrawal,
      ),
    );

// A widget of its own so its controllers outlive the closing animation,
// which still draws the fields after the dialog is popped.
class _RepaymentDialog extends StatefulWidget {
  final String balanceLabel;
  final double balance;
  final String accountsTitle;
  final bool withdrawal;

  const _RepaymentDialog({
    required this.balanceLabel,
    required this.balance,
    required this.accountsTitle,
    required this.withdrawal,
  });

  @override
  State<_RepaymentDialog> createState() => _RepaymentDialogState();
}

class _RepaymentDialogState extends State<_RepaymentDialog> {
  final _amtCtrl = TextEditingController();
  final _momoCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _accountIds = <String, int>{};
  DateTime _date = DateTime.now();
  bool _useAccounts = true;
  String? _amountError;
  String? _partsError;

  @override
  void dispose() {
    _amtCtrl.dispose();
    _momoCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  double get _amount => PaymentSplit.amount(_amtCtrl);

  void _record() {
    if (_amount <= 0) {
      setState(() => _amountError = 'Enter an amount greater than 0');
      return;
    }
    if (_amount > widget.balance + 0.005) {
      setState(() => _amountError =
          'Cannot exceed the ${widget.balanceLabel.toLowerCase()} '
          '${formatCurrency(widget.balance)}');
      return;
    }
    if (_useAccounts &&
        PaymentSplit.cashOf(_amount, _momoCtrl, _bankCtrl) < -0.005) {
      setState(() => _partsError = 'MoMo and bank are more than the amount');
      return;
    }
    Navigator.pop<Repayment>(context, (
      amount: _amount,
      useAccounts: _useAccounts,
      momoAmount: _useAccounts ? PaymentSplit.amount(_momoCtrl) : 0.0,
      bankAmount: _useAccounts ? PaymentSplit.amount(_bankCtrl) : 0.0,
      accountIds: _accountIds,
      date: _date,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Record Payment'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${widget.balanceLabel}: ${formatCurrency(widget.balance)}'),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amtCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))
              ],
              decoration: InputDecoration(
                labelText: 'Amount Repaid *',
                suffixText: 'RWF',
                errorText: _amountError,
              ),
              autofocus: true,
              onChanged: (_) => setState(() {
                _amountError = null;
                _partsError = null;
              }),
            ),
            const SizedBox(height: 4),
            PaymentSplit(
              title: widget.accountsTitle,
              total: _amount,
              useAccounts: _useAccounts,
              onUseAccountsChanged: (v) => setState(() {
                _useAccounts = v;
                _partsError = null;
              }),
              momoCtrl: _momoCtrl,
              bankCtrl: _bankCtrl,
              accounts: context.watch<CashAccountProvider>().accounts,
              accountIds: _accountIds,
              onChanged: () => setState(() => _partsError = null),
              withdrawal: widget.withdrawal,
            ),
            if (_partsError != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(_partsError!,
                    style: const TextStyle(
                        fontSize: 12, color: AppTheme.debtColor)),
              ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
              },
              borderRadius: BorderRadius.circular(8),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Payment Date',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                  isDense: true,
                ),
                child: Text(formatDate(_date)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(onPressed: _record, child: const Text('Record')),
      ],
    );
  }
}
