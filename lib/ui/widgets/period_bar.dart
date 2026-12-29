import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/report_period.dart';
import '../theme/app_theme.dart';

String periodKindLabel(PeriodKind kind) => switch (kind) {
      PeriodKind.daily => 'Daily',
      PeriodKind.weekly => 'Weekly',
      PeriodKind.monthly => 'Monthly',
      PeriodKind.yearly => 'Yearly',
    };

/// The dates under a period's heading, where the heading alone does not say
/// them.
String? periodSubLabel(PeriodKind kind, DateTime anchor) {
  if (kind != PeriodKind.weekly) return null;
  final monday = weekStart(anchor);
  final sunday = DateTime(monday.year, monday.month, monday.day + 6);
  return '${weekSpanLabel(monday)} ${sunday.year}';
}

/// Lets the user choose a period of [kind], up to the one going on now, and
/// returns a day inside it.
Future<DateTime?> pickPeriod(
    BuildContext context, PeriodKind kind, DateTime anchor) {
  final now = DateTime.now();
  Future<DateTime?> sheet(Widget child) => showModalBottomSheet<DateTime>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => child,
      );
  return switch (kind) {
    PeriodKind.daily => showDatePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(now.year, now.month, now.day),
        initialDate: anchor.isAfter(now) ? now : anchor,
        helpText: 'Choose a day',
      ),
    PeriodKind.weekly => sheet(_WeekPicker(selected: weekStart(anchor))),
    PeriodKind.monthly => sheet(_MonthPicker(selected: anchor)),
    PeriodKind.yearly => sheet(SizedBox(
        height: 320,
        child: YearPicker(
          firstDate: DateTime(2000),
          lastDate: now,
          selectedDate: anchor.isAfter(now) ? now : anchor,
          onChanged: (year) => Navigator.pop(context, year),
        ),
      )),
  };
}

/// The period bar under an app bar's title: chips for the length of the
/// period, or days of one's own, and arrows to step through periods.
class PeriodBar extends StatelessWidget implements PreferredSizeWidget {
  final PeriodSelection selection;
  final ValueChanged<PeriodSelection> onChanged;
  // Whether all dates can be chosen too.
  final bool withAll;

  const PeriodBar({
    super.key,
    required this.selection,
    required this.onChanged,
    this.withAll = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(104);

  void _show(DateTime anchor) =>
      onChanged(PeriodSelection(selection.kind!, anchor));

  void _shift(int steps) =>
      _show(shiftPeriod(selection.kind!, selection.anchor, steps));

  Future<void> _pick(BuildContext context) async {
    final picked = await pickPeriod(context, selection.kind!, selection.anchor);
    if (picked == null || !context.mounted) return;
    _show(picked);
  }

  Future<void> _pickCustomRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: selection.customDays ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month, now.day),
          ),
      helpText: 'Choose a period',
      saveText: 'Apply',
    );
    if (picked == null || !context.mounted) return;
    onChanged(PeriodSelection.custom(picked));
  }

  /// Opens the chooser for the period on show, where there is one.
  VoidCallback? _onLabelTap(BuildContext context) => switch (selection.kind) {
        PeriodKind.daily || PeriodKind.weekly => () => _pick(context),
        null when !selection.isAll => () => _pickCustomRange(context),
        _ => null,
      };

  String get _customLabel {
    final c = selection.customDays;
    if (c == null) return 'Custom';
    if (DateUtils.isSameDay(c.start, c.end)) return formatDate(c.start);
    return '${formatDate(c.start)} – ${formatDate(c.end)}';
  }

  @override
  Widget build(BuildContext context) {
    final kind = selection.kind;
    final now = DateTime.now();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final k in PeriodKind.values) ...[
                  PeriodChip(
                    label: periodKindLabel(k),
                    selected: kind == k,
                    onTap: () => onChanged(PeriodSelection.current(k)),
                  ),
                  const SizedBox(width: 8),
                ],
                if (withAll) ...[
                  PeriodChip(
                    label: 'All',
                    selected: selection.isAll,
                    onTap: () => onChanged(PeriodSelection.all()),
                  ),
                  const SizedBox(width: 8),
                ],
                PeriodChip(
                  label: _customLabel,
                  icon: Icons.date_range,
                  selected: kind == null && !selection.isAll,
                  onTap: () => _pickCustomRange(context),
                ),
              ],
            ),
          ),
        ),
        PeriodNavigator(
          label: kind == null
              ? (selection.isAll ? 'All dates' : _customLabel)
              : periodLabel(kind, selection.anchor, now),
          subLabel: kind == null ? null : periodSubLabel(kind, selection.anchor),
          onTap: _onLabelTap(context),
          onPrevious: kind == null ? null : () => _shift(-1),
          onNext: kind == null || isCurrentOrLater(kind, selection.anchor, now)
              ? null
              : () => _shift(1),
        ),
      ],
    );
  }
}

