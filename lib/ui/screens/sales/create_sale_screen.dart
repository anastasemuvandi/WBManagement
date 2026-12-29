import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/cash_account.dart';
import '../../../core/models/customer.dart';
import '../../../core/models/product.dart';
import '../../../core/models/sale.dart';
import '../../../core/models/sale_item.dart';
import '../../../core/models/stock_batch.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../ui/theme/app_theme.dart';
import '../../widgets/account_picker.dart';
import '../../widgets/closed_year.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/due_date.dart';
import 'sale_detail_screen.dart';

/// Opens [sale] for editing, or explains why it cannot be edited. Returns
/// whether it was changed.
Future<bool> openSaleEditor(BuildContext context, Sale sale) async {
  final sales = context.read<SaleProvider>();
  final blocked = await sales.editBlockReason(sale.id!);
  if (!context.mounted) return false;
  if (blocked != null) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cannot Edit Sale'),
        content: Text(blocked),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
    return false;
  }
  final items = await sales.getSaleItems(sale.id!);
  final debt = await DatabaseHelper().getReceivableBySaleId(sale.id!);
  if (!context.mounted) return false;
  final changed = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => CreateSaleScreen.edit(
          sale: sale, items: items, debtDueDate: debt?.dueDate),
    ),
  );
  return changed == true;
}

class _LineItem {
  Product product;
  StockBatch batch;
  int quantity;
  double unitPrice;

  _LineItem({required this.product, required this.batch})
      : unitPrice = batch.sellingPrice,
        quantity = 1;

  double get lineTotal => quantity * unitPrice;

  /// What selling below the purchase price loses; 0 when it does not.
  double get loss {
    final each = batch.purchasePrice - unitPrice;
    return each > 0.005 ? each * quantity : 0;
  }
}

/// Records a new sale, or with [sale] and its [items] edits that sale: the
/// form opens filled in with it, and saving replaces it (see
/// SaleProvider.updateSale) and returns true.
class CreateSaleScreen extends StatefulWidget {
  final Sale? sale;
  final List<SaleItem> items;
  final DateTime? debtDueDate;

  const CreateSaleScreen({super.key})
      : sale = null,
        items = const [],
        debtDueDate = null;

  const CreateSaleScreen.edit({
    super.key,
    required Sale this.sale,
    required this.items,
    this.debtDueDate,
  });

  @override
  State<CreateSaleScreen> createState() => _CreateSaleScreenState();
}

class _CreateSaleScreenState extends State<CreateSaleScreen> {
  final _formKey = GlobalKey<FormState>();
  final _customerCtrl = TextEditingController();
  final _customerFocus = FocusNode();
  final _phoneCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _debtCtrl = TextEditingController(text: '0');
  final _momoCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  DateTime _saleDate = DateTime.now();
  late DateTime? _dueDate = widget.debtDueDate;
  final List<_LineItem> _items = [];
  List<Customer> _customers = [];
  // The customer picked from the list; cleared once the name is edited away
  // from theirs, which makes the sale's customer a new one.
  Customer? _selectedCustomer;
  // Account chosen per method, for methods with more than one account.
  final Map<String, int> _accountIds = {};
  bool _saving = false;
  // Pieces per batch that the sale being edited took. Saving gives them back
  // before taking the new quantities, so they count as available.
  final Map<int, int> _returned = {};

  bool get _editing => widget.sale != null;

  @override
  void initState() {
    super.initState();
    final sale = widget.sale;
    if (sale != null) _fillFrom(sale);
    context.read<SaleProvider>().getCustomers().then((c) {
      if (!mounted) return;
      setState(() {
        _customers = c;
        if (sale?.customerId != null) {
          _selectedCustomer =
              c.where((x) => x.id == sale!.customerId).firstOrNull;
        }
      });
    });
  }

