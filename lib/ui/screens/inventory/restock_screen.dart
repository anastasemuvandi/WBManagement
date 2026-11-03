import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/cash_account.dart';
import '../../../core/models/product.dart';
import '../../../core/models/receivable.dart';
import '../../../core/models/stock_batch.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/account_picker.dart';
import '../../widgets/amount_field.dart';

class RestockScreen extends StatefulWidget {
  final Product? preselectedProduct;

  const RestockScreen({super.key, this.preselectedProduct});

  @override
  State<RestockScreen> createState() => _RestockScreenState();
}

class _RestockScreenState extends State<RestockScreen> {
  final _formKey = GlobalKey<FormState>();
  Product? _selectedProduct;
  final _qtyCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _sellPriceCtrl = TextEditingController();
  // Once the user types a selling price, a matching batch stops overwriting it.
  bool _sellPriceEdited = false;
  final _momoCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  // The supplier advance paying for this stock first, if any.
  int? _advanceId;
  // Account chosen per method, for methods with more than one account.
  final Map<String, int> _accountIds = {};
  DateTime _restockDate = DateTime.now();
  bool _saving = false;

  double get _total {
    final qty = int.tryParse(_qtyCtrl.text) ?? 0;
    final price = double.tryParse(_priceCtrl.text) ?? 0;
    return qty * price;
  }

  /// The selected product's batch with the typed purchase price, which this
  /// restock will add to instead of opening a new batch.
  StockBatch? _matchingBatch(List<StockBatch> batches) {
    final price = double.tryParse(_priceCtrl.text);
    if (price == null) return null;
    return batches
        .firstWhereOrNull((b) => (b.purchasePrice - price).abs() < 0.005);
  }

  void _selectProduct(Product? p) {
    _selectedProduct = p;
    _sellPriceEdited = false;
    if (p != null) {
      _priceCtrl.text = p.defaultPurchasePrice.toStringAsFixed(0);
      _sellPriceCtrl.text = p.defaultSellingPrice.toStringAsFixed(0);
    }
  }

