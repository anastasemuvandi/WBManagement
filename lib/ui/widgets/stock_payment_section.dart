import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import '../../core/models/cash_account.dart';
import '../../core/models/receivable.dart';
import '../../core/utils/formatters.dart';
import '../theme/app_theme.dart';
import 'account_picker.dart';
import 'amount_field.dart';

/// How a stock purchase is being paid, as typed into a [StockPaymentSection].
/// The screen owns it and disposes it.
class StockPayment {
  // How much of the advance to use; empty means all it can cover.
  final advanceCtrl = TextEditingController();
  final momoCtrl = TextEditingController();
  final bankCtrl = TextEditingController();
  // Account chosen per method, for methods with more than one account.
  final accountIds = <String, int>{};
  // The supplier advance paying first, if any.
  int? advanceId;
  // Off when nothing comes out of the accounts.
  bool fromAccounts = true;

  void dispose() {
    advanceCtrl.dispose();
    momoCtrl.dispose();
    bankCtrl.dispose();
  }

  static double _amount(TextEditingController c) =>
      double.tryParse(c.text) ?? 0;

  double get momo => fromAccounts ? _amount(momoCtrl) : 0;
  double get bank => fromAccounts ? _amount(bankCtrl) : 0;

  Receivable? advanceIn(List<Receivable> advances) =>
      advances.firstWhereOrNull((r) => r.id == advanceId);

  /// The most [advance] can cover of [total]: all of it, or what is left of
  /// the advance.
  static double maxFromAdvance(Receivable? advance, double total) =>
      advance == null
          ? 0
          : advance.balance < total
              ? advance.balance
              : total;

  /// The amount typed to take from the advance, or null to take the most it
  /// can cover.
  double? get typedAdvance =>
      advanceCtrl.text.trim().isEmpty ? null : _amount(advanceCtrl);

  /// What is taken from [advance] towards [total].
  double fromAdvance(Receivable? advance, double total) => advance == null
      ? 0
      : typedAdvance ?? maxFromAdvance(advance, total);

  /// Why the typed advance amount cannot be used, or null when it can.
  String? advanceError(Receivable? advance, double total) {
    if (advance == null) return null;
    final max = maxFromAdvance(advance, total);
    return fromAdvance(advance, total) > max + 0.005
        ? 'At most ${formatCurrency(max)} from this advance'
        : null;
  }

  /// Whatever the advance, MoMo and bank do not cover is paid in cash.
  /// Negative when they cover more than [total].
  double cash(Receivable? advance, double total) => fromAccounts
      ? total - fromAdvance(advance, total) - momo - bank
      : 0;
}

/// An optional supplier advance first, then what is left by MoMo and bank,
/// with cash as the rest. With [allowNoAccount], a switch can leave the
/// accounts out.
class StockPaymentSection extends StatelessWidget {
  final double total;
  final StockPayment payment;
  final List<Receivable> advances;
  final List<CashAccount> accounts;
  final bool allowNoAccount;
  // Called whenever anything in the section changes.
  final VoidCallback onChanged;

  const StockPaymentSection({
    super.key,
    required this.total,
    required this.payment,
    required this.advances,
    required this.accounts,
    this.allowNoAccount = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final advance = payment.advanceIn(advances);
    final fromAdvance = payment.fromAdvance(advance, total);
    final toPay = total - fromAdvance;
    final cash = payment.cash(advance, total);
    final momo = payment.momo;
    final bank = payment.bank;
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);

    /// Warns when a part is more than its account holds; it is still allowed,
    /// since not every movement of money may have been recorded.
    Widget balanceHint(String type, double part) {
      final options = accounts.where((a) => a.type == type).toList();
      final account = options.firstWhereOrNull(
              (a) => a.id == payment.accountIds[type]) ??
          options.firstOrNull;
      final balance = account?.balance ?? 0;
      if (part <= balance + 0.005) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          account == null
              ? 'No ${type == 'cash' ? 'cash' : type == 'momo' ? 'MoMo' : 'bank'} account yet'
              : 'More than ${account.name} holds (${formatCurrency(balance)})',
          style: const TextStyle(fontSize: 11, color: AppTheme.debtColor),
        ),
      );
    }

    Widget picker(String type) => AccountPicker(
          type: type,
          accounts: accounts,
          selectedId: payment.accountIds[type],
          onChanged: (id) {
            payment.accountIds[type] = id;
            onChanged();
          },
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PAYMENT',
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
              letterSpacing: 0.5),
        ),
        const SizedBox(height: 8),
        if (advances.isNotEmpty) ...[
          DropdownButtonFormField<int?>(
            initialValue: payment.advanceId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Paid from supplier advance',
              prefixIcon: Icon(Icons.handshake_outlined),
            ),
            items: [
              const DropdownMenuItem(
                  value: null, child: Text('No, not from an advance')),
              for (final a in advances)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(
                    '${a.debtorName}  ·  ${formatCurrency(a.balance)} available',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) {
              payment.advanceId = id;
              payment.advanceCtrl.clear();
              onChanged();
            },
          ),
          if (advance != null) ...[
            const SizedBox(height: 12),
            // Lower it to pay part of the cost from the accounts instead.
            AmountField(
              controller: payment.advanceCtrl,
              label: 'From advance',
              hint: '${formatCurrency(StockPayment.maxFromAdvance(advance, total))}'
                  ' (all it can cover)',
              validator: (_) => payment.advanceError(advance, total),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              onChanged: (_) => onChanged(),
            ),
          ],
          if (advance != null)
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 6),
              child: Text(
                toPay <= 0.005
                    ? 'The advance covers all of it, leaving '
                        '${formatCurrency(advance.balance - fromAdvance)} of it.'
                    : 'The advance covers ${formatCurrency(fromAdvance)}, '
                        'leaving ${formatCurrency(advance.balance - fromAdvance)} '
                        'of it. ${formatCurrency(toPay)} is left to pay from '
                        'the accounts.',
                style: grey,
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (allowNoAccount && toPay > 0.005)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Paid from an account'),
            subtitle: Text(
              payment.fromAccounts
                  ? 'Split across Cash, MoMo and Bank'
                  : 'No account, e.g. stock already on hand',
              style: const TextStyle(fontSize: 12),
            ),
            value: payment.fromAccounts,
            onChanged: (v) {
              payment.fromAccounts = v;
              onChanged();
            },
          ),
        if (toPay > 0.005 && payment.fromAccounts) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AmountField(
                      controller: payment.momoCtrl,
                      label: 'MoMo',
                      onChanged: (_) => onChanged(),
                    ),
                    if (momo > 0) ...[
                      picker('momo'),
                      balanceHint('momo', momo),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AmountField(
                      controller: payment.bankCtrl,
                      label: 'Bank',
                      onChanged: (_) => onChanged(),
                    ),
                    if (bank > 0) ...[
                      picker('bank'),
                      balanceHint('bank', bank),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            color: (cash < 0 ? AppTheme.debtColor : AppTheme.cashColor)
                .withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.payments_outlined,
                          size: 18,
                          color: cash < 0
                              ? AppTheme.debtColor
                              : AppTheme.cashColor),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Cash (the rest)',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Text(
                        formatCurrency(cash),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: cash < 0
                              ? AppTheme.debtColor
                              : AppTheme.cashColor,
                        ),
                      ),
                    ],
                  ),
                  if (cash < -0.005)
                    const Text(
                      'MoMo and bank are more than is left to pay',
                      style:
                          TextStyle(fontSize: 11, color: AppTheme.debtColor),
                    ),
                  if (cash > 0.005) ...[
                    picker('cash'),
                    balanceHint('cash', cash),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