  /// Fills the form with the sale being edited.
  void _fillFrom(Sale sale) {
    _saleDate = sale.date;
    _customerCtrl.text = sale.customerName ?? '';
    _phoneCtrl.text = sale.customerPhone ?? '';
    _notesCtrl.text = sale.notes ?? '';
    _debtCtrl.text = formatAmountInput(sale.debtAmount);
    if (sale.momoAmount > 0) _momoCtrl.text = formatAmountInput(sale.momoAmount);
    if (sale.bankAmount > 0) _bankCtrl.text = formatAmountInput(sale.bankAmount);
    for (final item in widget.items) {
      if (item.batchId == null) continue;
      _returned[item.batchId!] = (_returned[item.batchId!] ?? 0) + item.quantity;
    }
    final products = context.read<ProductProvider>();
    for (final item in widget.items) {
      final product =
          products.products.where((p) => p.id == item.productId).firstOrNull;
      final batch = _batchesOf(product?.id)
          .where((b) => b.id == item.batchId)
          .firstOrNull;
      // editBlockReason keeps sales whose batches are gone out of here.
      if (product == null || batch == null) continue;
      final existing = _items.where((i) => i.batch.id == batch.id).firstOrNull;
      if (existing != null) {
        existing.quantity += item.quantity;
      } else {
        _items.add(_LineItem(product: product, batch: batch)
          ..quantity = item.quantity
          ..unitPrice = item.unitPrice);
      }
    }
    context.read<SaleProvider>().getSaleAccountIds(sale.id!).then((ids) {
      if (mounted) setState(() => _accountIds.addAll(ids));
    });
  }

  /// The product's batches that can be sold from, each with the pieces the
  /// sale being edited took from it counted back in.
  List<StockBatch> _batchesOf(int? productId) {
    if (productId == null) return const [];
    return [
      for (final b
          in context.read<ProductProvider>().allBatchesFor(productId))
        if (b.quantity + (_returned[b.id] ?? 0) > 0)
          b.copyWith(quantity: b.quantity + (_returned[b.id] ?? 0)),
    ];
  }

