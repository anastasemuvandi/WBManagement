import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/constants.dart';
import '../../../core/models/cash_account.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/amount_field.dart';

/// Puts money into [account] ([topUp]) or takes it out, for a reason that is
/// not a debt, and records it in the account's history. Returns whether a
/// transaction was recorded.
Future<bool> showAccountAdjustmentDialog(
  BuildContext context, {
  required CashAccount account,
  required bool topUp,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _AccountAdjustmentDialog(account: account, topUp: topUp),
  );
  if (ok == true && context.mounted) {
    context.read<DashboardProvider>().load();
  }
  return ok == true;
}

// A widget of its own so its controllers outlive the closing animation,
// which still draws the fields after the dialog is popped.
class _AccountAdjustmentDialog extends StatefulWidget {
  final CashAccount account;
  final bool topUp;

  const _AccountAdjustmentDialog({required this.account, required this.topUp});

  @override
  State<_AccountAdjustmentDialog> createState() =>
      _AccountAdjustmentDialogState();
}

class _AccountAdjustmentDialogState extends State<_AccountAdjustmentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amtCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _reason = _reasons.keys.first;
  DateTime _date = DateTime.now();
  bool _saving = false;

  Map<String, String> get _reasons =>
      widget.topUp ? kTopUpReasons : kTopDownReasons;

  @override
  void dispose() {
    _amtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  double get _amount => double.tryParse(_amtCtrl.text) ?? 0;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final note = _noteCtrl.text.trim();
    final provider = context.read<CashAccountProvider>();
    final ok = await provider.recordTransaction(
          accountId: widget.account.id!,
          type: widget.topUp ? 'deposit' : 'withdrawal',
          amount: _amount,
          date: _date,
          reason: _reason,
          note: note.isEmpty ? null : note,
        );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            failureText(provider.error, 'Could not record the transaction')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.topUp ? AppTheme.cashColor : AppTheme.debtColor;
    final after = widget.account.balance + (widget.topUp ? _amount : -_amount);

    return AlertDialog(
      title: Text(
          '${widget.topUp ? 'Top Up' : 'Top Down'} ${widget.account.name}'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Balance: ${formatCurrency(widget.account.balance)}'),
              const SizedBox(height: 12),
              AmountField(
                controller: _amtCtrl,
                label: widget.topUp ? 'Amount to add *' : 'Amount to take out *',
                validator: (v) {
                  final amount = double.tryParse(v ?? '') ?? 0;
                  if (amount <= 0) return 'Enter an amount greater than 0';
                  if (!widget.topUp &&
                      amount > widget.account.balance + 0.005) {
                    return 'Only ${formatCurrency(widget.account.balance)} '
                        'in this account';
                  }
                  return null;
                },
                onChanged: (_) => setState(() {}),
              ),
              if (_amount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Text('Balance after: ',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600)),
                      Text(
                        formatCurrency(after),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: after < 0 ? AppTheme.debtColor : color,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _reason,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Reason *'),
                items: [
                  for (final e in _reasons.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (r) => setState(() => _reason = r!),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _noteCtrl,
                decoration: InputDecoration(
                  labelText:
                      _reason == 'other' ? 'Details *' : 'Details (optional)',
                ),
                // "Other" says nothing by itself, so it needs the details.
                validator: (v) => _reason == 'other' && (v ?? '').trim().isEmpty
                    ? 'Say what the money was for'
                    : null,
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
                borderRadius: BorderRadius.circular(8),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    prefixIcon: Icon(Icons.calendar_today_outlined),
                    isDense: true,
                  ),
                  child: Text(formatDate(_date)),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text(widget.topUp ? 'Top Up' : 'Top Down'),
        ),
      ],
    );
  }
}
