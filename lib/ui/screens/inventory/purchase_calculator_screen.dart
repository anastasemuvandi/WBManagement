import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/purchase_costing.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../theme/app_theme.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/section_header.dart';

/// Works out what each piece of a purchase really cost, once expenses and
/// the pieces that really arrived are counted. Saves nothing.
class PurchaseCalculatorScreen extends StatefulWidget {
  const PurchaseCalculatorScreen({super.key});

  @override
  State<PurchaseCalculatorScreen> createState() =>
      _PurchaseCalculatorScreenState();
}

/// The fields of one product.
class _ProductInput {
  final name = TextEditingController();
  final nameFocus = FocusNode();
  final paid = TextEditingController();
  final price = TextEditingController();
  final real = TextEditingController();

  bool get isBlank =>
      [name, paid, price, real].every((c) => c.text.trim().isEmpty);

  /// Null until all three numbers are usable.
  PurchaseLine? get line {
    final paidQty = parseAmount(paid.text)?.toInt() ?? 0;
    final unit = parseAmount(price.text) ?? 0;
    final realQty = parseAmount(real.text)?.toInt() ?? 0;
    if (paidQty <= 0 || unit <= 0 || realQty <= 0) return null;
    return PurchaseLine(
        paidQuantity: paidQty, unitPrice: unit, realQuantity: realQty);
  }

  double get total =>
      (parseAmount(paid.text) ?? 0) * (parseAmount(price.text) ?? 0);

  void dispose() {
    for (final c in [name, paid, price, real]) {
      c.dispose();
    }
    nameFocus.dispose();
  }
}

/// The fields of one expense.
class _ExpenseInput {
  final name = TextEditingController();
  final amount = TextEditingController();

