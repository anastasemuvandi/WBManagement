import 'package:flutter/material.dart';
import '../../core/models/sale_entry.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';

/// How a sale stands now: paid at once, owed, or owed and since repaid.
String saleStatusLabel(SaleEntry e) => !e.isSettled
    ? 'Owes ${formatCurrency(e.owed)}'
    : e.sale.debtAmount > 0
        ? 'Debt cleared'
        : 'Paid';

/// Red only once overdue.
Color saleStatusColor(SaleEntry e) => e.isSettled
    ? AppTheme.cashColor
    : e.isOverdue
        ? AppTheme.debtColor
        : const Color(0xFFE65100);
