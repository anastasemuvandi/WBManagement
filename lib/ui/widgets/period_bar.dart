import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/report_period.dart';
import '../theme/app_theme.dart';

/// The period bar under an app bar's title: chips for the length of the
/// period, or days of one's own, and arrows to step through periods.
class PeriodBar extends StatelessWidget implements PreferredSizeWidget {
  final PeriodSelection selection;
  final ValueChanged<PeriodSelection> onChanged;

  const PeriodBar({
    super.key,
    required this.selection,
    required this.onChanged,
  });

  @override
  Size get preferredSize => const Size.fromHeight(104);

  void _show(DateTime anchor) =>
      onChanged(PeriodSelection(selection.kind!, anchor));

  void _shift(int steps) =>
      _show(shiftPeriod(selection.kind!, selection.anchor, steps));

  Future<void> _pickDay(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDate: selection.anchor.isAfter(now) ? now : selection.anchor,
      helpText: 'Choose a day',
    );
    if (picked == null || !context.mounted) return;
    _show(picked);
  }

  Future<void> _pickWeek(BuildContext context) async {
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (_) => _WeekPicker(selected: weekStart(selection.anchor)),
    );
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
        PeriodKind.daily => () => _pickDay(context),
        PeriodKind.weekly => () => _pickWeek(context),
        null => () => _pickCustomRange(context),
        _ => null,
      };

  String get _customLabel {
    final c = selection.customDays;
    if (c == null) return 'Custom';
    if (DateUtils.isSameDay(c.start, c.end)) return formatDate(c.start);
    return '${formatDate(c.start)} – ${formatDate(c.end)}';
  }

  /// The dates under the heading, where the heading alone does not say them.
  String? get _subLabel {
    if (selection.kind != PeriodKind.weekly) return null;
    final monday = weekStart(selection.anchor);
    final sunday = DateTime(monday.year, monday.month, monday.day + 6);
    return '${weekSpanLabel(monday)} ${sunday.year}';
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
                for (final (k, label) in const [
                  (PeriodKind.daily, 'Daily'),
                  (PeriodKind.weekly, 'Weekly'),
                  (PeriodKind.monthly, 'Monthly'),
                  (PeriodKind.yearly, 'Yearly'),
                ]) ...[
                  _PeriodChip(
                    label: label,
                    selected: kind == k,
                    onTap: () => onChanged(PeriodSelection.current(k)),
                  ),
                  const SizedBox(width: 8),
                ],
                _PeriodChip(
                  label: _customLabel,
                  icon: Icons.date_range,
                  selected: kind == null,
                  onTap: () => _pickCustomRange(context),
                ),
              ],
            ),
          ),
        ),
        _PeriodNavigator(
          label: kind == null
              ? _customLabel
              : periodLabel(kind, selection.anchor, now),
          subLabel: _subLabel,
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
class _PeriodNavigator extends StatelessWidget {
  final String label;
  final String? subLabel;
  final VoidCallback? onTap;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _PeriodNavigator({
    required this.label,
    this.subLabel,
    this.onTap,
    this.onPrevious,
    this.onNext,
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
              color: Colors.white,
              disabledColor: Colors.white24,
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
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_drop_down,
                            color: Colors.white, size: 20),
                      ],
                    ],
                  ),
                  if (subLabel != null)
                    Text(
                      subLabel!,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                ],
              ),
            ),
          ),
          if (arrows)
            IconButton(
              tooltip: 'Next',
              icon: const Icon(Icons.chevron_right),
              color: Colors.white,
              disabledColor: Colors.white24,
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

class _PeriodChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _PeriodChip({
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
