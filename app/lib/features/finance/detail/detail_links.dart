import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';

/// A PayPal payment funded by a charge of the bank (A55-16, A55-17): the
/// entry Collegamenti of its E1.
@immutable
class PaypalFunding {
  const new({required this.text, required this.chargeId});

  /// "Pagato con PayPal · addebitato su Banca Uno il 9 dic", or "Pagato
  /// con PayPal · 45,00 € dal saldo · 30,00 € da Banca Uno".
  final String text;

  /// The movement of the charge, when the cache has it: a tap opens it.
  final String? chargeId;
}

/// The transfer not deleted that funds the payment [transactionId], if
/// any.
CachedTransfer? fundingTransferOf(
  FinanceSnapshot snapshot,
  String transactionId,
) => snapshot.transfers.values
    .where(
      (transfer) =>
          transfer.deletedAt == null &&
          transfer.fundedTransactionId == transactionId,
    )
    .firstOrNull;

/// How the payment [transactionId] was paid, when a charge funds it.
PaypalFunding? paypalFundingOf(FinanceSnapshot snapshot, String transactionId) {
  final transfer = fundingTransferOf(snapshot, transactionId);
  if (transfer == null) return null;
  final account = accountName(snapshot.accounts, transfer.fromAccountId);
  final charge = snapshot.transactions[transfer.outTransactionId];
  final payment = snapshot.transactions[transactionId];
  final bank = account ?? 'la banca';
  if (charge != null &&
      payment != null &&
      charge.amountCents.abs() < payment.amountCents.abs()) {
    final balance = payment.amountCents.abs() - charge.amountCents.abs();
    return PaypalFunding(
      text:
          'Pagato con PayPal · ${Money(balance).format()} dal saldo · '
          '${Money(charge.amountCents.abs()).format()} da $bank',
      chargeId: charge.id,
    );
  }
  return PaypalFunding(
    text: charge == null
        ? 'Pagato con PayPal · addebitato su $bank'
        : 'Pagato con PayPal · addebitato su $bank il '
              '${shortDayText(charge.movementDate)}',
    chargeId: charge?.id,
  );
}

/// "Piano in 3 rate · Abbigliamento Esempio".
String planLinkText(CachedPlan plan) =>
    'Piano in ${plan.installmentsCount} rate · ${plan.merchant}';

/// What an instalment says about its plan (E6.2): nothing, it could not
/// take the classification of the plan, or it is classified otherwise.
enum InstalmentNote { none, notTaken, different }

/// The note of the instalment [line], with its [shares], of [plan].
InstalmentNote instalmentNote(
  FinanceSnapshot snapshot,
  CachedPlan plan,
  CachedLine line,
  List<CachedShare> shares,
) {
  if (plan.categoryId == null) return InstalmentNote.none;
  if (line.kind == null) return InstalmentNote.notTaken;
  if (line.categoryId != plan.categoryId) return InstalmentNote.different;
  final planWeights = snapshot.planShares[plan.id] ?? const {};
  final lineWeights = {
    for (final share in shares) share.memberId: share.weight,
  };
  return sameProportions(planWeights, lineWeights)
      ? InstalmentNote.none
      : InstalmentNote.different;
}
