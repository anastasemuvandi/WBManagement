import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/product.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/constants.dart';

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
  bool _saving = false;

  bool get _isEdit => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _descCtrl = TextEditingController(text: p?.description ?? '');
    _buyPriceCtrl = TextEditingController(
        text: p != null ? p.defaultPurchasePrice.toStringAsFixed(0) : '');
    _sellPriceCtrl = TextEditingController(
        text: p != null ? p.defaultSellingPrice.toStringAsFixed(0) : '');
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
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final p = widget.product;
    final product = Product(
      id: p?.id,
      name: _nameCtrl.text.trim(),
      description: _descCtrl.text.trim().isEmpty
          ? null
          : _descCtrl.text.trim(),
      defaultPurchasePrice:
          double.tryParse(_buyPriceCtrl.text) ?? 0,
      defaultSellingPrice:
          double.tryParse(_sellPriceCtrl.text) ?? 0,
      quantityInPieces: p?.quantityInPieces ??
          (int.tryParse(_initialStockCtrl.text) ?? 0),
      lowStockThreshold:
          int.tryParse(_thresholdCtrl.text) ?? kDefaultLowStockThreshold,
      status: p?.status ?? 'active',
    );

    final provider = context.read<ProductProvider>();
    final ok = _isEdit
        ? await provider.updateProduct(product)
        : await provider.addProduct(product);

    setState(() => _saving = false);

    if (ok && mounted) Navigator.pop(context);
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
                hintText: 'e.g. Pine Plank 4×8',
                prefixIcon: Icon(Icons.carpenter_outlined),
              ),
              textCapitalization: TextCapitalization.words,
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
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: InputDecoration(
                      labelText: 'Purchase Price *',
                      suffixText: 'RWF',
                      // Stock on hand keeps the prices of its own batch.
                      helperText: _isEdit ? 'Default for next restock' : null,
                    ),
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
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: InputDecoration(
                      labelText: 'Selling Price *',
                      suffixText: 'RWF',
                      // Stock on hand keeps the prices of its own batch.
                      helperText: _isEdit ? 'Default for next restock' : null,
                    ),
                    validator: (v) => v == null || v.isEmpty
                        ? 'Required'
                        : null,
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
