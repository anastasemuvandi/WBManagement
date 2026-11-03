import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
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
  // Once the user types a selling price, a matching batch stops overwriting it.
  bool _sellPriceEdited = false;
  final _payment = StockPayment();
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
    _payment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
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
    setState(() => _saving = true);

    final ok = await context.read<ProductProvider>().restock(
          productId: _selectedProduct!.id!,
          quantity: int.parse(_qtyCtrl.text),
          purchasePrice: double.parse(_priceCtrl.text),
          sellingPrice: double.parse(_sellPriceCtrl.text),
          advanceReceivableId: advance?.id,
          advanceAmount: _payment.typedAdvance,
          momoAmount: _payment.momo,
          bankAmount: _payment.bank,
          accountIds: _payment.accountIds,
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
