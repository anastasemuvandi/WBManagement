import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/cash_account.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/expense_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/closed_year.dart';

/// Moves money between two of the business's accounts, starting with [from]
/// as the sender, and records any fee as an expense. Returns whether a
/// transfer was recorded.
Future<bool> showAccountTransferDialog(BuildContext context,
    {CashAccount? from}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _AccountTransferDialog(fromId: from?.id),
  );
  if (ok == true && context.mounted) {
    context.read<ExpenseProvider>().load();
    context.read<DashboardProvider>().load();
  }
  return ok == true;
}

class _AccountTransferDialog extends StatefulWidget {
  final int? fromId;

  const _AccountTransferDialog({this.fromId});

  @override
  State<_AccountTransferDialog> createState() => _AccountTransferDialogState();
}

class _AccountTransferDialogState extends State<_AccountTransferDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amtCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late final List<CashAccount> _accounts;
  int? _fromId;
  int? _toId;
  DateTime _date = DateTime.now();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _accounts = context.read<CashAccountProvider>().accounts.toList();
    _setFrom(widget.fromId);
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    _feeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _setFrom(int? id) {
    _fromId = id;
    if (_toId == id) _toId = null;
    // With two accounts there is only one it can go to.
    if (id != null && _accounts.length == 2) {
      _toId = _accounts.firstWhere((a) => a.id != id).id;
    }
  }

  CashAccount? _account(int? id) =>
      _accounts.firstWhereOrNull((a) => a.id == id);

  double get _amount => parseAmount(_amtCtrl.text) ?? 0;
  double get _fee => parseAmount(_feeCtrl.text) ?? 0;

  String? _amountError(String? _) {
    if (_amount <= 0) return 'Enter an amount greater than 0';
    final from = _account(_fromId);
    if (from == null || _amount + _fee <= from.balance + 0.005) return null;
    return 'Only ${formatCurrency(from.balance)} in ${from.name}'
        '${_fee > 0 ? ', ${formatCurrency(_amount + _fee)} needed with the fee' : ''}';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    // Only the fee counts in the profit.
    if (_fee > 0 && !await confirmClosedYear(context, [_date])) return;
    if (!mounted) return;
    setState(() => _saving = true);
    final provider = context.read<CashAccountProvider>();
    final ok = await provider.transfer(
      fromId: _fromId!,
      toId: _toId!,
      amount: _amount,
      fee: _fee,
      date: _date,
      note: _noteCtrl.text.trim(),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not record the transfer')),
      ));
    }
  }

  Widget _picker(String label, int? selected, Iterable<CashAccount> options,
          ValueChanged<int?> onChanged) =>
      DropdownButtonFormField<int>(
        // Rebuilt with its options, as the field keeps its own selection.
        key: ValueKey((label, _fromId)),
        initialValue: selected,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final a in options)
            DropdownMenuItem(
              value: a.id,
              child: Text('${a.name} (${formatAmountInput(a.balance)})',
                  style: const TextStyle(fontSize: 14),
                  overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) => setState(() => onChanged(id)),
        validator: (id) => id == null ? 'Choose an account' : null,
      );

  Widget _after(CashAccount account, double balance) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          '${account.name} after: ${formatCurrency(balance)}',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final from = _account(_fromId);
    final to = _account(_toId);
    return AlertDialog(
      title: const Text('Transfer Money'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Room for the first field's label, which the scroll view clips.
              const SizedBox(height: 8),
              _picker('From *', _fromId, _accounts, _setFrom),
              const SizedBox(height: 12),
              _picker('To *', _toId, _accounts.where((a) => a.id != _fromId),
                  (id) => _toId = id),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amtCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Amount to transfer *',
                  suffixText: 'RWF',
                  errorMaxLines: 3,
                ),
                validator: _amountError,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              AmountField(
                controller: _feeCtrl,
                label: 'Transfer fee (if any)',
                onChanged: (_) => setState(() {}),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Paid by the sending account on top of the amount, and '
                  'recorded as an expense.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ),
              if (from != null &&
                  to != null &&
                  _amount > 0 &&
                  _amountError(null) == null) ...[
                const SizedBox(height: 8),
                _after(from, from.balance - _amount - _fee),
                _after(to, to.balance + _amount),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                decoration:
                    const InputDecoration(labelText: 'Details (optional)'),
              ),
              const SizedBox(height: 12),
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
          child: const Text('Transfer'),
        ),
      ],
    );
  }
}
