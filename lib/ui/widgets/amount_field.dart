import 'package:flutter/material.dart';
import '../../core/utils/formatters.dart';
import '../../core/constants.dart';

class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool required;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;
  // Replaces the [required] check when given.
  final FormFieldValidator<String>? validator;
  final AutovalidateMode? autovalidateMode;

  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.required = false,
    this.onChanged,
    this.focusNode,
    this.validator,
    this.autovalidateMode,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        ThousandsSeparatorInputFormatter(),
      ],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint ?? '0',
        suffixText: kCurrencySymbol,
      ),
      autovalidateMode: autovalidateMode,
      validator: validator ??
          (required
          ? (v) {
              if (v == null || v.isEmpty) return 'Required';
              if (parseAmount(v) == null) return 'Invalid number';
              return null;
            }
          : null),
      onChanged: onChanged,
    );
  }
}
