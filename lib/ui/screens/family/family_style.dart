import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';

export '../../../core/utils/formatters.dart'
    show
        formatCurrency,
        formatDate,
        formatAmountInput,
        parseAmount,
        ThousandsSeparatorInputFormatter;

const kPrimary = AppTheme.primaryColor;
const kPrimaryLight = Color(0xFFEFEBE9);
const kAccent = AppTheme.accentColor;
const kSuccess = AppTheme.successColor;
const kWarning = AppTheme.warningColor;
const kDanger = AppTheme.errorColor;
const kSurface = Colors.white;
const kTextPrimary = Color(0xFF212529);
const kTextSecondary = Color(0xFF868E96);
const kDivider = Color(0xFFE9ECEF);

const List<Color> _categoryColors = [
  Color(0xFF4C6EF5),
  Color(0xFF7950F2),
  Color(0xFF1098AD),
  Color(0xFFE8590C),
  Color(0xFF2F9E44),
  Color(0xFFE64980),
  Color(0xFF868E96),
  Color(0xFFF59F00),
  Color(0xFF0CA678),
  Color(0xFFF03E3E),
];

/// The colour of the category at [index] of the list of categories.
Color categoryColor(int index) =>
    _categoryColors[index % _categoryColors.length];

String formatDateShort(DateTime d) => DateFormat('d MMM').format(d);

String formatFullMonth(DateTime d) => DateFormat('MMMM yyyy').format(d);

String monthKey(DateTime d) => DateFormat('yyyy-MM').format(d);

String dayLabel(DateTime d) => DateFormat('EEE').format(d);