  void _onPurchasePriceChanged() {
    final p = _selectedProduct;
    if (p != null && !_sellPriceEdited) {
      final match =
          _matchingBatch(context.read<ProductProvider>().batchesFor(p.id!));
      _sellPriceCtrl.text =
          (match?.sellingPrice ?? p.defaultSellingPrice).toStringAsFixed(0);
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _selectProduct(widget.preselectedProduct);
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _sellPriceCtrl.dispose();
    _momoCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  static double _amount(TextEditingController c) =>
      double.tryParse(c.text) ?? 0;

  /// What the advance covers: all of the cost, or what is left of it.
  double _fromAdvance(Receivable? advance) => advance == null
      ? 0
      : advance.balance < _total
          ? advance.balance
          : _total;

  // Whatever the advance, MoMo and bank do not cover is paid in cash.
  double _cash(Receivable? advance) =>
      _total - _fromAdvance(advance) - _amount(_momoCtrl) - _amount(_bankCtrl);

  Receivable? _advance(List<Receivable> advances) =>
      advances.firstWhereOrNull((r) => r.id == _advanceId);

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a product first')),
      );
      return;
    }
    final advance =
        _advance(context.read<ReceivableProvider>().openSupplierAdvances);
    if (_cash(advance) < -0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('MoMo and bank are more than is left to pay')),
      );
      return;
    }
    setState(() => _saving = true);

    final ok = await context.read<ProductProvider>().restock(
          productId: _selectedProduct!.id!,
          quantity: int.parse(_qtyCtrl.text),
          purchasePrice: double.parse(_priceCtrl.text),
          sellingPrice: double.parse(_sellPriceCtrl.text),
          advanceReceivableId: advance?.id,
          momoAmount: _amount(_momoCtrl),
          bankAmount: _amount(_bankCtrl),
          accountIds: _accountIds,
          date: _restockDate,
        );

    setState(() => _saving = false);

    if (ok && mounted) {
      context.read<DashboardProvider>().load();
      context.read<ReceivableProvider>().load();
      context.read<CashAccountProvider>().load();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Restocked ${_qtyCtrl.text} pcs of ${_selectedProduct!.name}'),
        ),
      );
      Navigator.pop(context);
    }
  }

  /// An optional supplier advance first, then what is left by MoMo and bank,
  /// with cash as the rest.
  Widget _buildPayment(List<Receivable> advances, List<CashAccount> accounts) {
    final advance = _advance(advances);
    final fromAdvance = _fromAdvance(advance);
    final toPay = _total - fromAdvance;
    final cash = _cash(advance);
    final momo = _amount(_momoCtrl);
    final bank = _amount(_bankCtrl);
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);

    /// Warns when a part is more than its account holds; it is still allowed,
    /// since not every movement of money may have been recorded.
    Widget balanceHint(String type, double part) {
      final options = accounts.where((a) => a.type == type).toList();
      final account = options.firstWhereOrNull(
              (a) => a.id == _accountIds[type]) ??
          options.firstOrNull;
      final balance = account?.balance ?? 0;
      if (part <= balance + 0.005) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          account == null
              ? 'No ${type == 'cash' ? 'cash' : type == 'momo' ? 'MoMo' : 'bank'} account yet'
              : 'More than ${account.name} holds (${formatCurrency(balance)})',
          style: const TextStyle(fontSize: 11, color: AppTheme.debtColor),
        ),
      );
    }

    Widget picker(String type) => AccountPicker(
          type: type,
          accounts: accounts,
          selectedId: _accountIds[type],
          onChanged: (id) => setState(() => _accountIds[type] = id),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PAYMENT',
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
              letterSpacing: 0.5),
        ),
        const SizedBox(height: 8),
        if (advances.isNotEmpty) ...[
          DropdownButtonFormField<int?>(
            initialValue: _advanceId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Paid from supplier advance',
              prefixIcon: Icon(Icons.handshake_outlined),
            ),
            items: [
              const DropdownMenuItem(
                  value: null, child: Text('No, not from an advance')),
              for (final a in advances)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(
                    '${a.debtorName}  ·  ${formatCurrency(a.balance)} available',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _advanceId = id),
          ),
          if (advance != null)
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 6),
              child: Text(
                toPay <= 0.005
                    ? 'The advance covers all of it, leaving '
                        '${formatCurrency(advance.balance - fromAdvance)} of it.'
                    : 'The advance covers ${formatCurrency(fromAdvance)}. '
                        '${formatCurrency(toPay)} is left to pay.',
                style: grey,
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (toPay > 0.005) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AmountField(
                      controller: _momoCtrl,
                      label: 'MoMo',
                      onChanged: (_) => setState(() {}),
                    ),
                    if (momo > 0) ...[
                      picker('momo'),
                      balanceHint('momo', momo),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AmountField(
                      controller: _bankCtrl,
                      label: 'Bank',
                      onChanged: (_) => setState(() {}),
                    ),
                    if (bank > 0) ...[
                      picker('bank'),
                      balanceHint('bank', bank),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            color: (cash < 0 ? AppTheme.debtColor : AppTheme.cashColor)
                .withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.payments_outlined,
                          size: 18,
                          color: cash < 0
                              ? AppTheme.debtColor
                              : AppTheme.cashColor),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Cash (the rest)',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Text(
                        formatCurrency(cash),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: cash < 0
                              ? AppTheme.debtColor
                              : AppTheme.cashColor,
                        ),
                      ),
                    ],
                  ),
                  if (cash < -0.005)
                    const Text(
                      'MoMo and bank are more than is left to pay',
                      style:
                          TextStyle(fontSize: 11, color: AppTheme.debtColor),
                    ),
                  if (cash > 0.005) ...[
                    picker('cash'),
                    balanceHint('cash', cash),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProductProvider>();
    final products = provider.activeProducts;
    final batches = _selectedProduct == null
        ? const <StockBatch>[]
        : provider.batchesFor(_selectedProduct!.id!);
    final match = _matchingBatch(batches);

    return Scaffold(
      appBar: AppBar(title: const Text('Restock Product')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Product picker
            DropdownButtonFormField<Product>(
              initialValue: _selectedProduct,
              decoration: const InputDecoration(
                labelText: 'Select Product *',
                prefixIcon: Icon(Icons.carpenter_outlined),
              ),
              items: products
                  .map((p) => DropdownMenuItem(
                        value: p,
                        child: Text(
                          p.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (p) => setState(() => _selectProduct(p)),
              validator: (v) => v == null ? 'Select a product' : null,
            ),

            if (_selectedProduct != null) ...[
              const SizedBox(height: 8),
              Card(
                color: Colors.grey.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.inventory_outlined,
                              size: 16, color: Colors.grey),
                          const SizedBox(width: 8),
                          Text(
                            'Current stock: ${_selectedProduct!.quantityInPieces} pcs',
                            style: const TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                      if (batches.length > 1)
                        ...batches.map((b) => Padding(
                              padding: const EdgeInsets.only(left: 24, top: 2),
                              child: Text(
                                '${b.quantity} pcs bought at ${formatCurrency(b.purchasePrice)}'
                                '  ·  sells at ${formatCurrency(b.sellingPrice)}',
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.grey),
                              ),
                            )),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _restockDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _restockDate = picked);
              },
              borderRadius: BorderRadius.circular(8),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Restock Date',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(formatDate(_restockDate)),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Quantity (pcs) *',
                prefixIcon: Icon(Icons.add_box_outlined),
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                if (v == null || v.isEmpty) return 'Required';
                if ((int.tryParse(v) ?? 0) <= 0) {
                  return 'Must be > 0';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Purchase Price *',
                      suffixText: 'RWF',
                    ),
                    onChanged: (_) => _onPurchasePriceChanged(),
                    validator: (v) =>
                        v == null || v.isEmpty ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sellPriceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Selling Price *',
                      suffixText: 'RWF',
                    ),
                    onChanged: (_) => _sellPriceEdited = true,
                    validator: (v) =>
                        v == null || v.isEmpty ? 'Required' : null,
                  ),
                ),
              ],
            ),

            if (_selectedProduct != null &&
                double.tryParse(_priceCtrl.text) != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    match != null ? Icons.merge_type : Icons.call_split,
                    size: 16,
                    color: Colors.grey.shade600,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      match != null
                          ? 'Adds to the ${match.quantity} pcs already bought at '
                              '${formatCurrency(match.purchasePrice)}. They will all '
                              'sell at the selling price above.'
                          : batches.isEmpty
                              ? 'Starts this product\'s stock at this purchase price.'
                              : 'New purchase price: this stock is kept separate '
                                  'from the existing stock, with its own selling price.',
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ),
                ],
              ),
            ],

            if (_total > 0) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.blue.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Cost:',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        formatCurrency(_total),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.blue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _buildPayment(
                context.watch<ReceivableProvider>().openSupplierAdvances,
                context.watch<CashAccountProvider>().accounts,
              ),
            ],

            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.add_box_outlined),
              label: const Text('Record Restock'),
            ),
          ],
        ),
      ),
    );
  }
}
