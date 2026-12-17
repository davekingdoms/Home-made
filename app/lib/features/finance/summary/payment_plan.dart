import 'package:flutter/foundation.dart';

/// A payment of the plan: [payerId] pays [cents] to [payeeId].
@immutable
class PlannedPayment {
  const new({
    required this.payerId,
    required this.payeeId,
    required this.cents,
  });

  final String payerId;
  final String payeeId;

  /// Always positive.
  final int cents;

  @override
  bool operator ==(Object other) =>
      other is PlannedPayment &&
      other.payerId == payerId &&
      other.payeeId == payeeId &&
      other.cents == cents;

  @override
  int get hashCode => Object.hash(payerId, payeeId, cents);

  @override
  String toString() => 'PlannedPayment($payerId → $payeeId, $cents)';
}

/// The plan of the payments of [balances], the net balances by member
/// (positive: credit), as `member_balances()` gives them
/// (`docs/spec/riepilogo-saldi.md`, section 0): who owes the most pays who
/// is owed the most, until everybody is even. At most N−1 payments, since
/// each one evens at least one member.
///
/// Equal amounts are taken in the order of the member ids, so that every
/// member computes the same plan.
List<PlannedPayment> paymentPlan(Map<String, int> balances) {
  final debts = <String, int>{};
  final credits = <String, int>{};
  for (final MapEntry(key: id, value: cents) in balances.entries) {
    if (cents < 0) debts[id] = -cents;
    if (cents > 0) credits[id] = cents;
  }
  String largest(Map<String, int> amounts) {
    String? found;
    for (final MapEntry(key: id, value: cents) in amounts.entries) {
      final best = found == null ? null : amounts[found]!;
      if (best == null ||
          cents > best ||
          (cents == best && id.compareTo(found!) < 0)) {
        found = id;
      }
    }
    return found!;
  }

  final plan = <PlannedPayment>[];
  // A sum that is not zero (it never is, by the test of the server) leaves
  // a rest on one side only.
  while (debts.isNotEmpty && credits.isNotEmpty) {
    final payer = largest(debts);
    final payee = largest(credits);
    final debt = debts[payer]!;
    final credit = credits[payee]!;
    final cents = debt < credit ? debt : credit;
    plan.add(PlannedPayment(payerId: payer, payeeId: payee, cents: cents));
    if (debt == cents) {
      debts.remove(payer);
    } else {
      debts[payer] = debt - cents;
    }
    if (credit == cents) {
      credits.remove(payee);
    } else {
      credits[payee] = credit - cents;
    }
  }
  return plan;
}
