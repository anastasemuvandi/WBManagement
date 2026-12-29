import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/providers/receivable_provider.dart';
import '../../../core/utils/formatters.dart';

/// Sets how much of the business value the debts owed to it may be.
Future<void> showDebtLimitDialog(BuildContext context) => showDialog<void>(
    context: context, builder: (_) => const _DebtLimitDialog());

class _DebtLimitDialog extends StatefulWidget {
  const _DebtLimitDialog();

  @override
  State<_DebtLimitDialog> createState() => _DebtLimitDialogState();
}

class _DebtLimitDialogState extends State<_DebtLimitDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final percent = context.read<ReceivableProvider>().debtLimitPercent;
    _ctrl = TextEditingController(
        text: percent == null ? '' : formatAmountInput(percent));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String? _error(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final n = parseAmount(text);
    return n == null || n <= 0 || n > 100 ? 'Enter more than 0, up to 100' : null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final provider = context.read<ReceivableProvider>();
    final ok = await provider.setDebtLimit(parseAmount(_ctrl.text));
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(provider.error, 'Could not save the limit'))));
  }

  @override
  Widget build(BuildContext context) {
    final percent =
        _error(_ctrl.text) == null ? parseAmount(_ctrl.text) : null;
    String label(double p) => '${formatAmountInput(p)}%';
    return AlertDialog(
      title: const Text('Debt Limit'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('How much of the business value may be in debts owed '
                  'to you?'),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ctrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(
                    labelText: 'Limit', hintText: 'e.g. 20', suffixText: '%'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: _error,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Text(
                percent == null
                    ? 'Leave empty for no limit.'
                    : 'Green up to ${label(percent / 2)}, yellow up to '
                        '${label(percent)}, red above.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
            onPressed: _saving ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