  bool get isBlank => name.text.trim().isEmpty && amount.text.trim().isEmpty;

  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class _PurchaseCalculatorScreenState extends State<PurchaseCalculatorScreen> {
  final _products = [_ProductInput()];
  final _expenses = [_ExpenseInput()];

  bool get _isBlank =>
      _products.every((p) => p.isBlank) && _expenses.every((e) => e.isBlank);

  double get _expenseTotal =>
      _expenses.fold(0, (sum, e) => sum + (parseAmount(e.amount.text) ?? 0));

  String _nameOf(_ProductInput p) {
    final name = p.name.text.trim();
    return name.isEmpty ? 'Product ${_products.indexOf(p) + 1}' : name;
  }

  @override
  void dispose() {
    for (final p in _products) {
      p.dispose();
    }
    for (final e in _expenses) {
      e.dispose();
    }
    super.dispose();
  }

  void _changed([String? _]) => setState(() {});

  /// Takes an input off the list, and disposes of it once its fields are
  /// gone from the screen.
  void _remove<T>(List<T> list, T input, VoidCallback dispose) {
    setState(() => list.remove(input));
    WidgetsBinding.instance.addPostFrameCallback((_) => dispose());
  }

  Future<bool> _confirmDiscard() => showConfirmationDialog(
        context,
        title: 'Clear this calculation?',
        message: 'The calculator does not save what you typed.',
        confirmLabel: 'Clear',
        isDestructive: true,
      );

  Future<void> _startOver() async {
    if (!await _confirmDiscard() || !mounted) return;
    final products = [..._products], expenses = [..._expenses];
    setState(() {
      _products
        ..clear()
        ..add(_ProductInput());
      _expenses
        ..clear()
        ..add(_ExpenseInput());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final p in products) {
        p.dispose();
      }
      for (final e in expenses) {
        e.dispose();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _isBlank,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard()) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Purchase Unit Price'),
          actions: [
            if (!_isBlank)
              IconButton(
                icon: const Icon(Icons.restart_alt),
                tooltip: 'Start over',
                onPressed: _startOver,
              ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(title: '1. PRODUCTS'),
              for (final p in _products) _productCard(p),
              OutlinedButton.icon(
                onPressed: () => setState(() => _products.add(_ProductInput())),
                icon: const Icon(Icons.add),
                label: const Text('Add product'),
              ),
              const SizedBox(height: 8),
              _AmountRow(
                  'Total paid for all products',
                  formatCurrency(
                      _products.fold(0.0, (sum, p) => sum + p.total)),
                  bold: true),
              const SizedBox(height: 16),
              const SectionHeader(title: '2. EXPENSES'),
              for (final e in _expenses) _expenseRow(e),
              OutlinedButton.icon(
                onPressed: () => setState(() => _expenses.add(_ExpenseInput())),
                icon: const Icon(Icons.add),
                label: const Text('Add expense'),
              ),
              const SizedBox(height: 8),
              _AmountRow('Total expenses', formatCurrency(_expenseTotal),
                  bold: true),
              const SizedBox(height: 16),
              const SectionHeader(title: '3. REAL UNIT PRICES'),
              const _Formula(),
              const SizedBox(height: 12),
              ..._results(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _productCard(_ProductInput p) {
    return Card(
      key: ObjectKey(p),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _nameField(p)),
                if (_products.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove product',
                    onPressed: () => _remove(_products, p, p.dispose),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _quantityField(p.paid, 'Items paid for')),
                const SizedBox(width: 12),
                Expanded(
                  child: AmountField(
                    controller: p.price,
                    label: 'Unit price',
                    onChanged: _changed,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _quantityField(p.real, 'Real items to add in stock'),
            const SizedBox(height: 8),
            _AmountRow('Total paid', formatCurrency(p.total), bold: true),
          ],
        ),
      ),
    );
  }

  /// A name typed in, or picked from the products already in the app.
  Widget _nameField(_ProductInput p) {
    return Autocomplete<String>(
      textEditingController: p.name,
      focusNode: p.nameFocus,
      optionsBuilder: (value) {
        final q = value.text.trim().toLowerCase();
        return context
            .read<ProductProvider>()
            .activeProducts
            .map((product) => product.name)
            .where((name) => name.toLowerCase().contains(q));
      },
      onSelected: _changed,
      fieldViewBuilder: (_, controller, focus, __) => TextField(
        controller: controller,
        focusNode: focus,
        decoration: InputDecoration(
            labelText: 'Product ${_products.indexOf(p) + 1} name'),
        textCapitalization: TextCapitalization.characters,
        inputFormatters: [UpperCaseTextFormatter()],
        onChanged: _changed,
      ),
    );
  }

  Widget _quantityField(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [ThousandsSeparatorInputFormatter(decimals: 0)],
        decoration: InputDecoration(labelText: label, suffixText: 'pcs'),
        onChanged: _changed,
      );

  Widget _expenseRow(_ExpenseInput e) {
    return Padding(
      key: ObjectKey(e),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: e.name,
              decoration: InputDecoration(
                  labelText: 'Expense ${_expenses.indexOf(e) + 1}'),
              textCapitalization: TextCapitalization.sentences,
              onChanged: _changed,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AmountField(
              controller: e.amount,
              label: 'Amount',
              onChanged: _changed,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Remove expense',
            onPressed: () => _remove(_expenses, e, e.dispose),
          ),
        ],
      ),
    );
  }

  List<Widget> _results() {
    final filled = _products.where((p) => !p.isBlank).toList();
    // One unfinished product would throw off the shares of all the others.
    final unfinished = filled.where((p) => p.line == null).toList();
    if (filled.isEmpty || unfinished.isNotEmpty) {
      return [
        Text(
          filled.isEmpty
              ? 'Fill in the products above to see what each piece really '
                  'cost.'
              : 'Still to complete: ${unfinished.map(_nameOf).join(', ')}. '
                  'Each product needs the items paid for, the unit price and '
                  'the real items.',
          style: TextStyle(color: Colors.grey.shade700),
        ),
      ];
    }
    final costing = PurchaseCosting(
      lines: [for (final p in filled) p.line!],
      expenses: _expenseTotal,
    );
    final costed = costing.costed;
    return [
      for (var i = 0; i < filled.length; i++)
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_nameOf(filled[i]),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                _AmountRow(
                    'Total paid', formatCurrency(costed[i].line.total)),
                _AmountRow('Share of expenses',
                    formatCurrency(costed[i].expenseShare)),
                // Every product divides by the same total of all products.
                Text(
                  '= ${formatAmountInput(costing.expenses)} × '
                  '${formatAmountInput(costed[i].line.total)} ÷ '
                  '${formatAmountInput(costing.goodsTotal)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
                _AmountRow('New total', formatCurrency(costed[i].newTotal)),
                _AmountRow('Real items',
                    '${formatAmountInput(costed[i].line.realQuantity.toDouble())} pcs'),
                const Divider(),
                _AmountRow(
                  'Real unit price',
                  formatCurrency(costed[i].realUnitPrice.toDouble()),
                  bold: true,
                  color: AppTheme.primaryColor,
                ),
                Text(
                  '= ${formatAmountInput(costed[i].newTotal)} ÷ '
                  '${formatAmountInput(costed[i].line.realQuantity.toDouble())}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
                _AmountRow('Total at this price',
                    formatCurrency(costed[i].roundedTotal.toDouble())),
                _DifferenceRow(costed[i].roundingDifference),
              ],
            ),
          ),
        ),
      _AmountRow('Total paid for all products',
          formatCurrency(costing.goodsTotal)),
      _AmountRow('All expenses', formatCurrency(costing.expenses)),
      _AmountRow('Whole purchase', formatCurrency(costing.grandTotal),
          bold: true),
      _AmountRow(
          'Total at rounded prices',
          formatCurrency(
              costed.fold(0.0, (sum, c) => sum + c.roundedTotal))),
      _DifferenceRow(
          costed.fold(0.0, (sum, c) => sum + c.roundingDifference)),
      const SizedBox(height: 8),
      Text(
        'Prices are rounded to whole francs. + means the rounded total is '
        'less than the real total, − means it is more.',
        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
      ),
    ];
  }
}

/// The steps from what was paid to the real unit price.
class _Formula extends StatelessWidget {
  const _Formula();

  static const _steps = [
    ('Total paid', 'Items paid for × Unit price'),
    (
      'Share of expenses',
      'Total expenses × Total paid ÷ Total paid for all products'
    ),
    ('New total', 'Total paid + Share of expenses'),
    ('Real unit price', 'New total ÷ Real items to add in stock'),
  ];

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.infoColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Formula for each product',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: AppTheme.infoColor)),
            for (final (i, (name, formula)) in _steps.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: '${i + 1}. $name',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    TextSpan(text: ' = $formula'),
                  ]),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
          ],
        ),
      );
}

/// What rounding the unit price left out, highlighted by its sign.
class _DifferenceRow extends StatelessWidget {
  final double difference;

  const _DifferenceRow(this.difference);

  @override
  Widget build(BuildContext context) {
    final whole = difference.round();
    final color = whole == 0
        ? Colors.grey.shade700
        : whole > 0
            ? AppTheme.successColor
            : AppTheme.errorColor;
    final sign = whole == 0
        ? ''
        : whole > 0
            ? '+'
            : '−';
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: _AmountRow(
          'Difference', '$sign${formatCurrency(whole.abs().toDouble())}',
          bold: true, color: color),
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  const _AmountRow(this.label, this.value, {this.bold = false, this.color});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontWeight: bold ? FontWeight.bold : null,
        fontSize: color == null ? null : 16,
        color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Expanded(
              child: Text(value, style: style, textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}
