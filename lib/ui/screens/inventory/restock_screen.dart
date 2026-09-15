import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/product.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';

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
  DateTime _restockDate = DateTime.now();
  bool _saving = false;

  double get _total {
    final qty = int.tryParse(_qtyCtrl.text) ?? 0;
    final price = double.tryParse(_priceCtrl.text) ?? 0;
    return qty * price;
  }

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.preselectedProduct;
    if (_selectedProduct != null) {
      _priceCtrl.text =
          _selectedProduct!.defaultPurchasePrice.toStringAsFixed(0);
    }
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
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
    setState(() => _saving = true);

    final ok = await context.read<ProductProvider>().restock(
          productId: _selectedProduct!.id!,
          quantity: int.parse(_qtyCtrl.text),
          purchasePrice: double.parse(_priceCtrl.text),
          date: _restockDate,
        );

    setState(() => _saving = false);

    if (ok && mounted) {
      context.read<DashboardProvider>().load();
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
    final products = context.watch<ProductProvider>().activeProducts;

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
              onChanged: (p) {
                setState(() {
                  _selectedProduct = p;
                  if (p != null) {
                    _priceCtrl.text =
                        p.defaultPurchasePrice.toStringAsFixed(0);
                  }
                });
              },
              validator: (v) => v == null ? 'Select a product' : null,
            ),

            if (_selectedProduct != null) ...[
              const SizedBox(height: 8),
              Card(
                color: Colors.grey.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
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
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly
                    ],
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
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Purchase Price *',
                      suffixText: 'RWF',
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (v) => v == null || v.isEmpty
                        ? 'Required'
                        : null,
                  ),
                ),
              ],
            ),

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
