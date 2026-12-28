import 'package:flutter/material.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

/// Chooses the day a debt made on [from] should be paid by, or none.
class DueDateField extends StatelessWidget {
  final DateTime? value;
  final DateTime from;
  final ValueChanged<DateTime?> onChanged;

  const DueDateField({
    super.key,
    required this.value,
    required this.from,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    var first = DateUtils.dateOnly(from);
    if (value != null && value!.isBefore(first)) first = value!;
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(now.year + 20),
      initialDate: value ?? (first.isAfter(now) ? first : now),
      helpText: 'Due date',
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final due = value;
    return InkWell(
      onTap: () => _pick(context),
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        isEmpty: due == null,
        decoration: InputDecoration(
          labelText: 'Due date (optional)',
          prefixIcon: const Icon(Icons.event_outlined),
          isDense: true,
          suffixIcon: due == null
              ? null
              : IconButton(
                  tooltip: 'No due date',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: due == null ? null : Text(formatDate(due)),
      ),
    );
  }
}

/// How an unpaid debt stands against its due date; nothing without one.
class DueDateText extends StatelessWidget {
  final DateTime? dueDate;
  // Null when there is nothing left to pay.
  final int? daysLeft;

  const DueDateText({super.key, required this.dueDate, required this.daysLeft});

  @override
  Widget build(BuildContext context) {
    final days = daysLeft;
    if (dueDate == null || days == null) return const SizedBox.shrink();
    return Text(
      '${dueLabel(dueDate!)}  ·  ${formatDate(dueDate!)}',
      style: TextStyle(
        fontSize: 11,
        fontWeight: days <= 3 ? FontWeight.w600 : null,
        color: days < 0
            ? AppTheme.debtColor
            : days <= 3
                ? AppTheme.lowStockColor
                : Colors.grey.shade600,
      ),
    );
  }
}
