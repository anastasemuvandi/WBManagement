import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/business_year.dart';
import '../../../core/providers/reserve_provider.dart';
import '../../../core/utils/formatters.dart';
import '../../theme/app_theme.dart';

/// Sets the targets of the business year, or of the next one when the last
/// is over.
class TargetsScreen extends StatefulWidget {
  const TargetsScreen({super.key});

  @override
  State<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends State<TargetsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _schoolCtrl = TextEditingController();
  final _savingCtrl = TextEditingController();
  // The year being changed; null when setting a new one.
  BusinessYear? _year;
  // The first day free after the year before, if there is one.
  DateTime? _earliest;
  late DateTime _start;
  double? _value;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final years = context.read<ReserveProvider>().ledger.years;
    final last = years.lastOrNull;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (last != null && today.isBefore(last.end)) {
      _year = last;
      _start = last.start;
      _value = last.businessValue;
      if (years.length > 1) _earliest = years[years.length - 2].end;
    } else {
      _earliest = last?.end;
      _start = last?.end ?? today;
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeValue());
    }
    _schoolCtrl.text = formatAmountInput(last?.schoolPercent ?? 12.5);
    _savingCtrl.text = formatAmountInput(last?.savingPercent ?? 25);
  }

  @override
  void dispose() {
    _schoolCtrl.dispose();
    _savingCtrl.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _takeValue() async {
    try {
      final value = await context.read<ReserveProvider>().businessValueNow();
      if (mounted) setState(() => _value = value);
    } catch (_) {
      if (mounted) _say('Could not work out the business value');
    }
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: _earliest ?? DateTime(2020),
      lastDate: DateTime(_start.year > now.year ? _start.year + 1 : now.year + 1,
          12, 31),
    );
    if (picked != null) setState(() => _start = picked);
  }

  BusinessYear _draft() => BusinessYear(
        id: _year?.id,
        start: _start,
        businessValue: _value ?? 0,
        schoolPercent: parseAmount(_schoolCtrl.text) ?? 0,
        savingPercent: parseAmount(_savingCtrl.text) ?? 0,
        setAt: _value == _year?.businessValue
            ? _year?.setAt ?? DateTime.now()
            : DateTime.now(),
      );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if ((_value ?? 0) <= 0) {
      _say('The business value must be above 0 to set targets by it');
      return;
    }
    final provider = context.read<ReserveProvider>();
    setState(() => _saving = true);
    final ok = await provider.saveYear(_draft());
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.pop(context);
    } else {
      _say('Could not save the targets');
    }
  }

  Widget _percent(TextEditingController ctrl, String label) => TextFormField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [ThousandsSeparatorInputFormatter()],
        decoration: InputDecoration(labelText: label, suffixText: '%'),
        onChanged: (_) => setState(() {}),
        validator: (v) {
          final n = parseAmount(v);
          return n == null || n < 0 || n > 100 ? 'Enter 0 to 100' : null;
        },
      );

  @override
  Widget build(BuildContext context) {
    final y = _draft();
    Widget row(String label, double yearly, double daily,
            {bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: DefaultTextStyle.merge(
            style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                Expanded(
                    child: Text(formatCurrency(yearly),
                        textAlign: TextAlign.end)),
                Expanded(
                    child:
                        Text(formatCurrency(daily), textAlign: TextAlign.end)),
              ],
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(
          title: Text(
              _year == null ? 'Set Business Year Targets' : 'Edit Targets')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            InkWell(
              onTap: _pickStart,
              borderRadius: BorderRadius.circular(8),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Business year starts on (day 1)',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(formatDate(_start)),
              ),
            ),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: InputDecoration(
                labelText: 'Business value',
                helperText: _year == null
                    ? 'What the business is worth now. It is kept for the '
                        'whole year.'
                    : 'As it was on ${formatDate(y.setAt)}',
                helperMaxLines: 2,
                suffixIcon: _year == null
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: "Use today's value",
                        onPressed: _takeValue,
                      ),
              ),
              child: Text(_value == null ? '...' : formatCurrency(_value!)),
            ),
            const SizedBox(height: 16),
            _percent(_schoolCtrl, 'School fees, of the business value'),
            const SizedBox(height: 16),
            _percent(_savingCtrl, 'Business saving, of the business value'),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const Row(
                      children: [
                        Expanded(child: SizedBox()),
                        Expanded(
                            child: Text('Yearly', textAlign: TextAlign.end)),
                        Expanded(
                            child: Text('Daily', textAlign: TextAlign.end)),
                      ],
                    ),
                    row('School fees', y.schoolTarget, y.dailySchool),
                    row('Saving', y.savingTarget, y.dailySaving),
                    const Divider(),
                    row('Total', y.schoolTarget + y.savingTarget,
                        y.dailySchool + y.dailySaving,
                        bold: true),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Every midnight the daily amounts move out of the reserve, even '
              'when that leaves it below zero. The next profits fill the gap.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            if (_year != null) ...[
              const SizedBox(height: 8),
              const Text(
                'Changes apply from day 1 of this business year, so the '
                'balances so far change too.',
                style: TextStyle(fontSize: 12, color: AppTheme.warningColor),
              ),
            ],
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _saving || _value == null ? null : _save,
              child: const Text('Save Targets'),
            ),
          ],
        ),
      ),
    );
  }
}
