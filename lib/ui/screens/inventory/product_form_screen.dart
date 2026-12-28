import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/product.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/constants.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/stock_payment_section.dart';

class ProductFormScreen extends StatefulWidget {
  final Product? product;

  const ProductFormScreen({super.key, this.product});

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _buyPriceCtrl;
  late final TextEditingController _sellPriceCtrl;
  late final TextEditingController _thresholdCtrl;
  late final TextEditingController _initialStockCtrl;
  // How a new product's initial stock is paid for.
  final _payment = StockPayment();
  bool _saving = false;

  bool get _isEdit => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _descCtrl = TextEditingController(text: p?.description ?? '');
    _buyPriceCtrl = TextEditingController(
        text: p != null ? formatAmountInput(p.defaultPurchasePrice) : '');
    _sellPriceCtrl = TextEditingController(
        text: p != null ? formatAmountInput(p.defaultSellingPrice) : '');
    _thresholdCtrl = TextEditingController(
        text: (p?.lowStockThreshold ?? kDefaultLowStockThreshold).toString());
    _initialStockCtrl = TextEditingController(
        text: p != null ? p.quantityInPieces.toString() : '0');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _buyPriceCtrl.dispose();
    _sellPriceCtrl.dispose();
    _thresholdCtrl.dispose();
    _initialStockCtrl.dispose();
    _payment.dispose();
    super.dispose();
  }

  /// What a new product's initial stock cost.
  double get _initialCost =>
      (int.tryParse(_initialStockCtrl.text) ?? 0) *
      (parseAmount(_buyPriceCtrl.text) ?? 0);

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    // The form skips fields scrolled out of view, so check again here.
    if (sellingPriceError(_sellPriceCtrl.text, _buyPriceCtrl.text) != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'The selling price cannot be less than the purchase price')),
      );
      return;
    }
    final advance = _payment
        .advanceIn(context.read<ReceivableProvider>().openSupplierAdvances);
    if (!_isEdit && _payment.cash(advance, _initialCost) < -0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('MoMo and bank are more than is left to pay')),
      );
      return;
    }
    setState(() => _saving = true);

    final p = widget.product;
    final product = Product(
      id: p?.id,
      name: _nameCtrl.text.trim(),
      description: _descCtrl.text.trim().isEmpty
          ? null
          : _descCtrl.text.trim(),
      defaultPurchasePrice:
          parseAmount(_buyPriceCtrl.text) ?? 0,
      defaultSellingPrice:
          parseAmount(_sellPriceCtrl.text) ?? 0,
      quantityInPieces: p?.quantityInPieces ??
          (int.tryParse(_initialStockCtrl.text) ?? 0),
      lowStockThreshold:
          int.tryParse(_thresholdCtrl.text) ?? kDefaultLowStockThreshold,
      status: p?.status ?? 'active',
    );

    final provider = context.read<ProductProvider>();
    final paid = _initialCost > 0;
    final ok = _isEdit
        ? await provider.updateProduct(product)
        : await provider.addProduct(
            product,
            advanceReceivableId: paid ? advance?.id : null,
            advanceAmount: _payment.typedAdvance,
            fromAccounts: paid && _payment.fromAccounts,
            momoAmount: _payment.momo,
            bankAmount: _payment.bank,
            accountIds: _payment.accountIds,
          );

    setState(() => _saving = false);

    if (ok && mounted) {
      if (paid) {
        context.read<ReceivableProvider>().load();
        context.read<CashAccountProvider>().load();
      }
      Navigator.pop(context);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(provider.error, 'Could not save the product')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Product' : 'Add Product'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Product Name *',
                hintText: 'e.g. PINE PLANK 4×8',
                prefixIcon: Icon(Icons.carpenter_outlined),
              ),
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [UpperCaseTextFormatter()],
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Name is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descCtrl,
              decoration: const InputDecoration(
                labelText: 'Description / Size (optional)',
                hintText: 'e.g. 4ft × 8ft, thickness 2cm',
                prefixIcon: Icon(Icons.info_outline),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'PRICING',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey.shade600,
                  letterSpacing: 0.5),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _buyPriceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      ThousandsSeparatorInputFormatter()
                    ],
                    decoration: InputDecoration(
                      labelText: 'Purchase Price *',
                      suffixText: 'RWF',
                      // A restock at another purchase price becomes a new product.
                      helperText: _isEdit ? 'Restocks at another price make a new product' : null,
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (v) => v == null || v.isEmpty
                        ? 'Required'
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sellPriceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      ThousandsSeparatorInputFormatter()
                    ],
                    decoration: InputDecoration(
                      labelText: 'Selling Price *',
                      suffixText: 'RWF',
                      // A restock at another selling price updates it.
                      helperText: _isEdit ? 'Restocks at another price update it' : null,
                      errorMaxLines: 2,
                    ),
                    validator: (v) => sellingPriceError(v, _buyPriceCtrl.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'STOCK',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey.shade600,
                  letterSpacing: 0.5),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (!_isEdit)
                  Expanded(
                    child: TextFormField(
                      controller: _initialStockCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Initial Stock (pcs)',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                if (!_isEdit) const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _thresholdCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Low Stock Threshold',
                      hintText: '10',
                    ),
                    validator: (v) {
                      if (v == null || v.isEmpty) return null;
                      if (int.tryParse(v) == null) return 'Must be a whole number';
                      return null;
                    },
                  ),
                ),
              ],
            ),
            if (!_isEdit && _initialCost > 0) ...[
              const SizedBox(height: 16),
              Card(
                color: Colors.blue.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Initial Stock Cost:',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        formatCurrency(_initialCost),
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
                total: _initialCost,
                payment: _payment,
                advances:
                    context.watch<ReceivableProvider>().openSupplierAdvances,
                accounts: context.watch<CashAccountProvider>().accounts,
                allowNoAccount: true,
                onChanged: () => setState(() {}),
              ),
            ],
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(_isEdit ? 'Update Product' : 'Add Product'),
            ),
          ],
        ),
      ),
    );
  }
}
