import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../../core/providers/reserve_provider.dart';
import '../../core/utils/closing_report.dart';
import 'confirmation_dialog.dart';

/// Asks before changing what is dated in a closed business year. Returns
/// whether to go on; true without asking when none of [dates] is.
Future<bool> confirmClosedYear(
    BuildContext context, List<DateTime> dates) async {
  final ledger = context.read<ReserveProvider?>()?.ledger;
  final year = dates.map((d) => ledger?.closedYearOf(d)).nonNulls.firstOrNull;
  if (year == null) return true;
  return showConfirmationDialog(
    context,
    title: 'This year is closed',
    message: 'This belongs to the business year ${yearLabel(year)}, which is '
        'closed. Its closing report stays as it is, and any difference in '
        'profit or spending goes to the reserve.',
    confirmLabel: 'Continue',
  );
}
