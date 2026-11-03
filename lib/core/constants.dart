const String kCurrencySymbol = 'RWF';
const String kCurrencyCode = 'RWF';
const String kAppName = 'WB Management';
const String kDbName = 'wb_management.db';
const int kDbVersion = 4;

const List<String> kExpenseCategories = [
  'Rent',
  'Electricity',
  'Wages',
  'Transport',
  'Fuel',
  'Maintenance',
  'Supplies',
  'Taxes',
  'Insurance',
  'Other',
];

const List<String> kExpenseTypes = ['operating', 'capital', 'other'];

const List<String> kAssetCategories = [
  'Vehicle',
  'Machinery',
  'Tools',
  'Equipment',
  'Furniture',
  'Premises',
  'Other',
];

const List<String> kAssetStatuses = ['active', 'sold', 'disposed'];

const List<String> kPaymentTypes = ['cash', 'debt'];

const List<String> kDebtStatuses = ['open', 'partial', 'paid'];

const int kDefaultLowStockThreshold = 10;

const List<String> kReceivableCategories = [
  'sale',
  'advance_supplier',
  'loan',
  'investment',
];

const List<String> kCashAccountTypes = ['momo', 'bank', 'cash'];