  @override
  void dispose() {
    _customerCtrl.dispose();
    _customerFocus.dispose();
    _phoneCtrl.dispose();
    _notesCtrl.dispose();
    _debtCtrl.dispose();
    _momoCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  double get _total => _items.fold(0, (s, i) => s + i.lineTotal);

  static double _amount(TextEditingController c) =>
      parseAmount(c.text) ?? 0;
  double get _debt => _amount(_debtCtrl);
  double get _momo => _amount(_momoCtrl);
  double get _bank => _amount(_bankCtrl);
  // Whatever is neither owed nor paid by MoMo or bank is paid in cash.
  double get _cash => _total - _debt - _momo - _bank;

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
        ...switch (_batchesOf(p.id)) {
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
                  final priced = _batchesOf(p.id).length > 1;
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

  /// Asks before selling anything below its purchase price. It may be meant,
  /// so it is not refused.
  Future<bool> _confirmLoss() async {
    final losing = _items.where((i) => i.loss > 0).toList();
    if (losing.isEmpty) return true;
    final loss = losing.fold<double>(0, (sum, i) => sum + i.loss);
    return showConfirmationDialog(
      context,
      title: 'Selling Below Cost',
      message: [
        for (final i in losing)
          '${i.product.name}: bought at '
              '${formatCurrency(i.batch.purchasePrice)}, selling at '
              '${formatCurrency(i.unitPrice)}.',
        'You lose ${formatCurrency(loss)} on '
            '${losing.length == 1 ? 'this item' : 'these items'}.',
      ].join('\n\n'),
      confirmLabel: 'Sell Anyway',
      cancelLabel: 'Go Back',
      isDestructive: true,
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

    if (_cash < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Debt, MoMo and bank add up to more than the total')),
      );
      return;
    }

    if (!await _confirmLoss() || !mounted) return;
    if (!await confirmClosedYear(
            context, [_saleDate, if (_editing) widget.sale!.date]) ||
        !mounted) {
      return;
    }

    setState(() => _saving = true);

    final name = _customerCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final sale = Sale(
      date: _saleDate,
      customerId: _selectedCustomer?.id,
      customerName: name.isEmpty ? null : name,
      customerPhone: phone.isEmpty ? null : phone,
      paymentType: _debt > 0 ? 'debt' : 'cash',
      totalAmount: _total,
      debtAmount: _debt,
      cashAmount: _cash,
      momoAmount: _momo,
      bankAmount: _bank,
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

    final sales = context.read<SaleProvider>();
    final int? saleId;
    if (_editing) {
      final ok = await sales.updateSale(
        saleId: widget.sale!.id!,
        sale: sale,
        items: saleItems,
        accountIds: _accountIds,
        debtDueDate: _dueDate,
      );
      saleId = ok ? widget.sale!.id : null;
    } else {
      saleId = await sales.createSale(
        sale: sale,
        items: saleItems,
        accountIds: _accountIds,
        debtDueDate: _dueDate,
      );
    }

    if (!mounted) return;
    setState(() => _saving = false);

    if (saleId != null) {
      context.read<ProductProvider>().load();
      context.read<CashAccountProvider>().load();
      context.read<ReceivableProvider>().load();
      context.read<DashboardProvider>().load();
      if (_editing) {
        Navigator.pop(context, true);
      } else {
        // Navigate to detail / offer invoice
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => SaleDetailScreen(saleId: saleId!),
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failureText(sales.error,
              _editing ? 'Could not save the changes' : 'Failed to save sale')),
        ),
      );
    }
  }

  /// Name with suggestions from past customers, each shown with their phone,
  /// and the phone beside it. Required only when part of the sale is owed.
  Widget _buildCustomer() {
    final name = _customerCtrl.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: Autocomplete<Customer>(
                textEditingController: _customerCtrl,
                focusNode: _customerFocus,
                displayStringForOption: (c) => c.name,
                optionsBuilder: (value) {
                  final q = value.text.trim().toLowerCase();
                  if (q.isEmpty) return _customers;
                  return _customers.where((c) =>
                      c.name.toLowerCase().contains(q) ||
                      (c.phone ?? '').contains(q));
                },
                onSelected: (c) => setState(() {
                  _selectedCustomer = c;
                  _phoneCtrl.text = c.phone ?? '';
                }),
                optionsViewBuilder: (ctx, onSelected, options) => Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        children: [
                          for (final c in options)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.person_outline),
                              title: Text(c.name),
                              subtitle: c.phone?.isNotEmpty == true
                                  ? Text(c.phone!)
                                  : null,
                              onTap: () => onSelected(c),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                fieldViewBuilder: (ctx, ctrl, focus, onSubmit) =>
                    TextFormField(
                  controller: ctrl,
                  focusNode: focus,
                  decoration: InputDecoration(
                    labelText: _debt > 0
                        ? 'Customer Name *'
                        : 'Customer Name (optional)',
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  onChanged: (v) => setState(() {
                    if (_selectedCustomer != null &&
                        v.trim() != _selectedCustomer!.name) {
                      _selectedCustomer = null;
                    }
                  }),
                  validator: (v) {
                    if (_debt > 0 && (v == null || v.trim().isEmpty)) {
                      return 'Required when part of the sale is owed';
                    }
                    return null;
                  },
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Phone (optional)',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
              ),
            ),
          ],
        ),
        if (name.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Text(
              _selectedCustomer != null
                  ? 'Existing customer'
                  : 'New customer, saved with this sale',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ),
      ],
    );
  }

  /// Debt first, then what was paid by MoMo and bank; cash is the rest.
  Widget _buildPayment(List<CashAccount> accounts) {
    String? notMoreThanTotal(String? v) {
      final amount = parseAmount(v ?? '') ?? 0;
      return amount > _total ? 'More than the total' : null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Payment',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                )),
        const SizedBox(height: 8),
        AmountField(
          controller: _debtCtrl,
          label: 'Debt (left owed)',
          hint: '0 if fully paid',
          validator: notMoreThanTotal,
          onChanged: (_) => setState(() {}),
        ),
        if (_debt > 0) ...[
          const SizedBox(height: 12),
          DueDateField(
            value: _dueDate,
            from: _saleDate,
            onChanged: (d) => setState(() => _dueDate = d),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [
                  AmountField(
                    controller: _momoCtrl,
                    label: 'MoMo',
                    validator: notMoreThanTotal,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_momo > 0) _accountPicker('momo', accounts),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                children: [
                  AmountField(
                    controller: _bankCtrl,
                    label: 'Bank',
                    validator: notMoreThanTotal,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_bank > 0) _accountPicker('bank', accounts),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          color: (_cash < 0 ? AppTheme.debtColor : AppTheme.cashColor)
              .withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.payments_outlined,
                        size: 18,
                        color:
                            _cash < 0 ? AppTheme.debtColor : AppTheme.cashColor),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Cash (the rest)',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text(
                      formatCurrency(_cash),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color:
                            _cash < 0 ? AppTheme.debtColor : AppTheme.cashColor,
                      ),
                    ),
                  ],
                ),
                if (_cash < 0)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Debt, MoMo and bank are more than the total',
                      style:
                          TextStyle(fontSize: 11, color: AppTheme.debtColor),
                    ),
                  ),
                if (_cash > 0) _accountPicker('cash', accounts),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _accountPicker(String type, List<CashAccount> accounts) =>
      AccountPicker(
        type: type,
        accounts: accounts,
        selectedId: _accountIds[type],
        onChanged: (id) => _accountIds[type] = id,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit Sale' : 'New Sale')),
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
                  _buildCustomer(),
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
                        // Keyed by batch so removing a line keeps the others'
                        // typed values with their own lines.
                        key: ValueKey(item.batch.id),
                        item: item,
                        onQuantityChanged: (q) =>
                            setState(() => item.quantity = q),
                        onPriceChanged: (p) =>
                            setState(() => item.unitPrice = p),
                        onRemove: () => setState(() => _items.removeAt(i)),
                      );
                    }),

                  const SizedBox(height: 16),
                  _buildPayment(
                      context.watch<CashAccountProvider>().accounts),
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
                        : Text(_editing ? 'Save Changes' : 'Save Sale'),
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

