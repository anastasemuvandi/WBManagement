import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/models/asset.dart';
import '../../../core/providers/asset_provider.dart';
import '../../../core/constants.dart';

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
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _costCtrl.dispose();
    _valueCtrl.dispose();
    _depRateCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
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
    );

    final provider = context.read<AssetProvider>();
    final ok = _isEdit
        ? await provider.updateAsset(asset)
        : await provider.addAsset(asset);

    setState(() => _saving = false);
    if (ok && mounted) Navigator.pop(context);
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
              value: _category,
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
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading:
                  const Icon(Icons.calendar_today_outlined),
              title: Text(
                  'Purchase Date: ${_purchaseDate.day}/${_purchaseDate.month}/${_purchaseDate.year}'),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _purchaseDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) {
                  setState(() => _purchaseDate = picked);
                }
              },
              trailing: const Icon(Icons.chevron_right),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: Colors.grey.shade300),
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
                    validator: (v) =>
                        v == null || v.isEmpty ? 'Required' : null,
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
