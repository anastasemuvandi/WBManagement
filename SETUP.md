# TimberB Management — Setup Guide

## Prerequisites
- Flutter SDK 3.19+ installed and in your PATH
- Android Studio or Xcode (for building to device/emulator)

## First-time setup

```bash
# 1. From the project root, scaffold the Flutter platform files:
flutter create . --project-name timberb_management --org com.timberbmanagement --platforms android,ios

# 2. Install all dependencies:
flutter pub get

# 3. Run on a connected device or emulator:
flutter run
```

> The `flutter create .` command generates `android/`, `ios/`, `test/`, and other required
> platform files. It will NOT overwrite the `lib/` folder or `pubspec.yaml` that already exist.

## Project structure

```
lib/
├── main.dart                       # Entry point — MultiProvider setup
├── app.dart                        # MaterialApp + theme
├── core/
│   ├── constants.dart              # App-wide constants (currency = RWF, categories)
│   ├── database/
│   │   └── database_helper.dart    # SQLite singleton — all tables & queries
│   ├── models/                     # 10 plain Dart data models
│   │   ├── product.dart
│   │   ├── sale.dart
│   │   ├── sale_item.dart
│   │   ├── stock_entry.dart
│   │   ├── expense.dart
│   │   ├── receivable.dart
│   │   ├── receivable_payment.dart
│   │   ├── payable.dart
│   │   ├── payable_payment.dart
│   │   └── asset.dart
│   ├── providers/                  # 7 ChangeNotifier state providers
│   │   ├── product_provider.dart
│   │   ├── sale_provider.dart
│   │   ├── expense_provider.dart
│   │   ├── receivable_provider.dart
│   │   ├── payable_provider.dart
│   │   ├── asset_provider.dart
│   │   └── dashboard_provider.dart
│   └── utils/
│       ├── formatters.dart         # RWF currency, date formatting
│       ├── csv_exporter.dart       # CSV export + share_plus
│       ├── pdf_generator.dart      # PDF invoice generation
│       └── forecasting.dart        # On-device forecasting engine
└── ui/
    ├── theme/app_theme.dart        # Earth/wood color scheme
    ├── widgets/                    # Reusable UI components
    └── screens/
        ├── main_screen.dart        # Bottom NavigationBar shell (5 tabs)
        ├── dashboard/              # Dashboard + quick actions
        ├── sales/                  # Sale list, create sale, sale detail + PDF
        ├── inventory/              # Stock view, product list, restock
        ├── finance/                # Expenses, Receivables, Payables
        ├── expenses/               # Expense add/edit form
        ├── reports/                # Monthly reports (fl_chart) + forecasting
        └── settings/               # Settings, CSV export, assets register
```

## Key features

| Feature | Location |
|---|---|
| New sale (product picker → qty → auto-total) | Sales tab → "New Sale" FAB |
| Record restock | Stock tab → Restock FAB or per-product |
| Debt tracking | Finance tab → Receivables / Payables |
| Record debt payment | Receivable/Payable detail screen |
| Generate PDF invoice | Sale detail screen → Print button |
| Monthly reports + charts | Reports tab |
| Forecasting (MA / regression / seasonal) | Reports tab → Forecast button |
| Asset register + depreciation | Dashboard → Settings → Asset Register |
| CSV export | Dashboard → Settings → Export Data |
| Low stock alerts | Shown on Dashboard and Stock tab |
| Business value projection | Forecasting screen |

## Customisation

- **Currency**: Change `kCurrencySymbol` in `lib/core/constants.dart`
- **Expense categories**: Edit `kExpenseCategories` in `lib/core/constants.dart`
- **Low stock default threshold**: Edit `kDefaultLowStockThreshold` in `lib/core/constants.dart`
- **App colors**: Edit `AppTheme` in `lib/ui/theme/app_theme.dart`

## Dependencies

| Package | Purpose |
|---|---|
| sqflite + path_provider | Local SQLite database |
| provider | State management |
| fl_chart | Sales/profit/forecast charts |
| pdf + printing | PDF invoice generation and printing |
| csv + share_plus | CSV export and file sharing |
| intl | Date/number formatting |
