import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/database/database_helper.dart' show Party;
import '../../core/utils/formatters.dart' show UpperCaseTextFormatter;

/// A name typed in or picked from [parties], the people and companies
/// already in the app, each shown with their phone, so the same one is not
/// typed twice. Says under the field whether the name is already known.
class PartyNameField extends StatelessWidget {
  final List<Party> parties;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  // Shown when the field is left empty.
  final String missingText;
  final IconData icon;
  final ValueChanged<Party> onSelected;
  final VoidCallback onChanged;
  // The line under a suggestion; its phone when not given.
  final String? Function(Party)? subtitle;

  const PartyNameField({
    super.key,
    required this.parties,
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.missingText,
    required this.onSelected,
    required this.onChanged,
    this.icon = Icons.person_outline,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final name = controller.text.trim().toLowerCase();
    final existing =
        name.isNotEmpty && parties.any((p) => p.name.toLowerCase() == name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Autocomplete<Party>(
          textEditingController: controller,
          focusNode: focusNode,
          displayStringForOption: (p) => p.name,
          optionsBuilder: (value) {
            final q = value.text.trim().toLowerCase();
            if (q.isEmpty) return parties;
            return parties.where((p) =>
                p.name.toLowerCase().contains(q) ||
                (p.phone ?? '').contains(q));
          },
          onSelected: onSelected,
          optionsViewBuilder: (ctx, select, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxHeight: 220, maxWidth: 280),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final p in options)
                      Builder(builder: (_) {
                        final sub = subtitle != null ? subtitle!(p) : p.phone;
                        return ListTile(
                          dense: true,
                          leading: Icon(icon),
                          title: Text(p.name),
                          subtitle: sub != null ? Text(sub) : null,
                          onTap: () => select(p),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ),
          fieldViewBuilder: (ctx, ctrl, focus, onSubmit) => TextFormField(
            controller: ctrl,
            focusNode: focus,
            autofocus: true,
            decoration: InputDecoration(
              labelText: label,
              suffixIcon: parties.isEmpty
                  ? null
                  : const Icon(Icons.arrow_drop_down),
            ),
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseTextFormatter()],
            onChanged: (_) => onChanged(),
            validator: (v) =>
                v == null || v.trim().isEmpty ? missingText : null,
          ),
        ),
        if (name.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Text(
              existing ? 'Existing name' : 'New name',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ),
      ],
    );
  }
}

/// Phone number field: digits, + and spaces.
class PhoneField extends StatelessWidget {
  final TextEditingController controller;

  const PhoneField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: TextInputType.phone,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
        ],
        decoration: const InputDecoration(
          labelText: 'Phone (optional)',
          prefixIcon: Icon(Icons.phone_outlined),
        ),
      );
}
