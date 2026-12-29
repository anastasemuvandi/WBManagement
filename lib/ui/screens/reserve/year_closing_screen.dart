import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/models/business_year.dart';
import '../../../core/models/year_closing.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/payable_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/providers/reserve_provider.dart';
import '../../../core/utils/closing_report.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/pdf_generator.dart';
import '../../widgets/amount_field.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/section_header.dart';
import '../settings/backup_section.dart';
import 'targets_screen.dart';

/// Closes a business year once it is over, and shows the report of one that
/// is closed. Before its end it shows what to prepare.
class YearClosingScreen extends StatefulWidget {
  final BusinessYear year;

  const YearClosingScreen({super.key, required this.year});

  @override
  State<YearClosingScreen> createState() => _YearClosingScreenState();
}

class _YearClosingScreenState extends State<YearClosingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _keptCtrl = TextEditingController();
  final _checked = <String>{};
  double? _value;
  bool _saving = false;

  static const _checks = [
    'All sales and expenses are recorded',
    'The stock is counted and corrected',
    'Debts, both ways, are reviewed',
  ];

  @override
  void initState() {
    super.initState();
    // School fees paid since the year ended need the money to stay.
    final ledger = context.read<ReserveProvider>().ledger;
    final paidSince = ledger.days
        .where((d) => !d.date.isBefore(widget.year.end))
        .fold(0.0, (sum, d) => sum + d.records.schoolFees);
    final left = _figures(0).schoolLeft;
    final keep = paidSince < left ? paidSince : left;
    if (keep > 0) _keptCtrl.text = formatAmountInput(keep);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadValue());
  }

  @override
  void dispose() {
    _keptCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadValue() async {
    try {
      final value = await context
          .read<ReserveProvider>()
          .businessValueAtEnd(widget.year);
      if (mounted) setState(() => _value = value);
    } catch (_) {
      if (mounted) _say('Could not work out the business value');
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  double get _kept => parseAmount(_keptCtrl.text) ?? 0;

  YearClosing _figures(double kept) => YearClosing.of(
        widget.year,
        context.read<ReserveProvider>().ledger,
        closedAt: DateTime.now(),
        valueAtEnd: _value ?? 0,
        schoolKept: kept,
      );

  Future<void> _close() async {
    if (!_formKey.currentState!.validate()) return;
    final provider = context.read<ReserveProvider>();
    final c = _figures(_kept);
    final sure = await showConfirmationDialog(
      context,
      title: 'Close the business year?',
      message: 'The reserve goes from ${formatCurrency(c.reserveLeft)} to '
          '${formatCurrency(c.reserveAfter)}. Business saving goes to 0 and '
          'school fees to ${formatCurrency(c.schoolKept)}. Receivables stay '
          'as they are.',
      confirmLabel: 'Close Year',
    );
    if (!sure || !mounted) return;
    setState(() => _saving = true);
    final ok = await provider.closeYear(widget.year, schoolKept: _kept);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      _say(failureText(provider.error, 'Could not close the year'));
      return;
    }
    _say('Business year closed');
    // Next, the targets of the new year, unless they are set already.
    if (provider.ledger.years.last.id == widget.year.id) {
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const TargetsScreen()));
    }
  }

  Future<void> _undo(YearClosing closing) async {
    final sure = await showConfirmationDialog(
      context,
      title: 'Undo the closing?',
      message: 'The money goes back from the reserve to the two funds, and '
          'this report is removed. You can then close the year again.',
      confirmLabel: 'Undo Closing',
      isDestructive: true,
    );
    if (!sure || !mounted) return;
    final ok = await context.read<ReserveProvider>().undoClosing(closing);
    if (!mounted) return;
    if (ok) {
      _loadValue();
    } else {
      _say('Could not undo the closing');
    }
  }

  Future<void> _print(YearClosing closing) async {
    final changes =
        context.read<ReserveProvider>().ledger.changesOf(widget.year);
    final pdf = await PdfGenerator.generateYearClosing(
        widget.year, closing, changes);
    await Printing.layoutPdf(
      onLayout: (_) => Future.value(pdf),
      name: 'Business_year_${widget.year.start.year}',
    );
  }

  List<Widget> _report(YearClosing c) => [
        for (final section in closingReport(widget.year, c,
            context.read<ReserveProvider>().ledger.changesOf(widget.year))) ...[
          SectionHeader(title: section.title.toUpperCase()),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (final (label, value) in section.rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                              child: Text(label,
                                  style: const TextStyle(fontSize: 13))),
                          Text(value,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ];

  List<Widget> _checklist() {
    final dash = context.watch<DashboardProvider>();
    final owed = context.watch<ReceivableProvider>().openReceivables;
    final owing = context.watch<PayableProvider>().openPayables;
    return [
      const SectionHeader(title: 'BEFORE CLOSING'),
      Card(
        child: Column(
          children: [
            for (final check in _checks)
              CheckboxListTile(
                value: _checked.contains(check),
                title: Text(check, style: const TextStyle(fontSize: 14)),
                subtitle: check != _checks.last
                    ? null
                    : Text('${owed.length} open owed to you, '
                        '${owing.length} open you owe'),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(() =>
                    v == true ? _checked.add(check) : _checked.remove(check)),
              ),
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('Make a backup',
                  style: TextStyle(fontSize: 14)),
              subtitle: Text(dash.lastBackup == null
                  ? 'None made yet'
                  : 'Last one: ${formatDate(dash.lastBackup!)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => backUp(context),
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<ReserveProvider>().ledger;
    final closing =
        ledger.closings.firstWhereOrNull((c) => c.yearId == widget.year.id);
    if (closing != null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Closing Report'),
          actions: [
            IconButton(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              tooltip: 'PDF',
              onPressed: () => _print(closing),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(yearLabel(widget.year),
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold)),
            Text('Closed on ${formatDate(closing.closedAt)}'),
            ..._report(closing),
            if (ledger.closings.last.id == closing.id) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => _undo(closing),
                icon: const Icon(Icons.undo),
                label: const Text('Undo Closing'),
              ),
            ],
          ],
        ),
      );
    }

    final over = ledger.hasStarted &&
        !ledger.days.last.date.isBefore(widget.year.end);
    final figures = _figures(_kept);
    final left = figures.schoolLeft;
    return Scaffold(
      appBar: AppBar(title: const Text('Close Business Year')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(yearLabel(widget.year),
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold)),
            if (!over)
              Text('It can be closed from ${formatDate(widget.year.end)}. '
                  'These are the figures so far.'),
            ..._checklist(),
            if (left > 0) ...[
              const SectionHeader(title: 'SCHOOL FEES FOR A COMING TERM'),
              AmountField(
                controller: _keptCtrl,
                label: 'Keep in school fees (optional)',
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (v) => (parseAmount(v) ?? 0) > left + 0.5
                    ? 'Only ${formatCurrency(left)} is left'
                    : null,
                onChanged: (_) => setState(() {}),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('The rest goes to the reserve.',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
              ),
            ],
            ..._report(figures),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: !over ||
                      _saving ||
                      _value == null ||
                      _checked.length < _checks.length
                  ? null
                  : _close,
              child: const Text('Close Year'),
            ),
            if (over && _checked.length < _checks.length)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Tick everything above first.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
              ),
          ],
        ),
      ),
    );
  }
}
