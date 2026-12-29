import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/expense.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/expense_provider.dart';
import '../../../core/constants.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/payment_split.dart';
import '../../widgets/closed_year.dart';

class ExpenseFormScreen extends StatefulWidget {
  final Expense? expense;

  const ExpenseFormScreen({super.key, this.expense});

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _category;
  late String _type;
  late DateTime _date;
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _momoCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _accountIds = <String, int>{};
  // Off when the expense was paid outside the accounts.
  bool _fromAccounts = true;
  bool _saving = false;

  bool get _isEdit => widget.expense != null;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    _category = e?.category ?? kExpenseCategories.first;
    _type = e?.type ?? 'operating';
    _date = e?.date ?? DateTime.now();
    _amountCtrl.text =
        e != null ? formatAmountInput(e.amount) : '';
    _noteCtrl.text = e?.note ?? '';
    if (e != null) {
      _fromAccounts = e.paidFromAccounts;
      if (e.momoAmount > 0) _momoCtrl.text = formatAmountInput(e.momoAmount);
      if (e.bankAmount > 0) _bankCtrl.text = formatAmountInput(e.bankAmount);
    }
  }

  double get _amount => parseAmount(_amountCtrl.text) ?? 0;
  double get _cash =>
      _fromAccounts ? PaymentSplit.cashOf(_amount, _momoCtrl, _bankCtrl) : 0;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _momoCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_cash < -0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('MoMo and bank are more than the amount')),
      );
      return;
    }
    if (!await confirmClosedYear(
            context, [_date, if (_isEdit) widget.expense!.date]) ||
        !mounted) {
      return;
    }
    setState(() => _saving = true);

    final expense = Expense(
      id: widget.expense?.id,
      date: _date,
      category: _category,
      type: _type,
      amount: parseAmount(_amountCtrl.text)!,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      cashAmount: _cash,
      momoAmount: _fromAccounts ? PaymentSplit.amount(_momoCtrl) : 0,
      bankAmount: _fromAccounts ? PaymentSplit.amount(_bankCtrl) : 0,
    );

    final provider = context.read<ExpenseProvider>();
    final ok = _isEdit
        ? await provider.updateExpense(expense, accountIds: _accountIds)
        : await provider.addExpense(expense, accountIds: _accountIds);

    setState(() => _saving = false);
    if (ok && mounted) {
      // Refreshed here, whichever screen opened the form.
      context.read<CashAccountProvider>().load();
      context.read<DashboardProvider>().load();
      Navigator.pop(context);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(provider.error, 'Could not save the expense')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Expense' : 'Add Expense'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Date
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
                  labelText: 'Date',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(formatDate(_date)),
              ),
            ),
            const SizedBox(height: 12),

            // Category
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Category *',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: kExpenseCategories
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _category = v!),
            ),
            const SizedBox(height: 12),

            // Type
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Type *',
                prefixIcon: Icon(Icons.label_outline),
              ),
              items: const [
                DropdownMenuItem(
                    value: 'operating', child: Text('Operating')),
                DropdownMenuItem(
                    value: 'capital',
                    child: Text('Capital (one-off)')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 12),

            // Amount
            TextFormField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                ThousandsSeparatorInputFormatter()
              ],
              decoration: const InputDecoration(
                labelText: 'Amount *',
                suffixText: 'RWF',
                prefixIcon: Icon(Icons.payments_outlined),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return 'Required';
                if ((parseAmount(v) ?? 0) <= 0) {
                  return 'Must be greater than 0';
                }
                return null;
              },
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 4),
            PaymentSplit(
              title: 'Paid from an account',
              withdrawal: true,
              total: _amount,
              useAccounts: _fromAccounts,
              onUseAccountsChanged: (v) => setState(() => _fromAccounts = v),
              momoCtrl: _momoCtrl,
              bankCtrl: _bankCtrl,
              accounts: context.watch<CashAccountProvider>().accounts,
              accountIds: _accountIds,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 12),

            // Note
            TextFormField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                prefixIcon: Icon(Icons.note_outlined),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 32),

            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text(_isEdit ? 'Update Expense' : 'Add Expense'),
            ),
          ],
        ),
      ),
    );
  }
}
