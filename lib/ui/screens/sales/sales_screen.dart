import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/database/database_helper.dart' show failureText;
import '../../../core/providers/cash_account_provider.dart';
import '../../../core/providers/sale_provider.dart';
import '../../../core/providers/product_provider.dart';
import '../../../core/providers/dashboard_provider.dart';
import '../../../core/providers/receivable_provider.dart';
import '../../../core/models/sale.dart';
import '../../../core/models/sale_entry.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/report_period.dart';
import '../../widgets/empty_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/closed_year.dart';
import '../../widgets/due_date.dart';
import '../../widgets/period_bar.dart';
import '../../widgets/profit.dart';
import '../../widgets/sale_status.dart';
import '../../widgets/section_header.dart';
import '../security/pin_check.dart';
import 'create_sale_screen.dart';
import 'sale_detail_screen.dart';

enum _Filter { all, paid, owed }

/// The sales of a period, or those a search finds on any date, by day, by
/// month or by customer.
class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final _searchCtrl = TextEditingController();
  // Null follows the month going on, also when a new one starts.
  PeriodSelection? _chosen;
  _Filter _filter = _Filter.all;
  bool _byCustomer = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _select(PeriodSelection s) => setState(() => _chosen =
      s.kind == PeriodKind.monthly &&
              isCurrentOrLater(PeriodKind.monthly, s.anchor, DateTime.now())
          ? null
          : s);

  /// Long periods go by month, others by day.
  static bool _goesByMonth(PeriodSelection s) =>
      s.kind == PeriodKind.yearly ||
      s.kind == null && s.range.duration.inDays > 92;

  @override
  Widget build(BuildContext context) {
    final selection =
        _chosen ?? PeriodSelection.current(PeriodKind.monthly);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sales'),
        actions: [
          TextButton.icon(
            onPressed: () => setState(() => _byCustomer = !_byCustomer),
            icon: Icon(
                _byCustomer
                    ? Icons.calendar_month_outlined
                    : Icons.people_outline,
                color: Colors.white,
                size: 18),
            label: Text(_byCustomer ? 'By date' : 'By customer',
                style: const TextStyle(color: Colors.white)),
          ),
        ],
        bottom: PeriodBar(
            selection: selection, onChanged: _select, withAll: true),
      ),
      body: Consumer2<SaleProvider, ReceivableProvider>(
        builder: (context, provider, receivables, _) {
          if (provider.sales.isEmpty) {
            return provider.loading
                ? const Center(child: CircularProgressIndicator())
                : EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No sales yet',
                    subtitle: 'Tap + to record your first sale',
                    actionLabel: 'New Sale',
                    onAction: () => _openCreate(context),
                  );
          }
          return RefreshIndicator(
            onRefresh: () =>
                Future.wait([provider.load(), receivables.load()]),
            child: _list(context, provider, receivables, selection),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'sales_fab',
        onPressed: () => _openCreate(context),
        icon: const Icon(Icons.add),
        label: const Text('New Sale'),
      ),
    );
  }

  Widget _list(BuildContext context, SaleProvider provider,
      ReceivableProvider receivables, PeriodSelection selection) {
    final debts = {
      for (final r in receivables.receivables)
        if (r.saleId != null) r.saleId!: r,
    };
    final query = _searchCtrl.text.trim();
    final searching = query.isNotEmpty;
    final range = selection.range;
    final found = [
      for (final s in provider.sales)
        if (searching ||
            !s.date.isBefore(range.start) && s.date.isBefore(range.end))
          SaleEntry(s, items: provider.itemsOf(s.id), debt: debts[s.id]),
    ].where((e) => !searching || e.matches(query)).toList();
    final paid = found.where((e) => e.isSettled).toList();
    final owed = found.where((e) => !e.isSettled).toList();
    final shown = switch (_filter) {
      _Filter.all => found,
      _Filter.paid => paid,
      _Filter.owed => owed,
    };
    final all = SaleGroup('', shown);
    final showProfit = provider.showProfits;
    final byMonth = searching || _goesByMonth(selection);

    // Built one by one as they come into view, however many there are.
    final rows = <Widget Function()>[
      () => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, amount) in [
                ('Sold', all.total),
                ('Received', all.received),
                ('Still owed', all.owed),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Total(label, amount),
                  ),
                ),
            ],
          ),
      () => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: showProfit && shown.isNotEmpty
                      ? ProfitText(all.profit, fontSize: 14, gross: true)
                      : const SizedBox(),
                ),
                const SizedBox(width: 8),
                const ProfitButton(),
              ],
            ),
          ),
      () => Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Filter>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4)),
                segments: [
                  for (final (value, label, count) in [
                    (_Filter.all, 'All', found.length),
                    (_Filter.paid, 'Paid', paid.length),
                    (_Filter.owed, 'Still owed', owed.length),
                  ])
                    ButtonSegment(
                      value: value,
                      label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('$label ($count)')),
                    ),
                ],
                selected: {_filter},
                onSelectionChanged: (s) =>
                    setState(() => _filter = s.single),
              ),
            ),
          ),
      () => TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Name, phone or product',
              helperText: searching ? 'Searching all dates' : null,
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              suffixIcon: searching
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Clear',
                      onPressed: () => setState(() => _searchCtrl.clear()),
                    )
                  : null,
            ),
          ),
      if (shown.isEmpty)
        () => Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                switch (_filter) {
                  _ when found.isEmpty && searching => 'No sale found',
                  _Filter.owed => 'Nothing is owed here',
                  _Filter.paid when found.isNotEmpty =>
                    'No paid sales here',
                  _ => 'No sales in this period',
                },
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600),
              ),
            )
      else if (_byCustomer) ...[
        () => const SizedBox(height: 12),
        for (final g in salesByCustomer(shown))
          () => _CustomerCard(
                g,
                // Stays open while scrolled out of view.
                key: PageStorageKey(g.title),
                showProfit: showProfit,
                tile: (e) => _tile(context, e,
                    showCustomer: false, showProfit: showProfit),
              ),
      ] else
        for (final g
            in salesByDate(shown, DateTime.now(), monthly: byMonth)) ...[
          () => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: SectionHeader(
                          title:
                              '${g.title}  ·  ${formatCurrency(g.total)}'),
                    ),
                    if (showProfit && g.profit != null) ...[
                      const SizedBox(width: 8),
                      ProfitText(g.profit),
                    ],
                  ],
                ),
              ),
          for (final e in g.entries)
            () => Card(child: _tile(context, e,
                    showDate: byMonth, showProfit: showProfit)),
        ],
    ];
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      // Room to scroll clear of the button.
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i](),
    );
  }

  Widget _tile(BuildContext context, SaleEntry entry,
          {bool showCustomer = true,
          bool showDate = true,
          required bool showProfit}) =>
      _SaleTile(
        entry: entry,
        showCustomer: showCustomer,
        showDate: showDate,
        showProfit: showProfit,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SaleDetailScreen(saleId: entry.sale.id!),
          ),
        ),
        onEdit: () => openSaleEditor(context, entry.sale),
        onDelete: () => _deleteSale(context, entry.sale),
      );

  void _openCreate(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CreateSaleScreen()),
    ).then((_) => context.read<DashboardProvider>().load());
  }

  Future<void> _deleteSale(BuildContext context, Sale sale) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: 'Delete Sale',
      message:
          'Delete this sale? Stock will be restored'
          '${sale.paidAmount > 0 ? ', its payments taken back out of their accounts' : ''}'
          '${sale.isDebt ? ' and the debt record removed' : ''}.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    if (!await confirmClosedYear(context, [sale.date]) || !context.mounted) {
      return;
    }
    if (!await confirmPin(context, 'To delete this sale') ||
        !context.mounted) {
      return;
    }

    final sales = context.read<SaleProvider>();
    final ok = await sales.deleteSale(sale.id!);
    if (ok && context.mounted) {
      context.read<ProductProvider>().load();
      context.read<CashAccountProvider>().load();
      context.read<ReceivableProvider>().load();
      context.read<DashboardProvider>().load();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sale deleted')),
      );
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failureText(sales.error, 'Could not delete the sale')),
      ));
    }
  }
}

