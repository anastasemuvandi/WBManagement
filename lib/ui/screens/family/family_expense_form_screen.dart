import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/family/family_models.dart';
import '../../../core/family/family_provider.dart';
import '../../../core/models/cash_account.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/reserve_provider.dart';
import '../../widgets/payment_split.dart';
import 'family_style.dart';
import 'calculator_sheet.dart';
import 'category_badge.dart';
import 'refund_dialog.dart';
import '../../widgets/closed_year.dart';

class FamilyExpenseFormScreen extends StatefulWidget {
  final FamilyExpense? expense;

  const FamilyExpenseFormScreen({super.key, this.expense});

  @override
  State<FamilyExpenseFormScreen> createState() =>
      _FamilyExpenseFormScreenState();
}

class _FamilyExpenseFormScreenState extends State<FamilyExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late DateTime _date;
  int? _categoryId;
  // The parts paid by MoMo and bank; cash pays the rest.
  final _momoCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _accountIds = <String, int>{};
  bool _saving = false;

  bool get _isEdit => widget.expense != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _amountCtrl.text = formatAmountInput(widget.expense!.amount);
      _noteCtrl.text = widget.expense!.note ?? '';
      _date = widget.expense!.date;
      _categoryId = widget.expense!.categoryId;
      for (final a in context.read<CashAccountProvider>().accounts) {
        final paid = widget.expense!.payments[a.id];
        if (paid == null) continue;
        _accountIds[a.type] = a.id!;
        if (a.type == 'momo') _momoCtrl.text = formatAmountInput(paid);
        if (a.type == 'bank') _bankCtrl.text = formatAmountInput(paid);
      }
    } else {
      _date = DateTime.now();
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _momoCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: Theme.of(ctx).colorScheme.copyWith(primary: kPrimary),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_categoryId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a category')),
      );
      return;
    }
    final provider = context.read<FamilyProvider>();
    final accounts = context.read<CashAccountProvider>();
    final amount = parseAmount(_amountCtrl.text) ?? 0;
    final refunded = provider.refundedFor(widget.expense?.id);
    if (amount < refunded) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Amount can\'t be less than the ${formatCurrency(refunded)} already refunded')));
      return;
    }
    final cash = PaymentSplit.cashOf(amount, _momoCtrl, _bankCtrl);
    if (cash < -0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('MoMo and bank are more than the amount')),
      );
      return;
    }
    final payments = <int, double>{};
    for (final (type, label, part) in [
      ('cash', 'cash', cash),
      ('momo', 'MoMo', PaymentSplit.amount(_momoCtrl)),
      ('bank', 'bank', PaymentSplit.amount(_bankCtrl)),
    ]) {
      if (part <= 0.005) continue;
      final ofType = accounts.accounts.where((a) => a.type == type);
      final account =
          ofType.firstWhereOrNull((a) => a.id == _accountIds[type]) ??
              ofType.firstOrNull;
      if (account == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('There is no $label account. '
                'Add one in Finance → Accounts.')));
        return;
      }
      payments[account.id!] = part;
    }
    if (!await confirmClosedYear(
            context, [_date, if (_isEdit) widget.expense!.date]) ||
        !mounted) {
      return;
    }
    setState(() => _saving = true);
    final expense = FamilyExpense(
      id: _isEdit ? widget.expense!.id : null,
      amount: amount,
      date: _date,
      categoryId: _categoryId!,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      payments: payments,
    );
    final ok = await provider.saveExpense(expense);
    accounts.load();
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _saving = false);
      _showFailure(provider, 'Could not save the expense');
    }
  }

  void _showFailure(FamilyProvider provider, String fallback) =>
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failureText(provider.error, fallback))));

  /// The accounts with what they hold for this expense: when editing, what
  /// it already took out of them is added back.
  List<CashAccount> _available(List<CashAccount> accounts) => [
        for (final a in accounts)
          a.copyWith(
              balance: a.balance + (widget.expense?.payments[a.id] ?? 0)),
      ];

  /// Which virtual account the expense comes out of, and whether it covers it.
  Widget _buildFund(List<FamilyCategory> categories) {
    final ledger = context.watch<ReserveProvider>().ledger;
    if (!ledger.hasStarted ||
        _categoryId == null ||
        _date.isBefore(ledger.days.first.date)) {
      return const SizedBox.shrink();
    }
    bool isSchool(int? id) =>
        categories.firstWhereOrNull((c) => c.id == id)?.name == kSchoolCategory;
    final school = isSchool(_categoryId);
    var holds = school ? ledger.school : ledger.reserve;
    // When editing, what it already took out is added back.
    final old = widget.expense;
    if (old != null &&
        isSchool(old.categoryId) == school &&
        !old.date.isBefore(ledger.days.first.date)) {
      holds += old.amount;
    }
    final short = (parseAmount(_amountCtrl.text) ?? 0) > holds;
    final name = school ? 'school fees account' : 'reserve';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        short
            ? 'More than the $name holds (${formatCurrency(holds)}). It would '
                'go below zero.'
            : 'Comes out of the $name, which holds ${formatCurrency(holds)}.',
        style: TextStyle(
            fontSize: 12,
            fontWeight: short ? FontWeight.w600 : FontWeight.normal,
            color: short ? kDanger : kTextSecondary),
      ),
    );
  }

  Widget _buildPayment() {
    final accounts = _available(context.watch<CashAccountProvider>().accounts);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          accounts.isEmpty
              ? 'No accounts yet. Add your MoMo, cash or bank in '
                  'Finance → Accounts.'
              : [
                  for (final a in accounts)
                    '${a.name}: ${formatCurrency(a.balance)}',
                ].join('  ·  '),
          style: const TextStyle(fontSize: 12, color: kTextSecondary),
        ),
        const SizedBox(height: 10),
        PaymentSplit(
          withdrawal: true,
          total: parseAmount(_amountCtrl.text) ?? 0,
          momoCtrl: _momoCtrl,
          bankCtrl: _bankCtrl,
          accounts: accounts,
          accountIds: _accountIds,
          onChanged: () => setState(() {}),
        ),
      ],
    );
  }

  Widget _buildRefunds(FamilyProvider provider) {
    final expense = widget.expense!;
    final refunds = provider.refundsFor(expense.id!);
    final refunded = provider.refundedFor(expense.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('Refunds',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary)),
            if (refunded > 0)
              Text('  ·  net cost ${formatCurrency(expense.amount - refunded)}',
                  style: const TextStyle(fontSize: 12, color: kTextSecondary)),
            const Spacer(),
            TextButton.icon(
              onPressed: refunded >= expense.amount
                  ? null
                  : () => showAddRefundDialog(context, expense),
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Add refund'),
            ),
          ],
        ),
        if (refunds.isEmpty)
          const Text('No refunds on this expense.',
              style: TextStyle(fontSize: 12, color: kTextSecondary))
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final r in refunds)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.undo, color: kSuccess, size: 20),
                    title: Text('+${formatCurrency(r.amount)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, color: kSuccess)),
                    subtitle: Text([
                      formatDate(r.date),
                      ...context
                          .watch<CashAccountProvider>()
                          .accounts
                          .where((a) => a.id == r.accountId)
                          .map((a) => a.name),
                      if (r.note != null) r.note!,
                    ].join(' · ')),
                    trailing: IconButton(
                      icon: const Icon(Icons.close,
                          size: 18, color: kTextSecondary),
                      tooltip: 'Remove refund',
                      onPressed: () async {
                        final accounts = context.read<CashAccountProvider>();
                        if (!await confirmClosedYear(context, [r.date])) return;
                        final ok = await provider.deleteRefund(r);
                        accounts.load();
                        if (!ok && mounted) {
                          _showFailure(provider, 'Could not remove the refund');
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FamilyProvider>();
    final categories = provider.categories;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Expense' : 'Add Expense'),
        actions: [
          if (_isEdit)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete expense?'),
                    content: const Text(
                        'It will be removed and its money put back into the accounts.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Delete',
                              style: TextStyle(color: kDanger))),
                    ],
                  ),
                );
                if (confirm != true || !context.mounted) return;
                if (await confirmClosedYear(context, [widget.expense!.date]) &&
                    context.mounted) {
                  final accounts = context.read<CashAccountProvider>();
                  final ok = await provider.deleteExpense(widget.expense!.id!);
                  accounts.load();
                  if (!context.mounted) return;
                  if (ok) {
                    Navigator.pop(context, true);
                  } else {
                    _showFailure(provider, 'Could not delete the expense');
                  }
                }
              },
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // Amount
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: kPrimaryLight,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Amount',
                      style: TextStyle(
                          fontSize: 12,
                          color: kTextSecondary,
                          fontWeight: FontWeight.w500)),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text('RWF',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: kPrimary)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextFormField(
                          controller: _amountCtrl,
                          style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w700,
                              color: kTextPrimary),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          decoration: const InputDecoration(
                            hintText: '0',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            hintStyle: TextStyle(
                                fontSize: 32,
                                color: Color(0xFFADB5BD),
                                fontWeight: FontWeight.w400),
                          ),
                          autofocus: !_isEdit,
                          // Cash follows as the rest.
                          onChanged: (_) => setState(() {}),
                          validator: (v) {
                            final n = parseAmount(v);
                            if (n == null || n <= 0) {
                              return 'Enter a valid amount';
                            }
                            return null;
                          },
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Calculator',
                        icon: const Icon(Icons.calculate_outlined),
                        onPressed: () async {
                          final v = await showCalculatorSheet(context,
                              initial: parseAmount(_amountCtrl.text));
                          if (v != null && mounted) {
                            setState(
                                () => _amountCtrl.text = formatAmountInput(v));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // FamilyCategory
            const Text('Category',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: categories.asMap().entries.map((e) {
                final cat = e.value;
                final selected = _categoryId == cat.id;
                return GestureDetector(
                  onTap: () => setState(() => _categoryId = cat.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: selected
                          ? categoryColor(e.key).withValues(alpha: 0.15)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? categoryColor(e.key)
                            : const Color(0xFFDEE2E6),
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CategoryBadge(
                            name: cat.name, colorIndex: e.key, size: 24),
                        const SizedBox(width: 6),
                        Text(cat.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w500,
                              color: selected
                                  ? categoryColor(e.key)
                                  : kTextPrimary,
                            )),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            _buildFund(categories),

            const SizedBox(height: 24),

            // Accounts
            const Text('Paid from',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary)),
            const SizedBox(height: 10),
            _buildPayment(),

            const SizedBox(height: 24),

            // Date
            const Text('Date',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary)),
            const SizedBox(height: 8),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFDEE2E6)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined,
                        size: 18, color: kTextSecondary),
                    const SizedBox(width: 10),
                    Text(formatDate(_date),
                        style:
                            const TextStyle(fontSize: 15, color: kTextPrimary)),
                    const Spacer(),
                    const Icon(Icons.chevron_right,
                        color: kTextSecondary, size: 18),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Note
            const Text('Note (optional)',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary)),
            const SizedBox(height: 8),
            TextFormField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'What was this for?',
              ),
              textCapitalization: TextCapitalization.sentences,
            ),

            if (_isEdit) ...[
              const SizedBox(height: 24),
              _buildRefunds(provider),
            ],

            const SizedBox(height: 32),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : Text(_isEdit ? 'Update Expense' : 'Save Expense'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
