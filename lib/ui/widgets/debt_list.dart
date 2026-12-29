import 'package:flutter/material.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';
import 'due_date.dart';
import 'section_header.dart';

/// A receivable or payable as [DebtList] shows it.
class DebtEntry {
  final int? id;
  final String name;
  // Several of these are not one person.
  final bool unnamed;
  final String? phone;
  // What it is for, before its date.
  final String detail;
  final DateTime date;
  final DateTime? dueDate;
  final int? daysLeft;
  final double original;
  final double paid;
  final double balance;
  final bool isPaid;
  final VoidCallback onTap;

  const DebtEntry({
    required this.id,
    required this.name,
    this.unnamed = false,
    required this.phone,
    required this.detail,
    required this.date,
    required this.dueDate,
    required this.daysLeft,
    required this.original,
    required this.paid,
    required this.balance,
    required this.isPaid,
    required this.onTap,
  });

  bool get isOverdue => (daysLeft ?? 0) < 0;

  // What counts of it: what is left, or once paid what it was.
  double get amount => isPaid ? original : balance;

  /// Red only for what is overdue.
  Color? get color => isPaid
      ? AppTheme.cashColor
      : isOverdue
          ? AppTheme.debtColor
          : null;
}

/// Debts, open and paid apart, in sections by kind. Each person is there once
/// in a section, the most pressing first.
class DebtList extends StatefulWidget {
  final List<({String label, double amount})> totals;
  // Below the totals.
  final Widget? header;
  final List<({String title, List<DebtEntry> entries})> sections;
  // Shown when nothing is open.
  final String nothingOpen;

  const DebtList({
    super.key,
    required this.totals,
    this.header,
    required this.sections,
    required this.nothingOpen,
  });

  @override
  State<DebtList> createState() => _DebtListState();
}

class _DebtListState extends State<DebtList> {
  final _searchCtrl = TextEditingController();
  bool _paid = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// The [entries] by person: open ones by their due date, those without one
  /// after them, paid ones latest first.
  List<List<DebtEntry>> _byPerson(List<DebtEntry> entries) {
    final sorted = [...entries]..sort((a, b) {
        final latest = b.date.compareTo(a.date);
        if (_paid) return latest;
        final (dueA, dueB) = (a.dueDate, b.dueDate);
        if (dueA == null && dueB == null) return latest;
        if (dueA == null) return 1;
        if (dueB == null) return -1;
        final due = dueA.compareTo(dueB);
        return due != 0 ? due : latest;
      });
    final people = <String, List<DebtEntry>>{};
    for (final e in sorted) {
      final name = e.name.trim().toUpperCase();
      (people[e.unnamed ? '$name ${e.id}' : name] ??= []).add(e);
    }
    return people.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final all = [for (final s in widget.sections) ...s.entries];
    final openCount = all.where((e) => !e.isPaid).length;
    final query = _searchCtrl.text.trim().toLowerCase();
    final sections = [
      for (final s in widget.sections)
        (
          title: s.title,
          entries: s.entries
              .where((e) =>
                  e.isPaid == _paid &&
                  (e.name.toLowerCase().contains(query) ||
                      (e.phone ?? '').contains(query)))
              .toList()
        ),
    ].where((s) => s.entries.isNotEmpty).toList();

    return ListView(
      // Room to scroll clear of the button.
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final t in widget.totals)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.label,
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey.shade600)),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(formatCurrency(t.amount),
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.header != null) widget.header!,
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text('Open ($openCount)')),
            ButtonSegment(
                value: true, label: Text('Paid (${all.length - openCount})')),
          ],
          selected: {_paid},
          onSelectionChanged: (s) => setState(() => _paid = s.single),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search name or phone',
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Clear',
                    onPressed: () => setState(() => _searchCtrl.clear()),
                  ),
          ),
        ),
        if (sections.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              query.isNotEmpty
                  ? 'Nobody found here by that name'
                  : _paid
                      ? 'Nothing paid yet'
                      : widget.nothingOpen,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
        for (final s in sections) ...[
          const SizedBox(height: 8),
          SectionHeader(
              title: '${s.title}  ·  '
                  '${formatCurrency(s.entries.fold(0, (sum, e) => sum + e.amount))}'),
          for (final person in _byPerson(s.entries))
            person.length == 1
                ? Card(child: _EntryTile(person.single))
                : _PersonCard(person,
                    key: ValueKey((s.title, _paid, person.first.name))),
        ],
      ],
    );
  }
}

/// Somebody with several entries, shown once opened.
class _PersonCard extends StatelessWidget {
  final List<DebtEntry> entries;

  const _PersonCard(this.entries, {super.key});

  @override
  Widget build(BuildContext context) {
    // The most pressing one stands for them all.
    final first = entries.first;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        title: Row(
          children: [
            Expanded(
              child: Text(first.name,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            Text(
                formatCurrency(
                    entries.fold(0, (sum, e) => sum + e.amount)),
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: first.color)),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${entries.length} entries',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            DueDateText(dueDate: first.dueDate, daysLeft: first.daysLeft),
          ],
        ),
        children: [
          for (final e in entries) ...[
            const Divider(height: 1),
            _EntryTile(e, inGroup: true),
          ],
        ],
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  final DebtEntry entry;
  // Under its person's name, so without repeating it.
  final bool inGroup;

  const _EntryTile(this.entry, {this.inGroup = false});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    return InkWell(
      onTap: e.onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!inGroup)
                        Text(e.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        '${e.detail}  ·  ${formatDate(e.date)}',
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade600),
                      ),
                      DueDateText(dueDate: e.dueDate, daysLeft: e.daysLeft),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  formatCurrency(e.amount),
                  style:
                      TextStyle(fontWeight: FontWeight.bold, color: e.color),
                ),
              ],
            ),
            if (e.paid > 0 && !e.isPaid) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: e.original > 0
                    ? (e.paid / e.original).clamp(0.0, 1.0)
                    : 0,
                backgroundColor: Colors.grey.shade200,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(AppTheme.cashColor),
              ),
              const SizedBox(height: 4),
              Text(
                'Paid ${formatCurrency(e.paid)} of '
                '${formatCurrency(e.original)}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
