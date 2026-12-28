import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/product.dart';
import '../../../core/models/stock_batch.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/stock_payment_section.dart';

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
  // Name of the product created when the purchase price differs from the
  // selected one's.
  final _newNameCtrl = TextEditingController();
  // Once the user edits that name, purchase price changes stop rewriting it.
  bool _newNameEdited = false;
  final _payment = StockPayment();
  DateTime _restockDate = DateTime.now();
  bool _saving = false;

  double get _total {
    final qty = int.tryParse(_qtyCtrl.text) ?? 0;
    final price = parseAmount(_priceCtrl.text) ?? 0;
    return qty * price;
  }

  double? get _buy => parseAmount(_priceCtrl.text);
  double? get _sell => parseAmount(_sellPriceCtrl.text);

  /// Where the stock goes: the selected product, a variant of it bought at
  /// this purchase price, or, when null, a new product. Also null until a
  /// product and both prices are entered.
  Product? _target(ProductProvider provider) {
    final p = _selectedProduct;
    if (p == null || _buy == null || _sell == null) return null;
    return provider.productForPrice(p, _buy!);
  }

  bool _sameSelling(Product p) =>
      (p.defaultSellingPrice - _sell!).abs() < 0.005;

  bool get _pricesEntered =>
      _selectedProduct != null && _buy != null && _sell != null;

  void _selectProduct(Product? p) {
    _selectedProduct = p;
    _newNameEdited = false;
    if (p != null) {
      _priceCtrl.text = formatAmountInput(p.defaultPurchasePrice);
      _sellPriceCtrl.text = formatAmountInput(p.defaultSellingPrice);
    }
  }

  void _onPriceChanged() {
    final p = _selectedProduct;
    if (p != null && _buy != null && !_newNameEdited) {
      _newNameCtrl.text = context.read<ProductProvider>().variantName(p, _buy!);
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
    _newNameCtrl.dispose();
    _payment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    // The form skips fields scrolled out of view, so check again here.
    if (sellingPriceError(_sellPriceCtrl.text, _priceCtrl.text) != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'The selling price cannot be less than the purchase price')),
      );
      return;
    }
    if (_selectedProduct == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a product first')),
      );
      return;
    }
    final advance = _payment
        .advanceIn(context.read<ReceivableProvider>().openSupplierAdvances);
    if (_payment.cash(advance, _total) < -0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('MoMo and bank are more than is left to pay')),
      );
      return;
    }
    final provider = context.read<ProductProvider>();
    final target = _target(provider);
    final name = target?.name ?? _newNameCtrl.text.trim();
    setState(() => _saving = true);

    final ok = await provider.restock(
      productId: _selectedProduct!.id!,
      quantity: int.parse(_qtyCtrl.text),
      purchasePrice: parseAmount(_priceCtrl.text)!,
      sellingPrice: parseAmount(_sellPriceCtrl.text)!,
      advanceReceivableId: advance?.id,
      advanceAmount: _payment.typedAdvance,
      momoAmount: _payment.momo,
      bankAmount: _payment.bank,
      accountIds: _payment.accountIds,
      newProductName: target == null ? name : null,
      date: _restockDate,
    );

    setState(() => _saving = false);

    if (ok && mounted) {
      context.read<DashboardProvider>().load();
      context.read<ReceivableProvider>().load();
      context.read<CashAccountProvider>().load();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(target == null
              ? 'Created $name with ${_qtyCtrl.text} pcs'
              : 'Restocked ${_qtyCtrl.text} pcs of $name'),
        ),
      );
      Navigator.pop(context);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(failureText(provider.error, 'Could not record the restock')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProductProvider>();
    final products = provider.activeProducts;
    final batches = _selectedProduct == null
        ? const <StockBatch>[]
        : provider.batchesFor(_selectedProduct!.id!);
    final target = _target(provider);

    return Scaffold(
      appBar: AppBar(title: const Text('Restock Product')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Product picker
            // Keyed by id: reloading the products makes new objects, which
            // would no longer match the selected one.
            DropdownButtonFormField<int>(
              initialValue: _selectedProduct?.id,
              decoration: const InputDecoration(
                labelText: 'Select Product *',
                prefixIcon: Icon(Icons.carpenter_outlined),
              ),
              items: products
                  .map((p) => DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          p.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (id) => setState(
                  () => _selectProduct(products.firstWhere((p) => p.id == id))),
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
                      ThousandsSeparatorInputFormatter()
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Purchase Price *',
                      suffixText: 'RWF',
                    ),
                    onChanged: (_) => _onPriceChanged(),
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
                      ThousandsSeparatorInputFormatter()
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Selling Price *',
                      suffixText: 'RWF',
                      errorMaxLines: 2,
                    ),
                    onChanged: (_) => _onPriceChanged(),
                    validator: (v) => sellingPriceError(v, _priceCtrl.text),
                  ),
                ),
              ],
            ),

            if (_pricesEntered) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    target != null ? Icons.merge_type : Icons.call_split,
                    size: 16,
                    color: Colors.grey.shade600,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      target == null
                          ? 'Different purchase price from '
                              '${_selectedProduct!.name}: this stock becomes '
                              'a new product.'
                          : (target.id == _selectedProduct!.id
                                  ? 'Same purchase price: adds to '
                                      '${target.name}.'
                                  : 'This purchase price matches '
                                      '${target.name}: adds to it.') +
                              (_sameSelling(target)
                                  ? ''
                                  : ' Its selling price becomes '
                                      '${formatCurrency(_sell!)}.'),
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ),
                ],
              ),
              if (target == null) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _newNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'New Product Name *',
                    prefixIcon: Icon(Icons.add_box_outlined),
                  ),
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  onChanged: (_) => _newNameEdited = true,
                  validator: (v) {
                    final name = (v ?? '').trim().toLowerCase();
                    if (name.isEmpty) return 'Name the new product';
                    if (provider.products
                        .any((p) => p.name.trim().toLowerCase() == name)) {
                      return 'A product already has this name';
                    }
                    return null;
                  },
                ),
              ],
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
              StockPaymentSection(
                total: _total,
                payment: _payment,
                advances:
                    context.watch<ReceivableProvider>().openSupplierAdvances,
                accounts: context.watch<CashAccountProvider>().accounts,
                onChanged: () => setState(() {}),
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