class _LineItemRow extends StatefulWidget {
  final _LineItem item;
  final ValueChanged<int> onQuantityChanged;
  final ValueChanged<double> onPriceChanged;
  final VoidCallback onRemove;

  const _LineItemRow({
    super.key,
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
        text: formatAmountInput(widget.item.unitPrice));
    _qtyCtrl =
        TextEditingController(text: widget.item.quantity.toString());
  }

  @override
  void didUpdateWidget(covariant _LineItemRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Adding the same product again raises the quantity from outside.
    if (int.tryParse(_qtyCtrl.text) != widget.item.quantity &&
        _qtyCtrl.text.isNotEmpty) {
      _qtyCtrl.text = widget.item.quantity.toString();
    }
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
                      errorMaxLines: 2,
                    ),
                    autovalidateMode: AutovalidateMode.always,
                    validator: (v) {
                      final q = int.tryParse(v ?? '') ?? 0;
                      if (q < 1) return 'At least 1';
                      final available = widget.item.batch.quantity;
                      return q > available ? 'Only $available available' : null;
                    },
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
                      ThousandsSeparatorInputFormatter(),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Unit Price (RWF)',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final p = parseAmount(v) ?? 0;
                      widget.onPriceChanged(p);
                    },
                  ),
                ),
              ],
            ),
            if (widget.item.loss > 0) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 16, color: AppTheme.errorColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Below the purchase price: you lose '
                      '${formatCurrency(widget.item.loss)}',
                      style: const TextStyle(
                          fontSize: 12, color: AppTheme.errorColor),
                    ),
                  ),
                ],
              ),
            ],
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
