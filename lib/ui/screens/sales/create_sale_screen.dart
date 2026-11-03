import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/product.dart';
import '../../../core/models/sale.dart';
import '../../../core/models/sale_item.dart';
import '../../../core/models/stock_batch.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import 'sale_detail_screen.dart';

class _LineItem {
  Product product;
  StockBatch batch;
  int quantity;
  double unitPrice;

  _LineItem({required this.product, required this.batch})
      : unitPrice = batch.sellingPrice,
        quantity = 1;

  double get lineTotal => quantity * unitPrice;
}

class CreateSaleScreen extends StatefulWidget {
  const CreateSaleScreen({super.key});

  @override
  State<CreateSaleScreen> createState() => _CreateSaleScreenState();
}

class _CreateSaleScreenState extends State<CreateSaleScreen> {
  final _formKey = GlobalKey<FormState>();
  final _customerCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  DateTime _saleDate = DateTime.now();
  String _paymentType = 'cash';
  final List<_LineItem> _items = [];
  bool _saving = false;

  @override
  void dispose() {
    _customerCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double get _total => _items.fold(0, (s, i) => s + i.lineTotal);

  void _addProduct(Product product, StockBatch batch) {
    final existing = _items.indexWhere((i) => i.batch.id == batch.id);
    if (existing != -1) {
      setState(() => _items[existing].quantity++);
    } else {
      setState(() => _items.add(_LineItem(product: product, batch: batch)));
    }
  }

  Future<void> _showProductPicker() async {
    final provider = context.read<ProductProvider>();
    final products = provider.activeProducts;
    // One row per price batch, so stock bought at different prices is picked
    // separately; a product with no stock left keeps a disabled row.
    final rows = <(Product, StockBatch?)>[
      for (final p in products)
        ...switch (provider.batchesFor(p.id!)) {
          [] => [(p, null)],
          final batches => batches.map((b) => (p, b)),
        },
    ];
    if (products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active products. Add products first.')),
      );
      return;
    }
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        expand: false,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Select Product',
                  style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Expanded(
              child: ListView.separated(
                controller: scrollCtrl,
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final (p, batch) = rows[i];
                  final priced = provider.batchesFor(p.id!).length > 1;
                  return ListTile(
                    enabled: batch != null,
                    title: Text(p.name),
                    subtitle: Text(
                      priced
                          ? 'Bought at ${formatCurrency(batch!.purchasePrice)}'
                          : p.description?.isNotEmpty == true
                              ? p.description!
                              : 'Stock: ${batch?.quantity ?? 0} pcs',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatCurrency(
                              batch?.sellingPrice ?? p.defaultSellingPrice),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (batch == null)
                          const Text('Out of stock',
                              style: TextStyle(
                                  color: Colors.red, fontSize: 10))
                        else
                          Text('${batch.quantity} pcs',
                              style: const TextStyle(fontSize: 10)),
                      ],
                    ),
                    onTap: batch == null
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            _addProduct(p, batch);
                          },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one product')),
      );
      return;
    }
    // Check stock
    for (final item in _items) {
      if (item.quantity > item.batch.quantity) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Not enough stock for ${item.product.name} bought at '
                '${formatCurrency(item.batch.purchasePrice)} '
                '(${item.batch.quantity} available)'),
          ),
        );
        return;
      }
    }

    setState(() => _saving = true);

    final sale = Sale(
      date: _saleDate,
      customerName: _customerCtrl.text.trim().isEmpty
          ? null
          : _customerCtrl.text.trim(),
      paymentType: _paymentType,
      totalAmount: _total,
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
    );

    final saleItems = _items
        .map((item) => SaleItem(
              saleId: 0,
              productId: item.product.id!,
              productName: item.product.name,
              quantity: item.quantity,
              unitPrice: item.unitPrice,
              lineTotal: item.lineTotal,
              batchId: item.batch.id,
              unitCost: item.batch.purchasePrice,
            ))
        .toList();

    final saleId = await context.read<SaleProvider>().createSale(
      sale: sale,
      items: saleItems,
    );

    setState(() => _saving = false);

    if (!mounted) return;

    if (saleId != null) {
      context.read<ProductProvider>().load();
      context.read<ReceivableProvider>().load();
      context.read<DashboardProvider>().load();
      // Navigate to detail / offer invoice
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => SaleDetailScreen(saleId: saleId),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to save sale')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New Sale')),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Date
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _saleDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) {
                        setState(() => _saleDate = picked);
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Sale Date',
                        prefixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                      child: Text(formatDate(_saleDate)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Payment type
                  Row(
                    children: [
                      Expanded(
                        child: _PaymentToggle(
                          label: 'Cash',
                          icon: Icons.payments_outlined,
                          color: AppTheme.cashColor,
                          selected: _paymentType == 'cash',
                          onTap: () =>
                              setState(() => _paymentType = 'cash'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _PaymentToggle(
                          label: 'Debt / Credit',
                          icon: Icons.credit_card_outlined,
                          color: AppTheme.debtColor,
                          selected: _paymentType == 'debt',
                          onTap: () =>
                              setState(() => _paymentType = 'debt'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Customer name — required for debt, optional for cash
                  TextFormField(
                    controller: _customerCtrl,
                    decoration: InputDecoration(
                      labelText: _paymentType == 'debt'
                          ? 'Debtor Name *'
                          : 'Customer Name (optional)',
                      prefixIcon: const Icon(Icons.person_outline),
                    ),
                    validator: (v) {
                      if (_paymentType == 'debt' &&
                          (v == null || v.trim().isEmpty)) {
                        return 'Debtor name is required for debt sales';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Line items
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Items',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  )),
                      TextButton.icon(
                        onPressed: _showProductPicker,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add Product'),
                      ),
                    ],
                  ),

                  if (_items.isEmpty)
                    Container(
                      height: 80,
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: Colors.grey.shade200,
                            style: BorderStyle.solid),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: Text(
                          'Tap "Add Product" to start',
                          style: TextStyle(color: Colors.grey.shade400),
                        ),
                      ),
                    )
                  else
                    ...List.generate(_items.length, (i) {
                      final item = _items[i];
                      return _LineItemRow(
                        item: item,
                        onQuantityChanged: (q) =>
                            setState(() => item.quantity = q),
                        onPriceChanged: (p) =>
                            setState(() => item.unitPrice = p),
                        onRemove: () => setState(() => _items.removeAt(i)),
                      );
                    }),

                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      prefixIcon: Icon(Icons.note_outlined),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),

            // Bottom total & save bar
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'TOTAL',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          formatCurrency(_total),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(120, 50),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save Sale'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentToggle extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _PaymentToggle({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.12) : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: selected ? color : Colors.grey.shade500, size: 18),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? color : Colors.grey.shade600,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineItemRow extends StatefulWidget {
  final _LineItem item;
  final ValueChanged<int> onQuantityChanged;
  final ValueChanged<double> onPriceChanged;
  final VoidCallback onRemove;

  const _LineItemRow({
    required this.item,
    required this.onQuantityChanged,
    required this.onPriceChanged,
    required this.onRemove,
  });

  @override
  State<_LineItemRow> createState() => _LineItemRowState();
}

class _LineItemRowState extends State<_LineItemRow> {
  late final TextEditingController _priceCtrl;
  late final TextEditingController _qtyCtrl;

  @override
  void initState() {
    super.initState();
    _priceCtrl = TextEditingController(
        text: widget.item.unitPrice.toStringAsFixed(0));
    _qtyCtrl =
        TextEditingController(text: widget.item.quantity.toString());
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item.product.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Bought at ${formatCurrency(widget.item.batch.purchasePrice)}'
                        '  ·  ${widget.item.batch.quantity} pcs available',
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade500),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: widget.onRemove,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                // Quantity
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Qty (pcs)',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final q = int.tryParse(v) ?? 1;
                      widget.onQuantityChanged(q < 1 ? 1 : q);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                // Unit price
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Unit Price (RWF)',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final p = double.tryParse(v) ?? 0;
                      widget.onPriceChanged(p);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Line total: ${formatCurrency(widget.item.lineTotal)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
