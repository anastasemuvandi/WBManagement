const String kCurrencySymbol = 'RWF';
const String kCurrencyCode = 'RWF';
const String kAppName = 'TimberB Management';
const String kDbName = 'wb_management.db';
const int kDbVersion = 24;

/// The category of what moving money between accounts costs.
const String kTransferFeeCategory = 'Transfer Fees';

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
  kTransferFeeCategory,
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

/// The receivable category that takes money out of business saving.
const String kBusinessSavingCategory = 'business_saving';

const List<String> kReceivableCategories = [
  'sale',
  'advance_supplier',
  'loan',
  'investment',
  kBusinessSavingCategory,
];

/// Why the business owes a payable, with whether money usually comes in
/// with it (a loan does, goods bought on credit do not).
const Map<String, ({String label, bool bringsMoney})> kPayableReasons = {
  'goods_credit': (label: 'Goods bought on credit', bringsMoney: false),
  'loan': (label: 'Loan received', bringsMoney: true),
  'customer_advance': (label: 'Advance from a customer', bringsMoney: true),
  'service': (label: 'Unpaid service or bill', bringsMoney: false),
  'other': (label: 'Other', bringsMoney: false),
};

/// Why money was put into an account by hand. Debts have their own screens,
/// so they are not reasons here.
const Map<String, String> kTopUpReasons = {
  'owner_capital': 'Owner put in money',
  'saving_profit': 'Profit from business saving',
  'other_income': 'Other income (interest, refund...)',
  'correction': 'Balance correction',
  'other': 'Other',
};

/// Why money was taken out of an account by hand.
const Map<String, String> kTopDownReasons = {
  'owner_drawing': 'Owner took money out',
  'charges': 'Bank or MoMo charges',
  'correction': 'Balance correction',
  'other': 'Other',
};

/// Why stock was added by hand, outside a restock. Bought stock goes
/// through Restock, so it is not a reason here.
const Map<String, String> kStockIncreaseReasons = {
  'found': 'Found during a stock count',
  'received_free': 'Received free (gift, sample)',
  'correction': 'Stock count correction',
  'other': 'Other',
};

/// Why stock was taken out by hand, outside a sale.
const Map<String, String> kStockDecreaseReasons = {
  'damaged': 'Damaged or rotten',
  'lost': 'Lost or stolen',
  'own_use': 'Used by the business',
  'correction': 'Stock count correction',
  'other': 'Other',
};

const List<String> kCashAccountTypes = ['momo', 'bank', 'cash'];

/// The family expense category paid out of the school fees fund.
const String kSchoolCategory = 'School related';

/// The family expense categories there are from the start, in display order.
const List<String> kFamilyCategories = [
  'Hospital',
  'Pharmacy',
  'Clothes',
  'Fruits',
  'Vegetables',
  'Foods',
  'Drinks',
  'Transport',
  kSchoolCategory,
  'Utilities',
  'Help',
  'Other',
];