class _Total extends StatelessWidget {
  final String label;
  final double amount;

  const _Total(this.label, this.amount);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(formatCurrency(amount),
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.bold)),
          ),
        ],
      );
}

/// What a customer bought and still owes; opened, each of their sales.
class _CustomerCard extends StatelessWidget {
  final SaleGroup group;
  final bool showProfit;
  final Widget Function(SaleEntry) tile;

  const _CustomerCard(this.group,
      {super.key, required this.showProfit, required this.tile});

  @override
  Widget build(BuildContext context) {
    final count = group.entries.length;
    final overdue = group.entries.where((e) => e.isOverdue).firstOrNull;
    final owing = group.entries.where((e) => !e.isSettled).firstOrNull;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        title: Row(
          children: [
            Expanded(
              child: Text(group.title,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            Text(formatCurrency(group.total),
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.bold)),
          ],
        ),
        subtitle: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(count == 1 ? '1 sale' : '$count sales',
                      style: TextStyle(
                          fontSize: 12, color: Colors.grey.shade600)),
                  if (showProfit && group.profit != null)
                    ProfitText(group.profit),
                ],
              ),
            ),
            if (owing != null)
              Text('Owes ${formatCurrency(group.owed)}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: saleStatusColor(overdue ?? owing)))
            else if (group.entries.any((e) => e.isDebtPaid))
              const _DebtPaid(),
          ],
        ),
        children: [
          for (final e in group.entries) ...[
            const Divider(height: 1),
            tile(e),
          ],
        ],
      ),
    );
  }
}

/// Says a debt was paid in full, set apart from sales paid at once.
class _DebtPaid extends StatelessWidget {
  const _DebtPaid();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.cashColor,
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, size: 13, color: Colors.white),
            SizedBox(width: 4),
            Text(
              'Debt fully paid',
              style: TextStyle(
                fontSize: 11,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
}

class _SaleTile extends StatelessWidget {
  final SaleEntry entry;
  final bool showCustomer;
  final bool showDate;
  final bool showProfit;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _SaleTile({
    required this.entry,
    required this.showCustomer,
    required this.showDate,
    required this.showProfit,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final sale = entry.sale;
    final color = saleStatusColor(entry);
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    final heading = showCustomer ? entry.customer : formatDate(sale.date);
    final details = [
      if (showCustomer && showDate) formatDate(sale.date),
      if (sale.paymentMethodsLabel.isNotEmpty) sale.paymentMethodsLabel,
    ].join('  ·  ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 0, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(heading,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 8),
                      Text(formatCurrency(sale.totalAmount),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                  if (entry.items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(entry.products,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13)),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(child: Text(details, style: grey)),
                      if (!entry.isDebtPaid) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            saleStatusLabel(entry),
                            style: TextStyle(
                              fontSize: 11,
                              color: color,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (entry.isDebtPaid)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: _DebtPaid(),
                    ),
                  if (showProfit)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: ProfitText(entry.profit),
                    ),
                  DueDateText(
                      dueDate: entry.debt?.dueDate,
                      daysLeft: entry.debt?.daysLeft),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'view', child: Text('View Details')),
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
              onSelected: (v) {
                if (v == 'view') onTap();
                if (v == 'edit') onEdit();
                if (v == 'delete') onDelete();
              },
            ),
          ],
        ),
      ),
    );
  }
}
