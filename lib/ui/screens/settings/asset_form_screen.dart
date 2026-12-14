import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/asset.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/constants.dart';
import '../../../core/utils/formatters.dart';
import '../../widgets/payment_split.dart';

class AssetFormScreen extends StatefulWidget {
  final Asset? asset;

  const AssetFormScreen({super.key, this.asset});

  @override
  State<AssetFormScreen> createState() => _AssetFormScreenState();
}

class _AssetFormScreenState extends State<AssetFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _valueCtrl;
  late final TextEditingController _depRateCtrl;
  late final TextEditingController _noteCtrl;
  late String _category;
  late DateTime _purchaseDate;
  final _momoCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _accountIds = <String, int>{};
  // Off for an asset the business already had, or one bought outside the
  // accounts: its value is recorded without touching any account.
  bool _fromAccounts = true;
  bool _saving = false;

  bool get _isEdit => widget.asset != null;

  @override
  void initState() {
    super.initState();
    final a = widget.asset;
    _nameCtrl = TextEditingController(text: a?.name ?? '');
    _costCtrl = TextEditingController(
        text: a != null ? a.purchaseCost.toStringAsFixed(0) : '');
    _valueCtrl = TextEditingController(
        text: a != null ? a.currentValue.toStringAsFixed(0) : '');
    _depRateCtrl = TextEditingController(
        text: a?.depreciationRate?.toStringAsFixed(1) ?? '');
    _noteCtrl = TextEditingController(text: a?.note ?? '');
    _category = a?.category ?? kAssetCategories.first;
    _purchaseDate = a?.purchaseDate ?? DateTime.now();
    if (a != null) {
      _fromAccounts = a.paidFromAccounts;
      if (a.momoAmount > 0) _momoCtrl.text = a.momoAmount.toStringAsFixed(0);
      if (a.bankAmount > 0) _bankCtrl.text = a.bankAmount.toStringAsFixed(0);
    }
  }

  double get _cost => double.tryParse(_costCtrl.text) ?? 0;
  double get _cash =>
      _fromAccounts ? PaymentSplit.cashOf(_cost, _momoCtrl, _bankCtrl) : 0;
  double? get _rate => double.tryParse(_depRateCtrl.text);

  @override
  void dispose() {
    _nameCtrl.dispose();
    _costCtrl.dispose();
    _valueCtrl.dispose();
    _depRateCtrl.dispose();
    _noteCtrl.dispose();
    _momoCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_cash < -0.005) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('MoMo and bank are more than the purchase cost')));
      return;
    }
    setState(() => _saving = true);

    final a = widget.asset;
    final asset = Asset(
      id: a?.id,
      name: _nameCtrl.text.trim(),
      category: _category,
      purchaseDate: _purchaseDate,
      purchaseCost: double.tryParse(_costCtrl.text) ?? 0,
      currentValue: double.tryParse(_valueCtrl.text) ?? 0,
      depreciationRate: _depRateCtrl.text.isEmpty
          ? null
          : double.tryParse(_depRateCtrl.text),
      status: a?.status ?? 'active',
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      cashAmount: _cash,
      momoAmount: _fromAccounts ? PaymentSplit.amount(_momoCtrl) : 0,
      bankAmount: _fromAccounts ? PaymentSplit.amount(_bankCtrl) : 0,
    );

    final provider = context.read<AssetProvider>();
    final cashAccounts = context.read<CashAccountProvider>();
    final dashboard = context.read<DashboardProvider>();
    final ok = _isEdit
        ? await provider.updateAsset(asset, accountIds: _accountIds)
        : await provider.addAsset(asset, accountIds: _accountIds);

    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      cashAccounts.load();
      dashboard.load();
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(provider.error, 'Could not save the asset')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Asset' : 'Register Asset'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Asset Name *',
                hintText: 'e.g. Toyota HiAce Truck',
                prefixIcon: Icon(Icons.business_outlined),
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Category *',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: kAssetCategories
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _category = v!),
            ),
            const SizedBox(height: 12),

            // Purchase date
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _purchaseDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _purchaseDate = picked);
              },
              borderRadius: BorderRadius.circular(8),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Purchase Date',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(formatDate(_purchaseDate)),
              ),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _costCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Purchase Cost *',
                      suffixText: 'RWF',
                    ),
                    validator: (v) =>
                        v == null || v.isEmpty ? 'Required' : null,
                    onChanged: (v) {
                      if (_valueCtrl.text.isEmpty) {
                        _valueCtrl.text = v;
                      }
                      setState(() {});
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _valueCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                          RegExp(r'^\d+\.?\d{0,2}'))
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Current Value *',
                      suffixText: 'RWF',
                    ),
                    validator: (v) => (_rate ?? 0) <= 0 &&
                            (v == null || v.isEmpty)
                        ? 'Required'
                        : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _depRateCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                    RegExp(r'^\d+\.?\d{0,1}'))
              ],
              decoration: const InputDecoration(
                labelText: 'Depreciation Rate (% per year)',
                hintText: 'e.g. 20 for 20% per year (optional)',
                suffixText: '%/yr',
                prefixIcon: Icon(Icons.trending_down_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if ((_rate ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 6),
                child: Text(
                  'Worth ${formatCurrency(Asset(
                    name: '',
                    category: '',
                    purchaseDate: _purchaseDate,
                    purchaseCost: _cost,
                    currentValue: 0,
                    depreciationRate: _rate,
                  ).computeDepreciatedValue(DateTime.now()))} today: the '
                  'cost less ${_depRateCtrl.text}% of it per year since the '
                  'purchase date. This is used instead of the current value.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ),
            const SizedBox(height: 4),
            PaymentSplit(
              title: 'Paid from an account',
              offSubtitle: 'No account, e.g. an asset the business already had',
              withdrawal: true,
              total: _cost,
              useAccounts: _fromAccounts,
              onUseAccountsChanged: (v) => setState(() => _fromAccounts = v),
              momoCtrl: _momoCtrl,
              bankCtrl: _bankCtrl,
              accounts: context.watch<CashAccountProvider>().accounts,
              accountIds: _accountIds,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                prefixIcon: Icon(Icons.note_outlined),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 32),

            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text(_isEdit ? 'Update Asset' : 'Register Asset'),
            ),
          ],
        ),
      ),
    );
  }
}
