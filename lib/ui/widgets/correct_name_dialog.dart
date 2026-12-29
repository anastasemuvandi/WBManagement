import 'package:flutter/material.dart';
import '../../core/database/database_helper.dart' show Party;
import '../theme/app_theme.dart';
import 'party_name_field.dart';

/// Asks for the right spelling of [current], picked from [parties] or typed.
/// Returns it in capitals, or null when cancelled. [unnamed] when there was
/// no name yet.
Future<String?> showCorrectNameDialog(
  BuildContext context, {
  required String current,
  required List<Party> parties,
  bool unnamed = false,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _CorrectNameDialog(
          current: current, unnamed: unnamed, parties: parties),
    );

// A widget of its own so its controllers outlive the closing animation.
class _CorrectNameDialog extends StatefulWidget {
  final String current;
  final bool unnamed;
  final List<Party> parties;

  const _CorrectNameDialog({
    required this.current,
    required this.unnamed,
    required this.parties,
  });

  @override
  State<_CorrectNameDialog> createState() => _CorrectNameDialogState();
}

class _CorrectNameDialogState extends State<_CorrectNameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _ctrl =
      TextEditingController(text: widget.unnamed ? '' : widget.current);
  final _focus = FocusNode();

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _ctrl.text.trim().toUpperCase();
    final current = widget.current.trim().toUpperCase();
    final joins = name != current &&
        widget.parties.any((p) => p.name.trim().toUpperCase() == name);
    return AlertDialog(
      title: const Text('Correct Name'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PartyNameField(
                parties: widget.parties,
                label: 'Name *',
                missingText: 'Enter the name',
                controller: _ctrl,
                focusNode: _focus,
                onSelected: (_) => setState(() {}),
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 8),
              Text(
                widget.unnamed
                    ? 'Changed on this debt and its sale only.'
                    : joins
                        ? '$current and $name become one person, everywhere '
                            'in the app. This cannot be undone.'
                        : 'Changed everywhere $current is written: debts, '
                            'sales, customers and payables.',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: joins && !widget.unnamed
                        ? FontWeight.w600
                        : FontWeight.normal,
                    color: joins && !widget.unnamed
                        ? AppTheme.warningColor
                        : Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: name == current
              ? null
              : () {
                  if (_formKey.currentState!.validate()) {
                    Navigator.pop(context, name);
                  }
                },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