/// Previous and next arrows around the period on show; tapping the heading
/// opens a chooser when [onTap] is given.
class PeriodNavigator extends StatelessWidget {
  final String label;
  final String? subLabel;
  final VoidCallback? onTap;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final Color color;

  const PeriodNavigator({
    super.key,
    required this.label,
    this.subLabel,
    this.onTap,
    this.onPrevious,
    this.onNext,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final arrows = onPrevious != null || onNext != null;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          if (arrows)
            IconButton(
              tooltip: 'Previous',
              icon: const Icon(Icons.chevron_left),
              color: color,
              disabledColor: color.withAlpha(61),
              onPressed: onPrevious,
            )
          else
            const SizedBox(width: 48),
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.arrow_drop_down, color: color, size: 20),
                      ],
                    ],
                  ),
                  if (subLabel != null)
                    Text(
                      subLabel!,
                      style:
                          TextStyle(color: color.withAlpha(179), fontSize: 11),
                    ),
                ],
              ),
            ),
          ),
          if (arrows)
            IconButton(
              tooltip: 'Next',
              icon: const Icon(Icons.chevron_right),
              color: color,
              disabledColor: color.withAlpha(61),
              onPressed: onNext,
            )
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// Lists the weeks of a month, which can be stepped through, and returns
/// the Monday of the one chosen.
class _WeekPicker extends StatefulWidget {
  final DateTime selected;

  const _WeekPicker({required this.selected});

  @override
  State<_WeekPicker> createState() => _WeekPickerState();
}

class _WeekPickerState extends State<_WeekPicker> {
  late DateTime _month = weekMonth(widget.selected);
  static final _monthFmt = DateFormat('MMMM yyyy');

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final thisWeek = weekStart(now);
    final lastMonth = weekMonth(now);
    final weeks = weeksOfMonth(_month);
    final atLast = !DateTime(_month.year, _month.month).isBefore(lastMonth);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                    () => _month = DateTime(_month.year, _month.month - 1)),
              ),
              Expanded(
                child: Text(
                  _monthFmt.format(_month),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                icon: const Icon(Icons.chevron_right),
                onPressed: atLast
                    ? null
                    : () => setState(
                        () => _month = DateTime(_month.year, _month.month + 1)),
              ),
            ],
          ),
          for (var i = 0; i < weeks.length; i++)
            ListTile(
              enabled: !weeks[i].isAfter(thisWeek),
              selected: weeks[i] == widget.selected,
              leading: CircleAvatar(
                radius: 14,
                child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
              ),
              title: Text('Week ${i + 1}'),
              subtitle: Text(weekSpanLabel(weeks[i])),
              trailing: weeks[i] == thisWeek ? const Text('This week') : null,
              onTap: () => Navigator.pop(context, weeks[i]),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Lists the months of a year, which can be stepped through, and returns
/// the first day of the one chosen.
class _MonthPicker extends StatefulWidget {
  final DateTime selected;

  const _MonthPicker({required this.selected});

  @override
  State<_MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends State<_MonthPicker> {
  late int _year = widget.selected.year;
  static final _monthFmt = DateFormat('MMM');

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous year',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => _year--),
                ),
                Expanded(
                  child: Text(
                    '$_year',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Next year',
                  icon: const Icon(Icons.chevron_right),
                  onPressed:
                      _year >= now.year ? null : () => setState(() => _year++),
                ),
              ],
            ),
            for (var row = 0; row < 4; row++)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var m = row * 3 + 1; m <= row * 3 + 3; m++)
                    _month(context, DateTime(_year, m), now),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _month(BuildContext context, DateTime month, DateTime now) {
    final selected = month.year == widget.selected.year &&
        month.month == widget.selected.month;
    return SizedBox(
      width: 96,
      child: ChoiceChip(
        label: SizedBox(
          width: double.infinity,
          child: Text(_monthFmt.format(month), textAlign: TextAlign.center),
        ),
        showCheckmark: false,
        selected: selected,
        onSelected: month.isAfter(now)
            ? null
            : (_) => Navigator.pop(context, month),
      ),
    );
  }
}

/// A choice of period length, for a dark background.
class PeriodChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const PeriodChip({
    super.key,
    required this.label,
    this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? Colors.white : Colors.white54,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon,
                  size: 14,
                  color: selected ? AppTheme.primaryColor : Colors.white),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? AppTheme.primaryColor : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
