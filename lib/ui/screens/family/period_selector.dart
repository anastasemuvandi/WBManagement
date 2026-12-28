import 'package:flutter/material.dart';
import 'family_style.dart';

/// [custom] is a user-chosen start/end date range.
enum Period { day, week, month, year, custom }

class PeriodSelector extends StatelessWidget {
  final Period selected;
  final ValueChanged<Period> onChanged;
  final List<Period> options;

  const PeriodSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.options = const [Period.day, Period.week, Period.month],
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: kPrimaryLight,
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((p) {
          final active = p == selected;
          return GestureDetector(
            onTap: () => onChanged(p),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: active ? kPrimary : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                p.name[0].toUpperCase() + p.name.substring(1),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: active ? Colors.white : kTextSecondary,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Asks for a start and end date (2020 → today). Returns the range with
/// times stripped, or null if cancelled.
Future<DateTimeRange?> pickReportRange(
    BuildContext context, DateTimeRange initial) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final picked = await showDateRangePicker(
    context: context,
    firstDate: DateTime(2020),
    lastDate: today,
    initialDateRange: DateTimeRange(
      start: initial.start.isAfter(today) ? today : initial.start,
      end: initial.end.isAfter(today) ? today : initial.end,
    ),
    helpText: 'Select start and end date',
    saveText: 'Apply',
    builder: (ctx, child) => Theme(
      data: Theme.of(ctx).copyWith(
        colorScheme: Theme.of(ctx).colorScheme.copyWith(primary: kPrimary),
      ),
      child: child!,
    ),
  );
  if (picked == null) return null;
  return DateTimeRange(
    start: DateTime(picked.start.year, picked.start.month, picked.start.day),
    end: DateTime(picked.end.year, picked.end.month, picked.end.day),
  );
}

/// Default range for a first-time custom pick: this month up to today.
DateTimeRange thisMonthToDate() {
  final now = DateTime.now();
  return DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month, now.day));
}
