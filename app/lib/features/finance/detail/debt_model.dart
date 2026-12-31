import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';

/// What the own member owes to a person outside the household who paid an
/// expense for them (`docs/spec/debiti.md`): the whole movement.
@immutable
class OwedDebt {
  const new({
    required this.debt,
    required this.transaction,
    required this.line,
    required this.name,
    required this.residual,
    this.repaidOn,
  });

  final CachedDebt debt;
  final CachedTransaction transaction;

  /// The first line of the movement: its title.
  final CachedLine line;

  /// The person, from the own address book.
  final String name;

  /// What is left to give back, in cents.
  final int residual;

  /// The date of the last repayment, `YYYY-MM-DD`.
  final String? repaidOn;

  int get totalCents => transaction.amountCents.abs();

  int get repaidCents => totalCents - residual;

  bool get open => residual > 0;

  String get date => transaction.movementDate;

  int daysOn(DateTime today) => daysSince(date, today);
}

/// The name of the person [contactId] of the own address book.
String contactName(FinanceSnapshot snapshot, String contactId) =>
    snapshot.contacts[contactId]?.name ?? 'Persona';

/// What was given back of the debt [debtId].
List<CachedDebtRepayment> debtRepaymentsOf(
  FinanceSnapshot snapshot,
  String debtId,
) => [
  for (final one in snapshot.debtRepayments)
    if (one.debtId == debtId) one,
];

/// The repayment the line [lineId] is, if any.
CachedDebtRepayment? debtRepaymentOf(FinanceSnapshot snapshot, String lineId) =>
    snapshot.debtRepayments.where((one) => one.lineId == lineId).firstOrNull;

/// The own debts, open and closed, the most recent first.
List<OwedDebt> owedDebts(FinanceSnapshot? snapshot) {
  if (snapshot == null || snapshot.debts.isEmpty) return const [];
  final byId = {for (final line in snapshot.lines) line.id: line};
  final firstLines = <String, CachedLine>{};
  for (final line in snapshot.lines) {
    if (line.deletedAt != null ||
        !snapshot.debts.containsKey(line.transactionId)) {
      continue;
    }
    final first = firstLines[line.transactionId];
    if (first == null || line.position < first.position) {
      firstLines[line.transactionId] = line;
    }
  }
  final owed = <OwedDebt>[];
  for (final debt in snapshot.debts.values) {
    final transaction = snapshot.transactions[debt.transactionId];
    final line = firstLines[debt.transactionId];
    if (transaction == null || line == null) continue;
    final repayments = debtRepaymentsOf(snapshot, debt.id);
    final dates = [
      for (final one in repayments) ?byId[one.lineId]?.movementDate,
    ]..sort();
    owed.add(
      OwedDebt(
        debt: debt,
        transaction: transaction,
        line: line,
        name: contactName(snapshot, debt.contactId),
        residual: math.max(
          0,
          repayments.fold(
            transaction.amountCents.abs(),
            (left, one) => left - one.amountCents,
          ),
        ),
        repaidOn: dates.lastOrNull,
      ),
    );
  }
  return owed..sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate != 0 ? byDate : a.debt.id.compareTo(b.debt.id);
  });
}

/// The own debts still open, the most recent first.
List<OwedDebt> openDebts(FinanceSnapshot? snapshot) => [
  for (final owed in owedDebts(snapshot))
    if (owed.open) owed,
];

/// The debt that the movement [transactionId] is, if any.
OwedDebt? debtOf(FinanceSnapshot snapshot, String transactionId) =>
    snapshot.debts.containsKey(transactionId)
    ? owedDebts(snapshot)
          .where((owed) => owed.debt.transactionId == transactionId)
          .firstOrNull
    : null;

/// The title of the expense of [owed].
String debtTitle(FinanceSnapshot snapshot, OwedDebt owed) =>
    rowTitle(owed.line, snapshot);

/// "Devi 15,00 € di 40,00 €", or "Devi 40,00 €" with nothing given back.
String oweText(OwedDebt owed) {
  final left = 'Devi ${Money(owed.residual).format()}';
  return owed.residual == owed.totalCents
      ? left
      : '$left di ${Money(owed.totalCents).format()}';
}

/// The own outflows that can give back [owed] (C3): of an own account, in
/// euro, not linked and not an instalment, to classify or an expense, from
/// the date of the expense on; the most recent first. An order, not a
/// suggestion.
List<CachedLine> repaymentCandidates(FinanceSnapshot snapshot, OwedDebt owed) =>
    [
      for (final line in snapshot.lines)
        if (canRepay(snapshot, line) &&
            line.movementDate.compareTo(owed.date) >= 0)
          line,
    ]..sort((a, b) {
      final byDate = b.movementDate.compareTo(a.movementDate);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

/// Whether [line] can be linked to a debt as `link_repayment` wants it, less
/// what only the server knows.
bool canRepay(FinanceSnapshot snapshot, CachedLine line) {
  final transaction = snapshot.transactions[line.transactionId];
  return line.deletedAt == null &&
      line.paidByMemberId == snapshot.memberId &&
      line.amountCents < 0 &&
      (line.kind == null || line.kind == 'expense') &&
      line.installmentPlanId == null &&
      transaction?.accountId != null &&
      transaction?.currency == Money.euro &&
      !snapshot.queued.contains(line.transactionId);
}

/// The settlement with a person that made [line], or the offset
/// it is a side of.
CachedPersonSettlement? personSettlementOf(
  FinanceSnapshot snapshot,
  CachedLine line,
) {
  final id =
      snapshot.settlementOfLine[line.id] ??
      snapshot.offsets
          .where(
            (one) =>
                one.refundTransactionId == line.transactionId ||
                one.repaymentTransactionId == line.transactionId,
          )
          .firstOrNull
          ?.settlementId;
  return snapshot.personSettlements[id];
}

/// A settlement with a person as C3 shows it: the day, what the two sides
/// set against each other and what a movement paid.
@immutable
class SettledWithPerson {
  const new({
    required this.id,
    required this.date,
    required this.offsetCents,
    required this.paidCents,
    this.transactionId,
  });

  final String id;

  /// `YYYY-MM-DD`.
  final String date;
  final int offsetCents;

  /// Positive when the person paid the difference.
  final int paidCents;

  /// The movement that paid it.
  final String? transactionId;
}

/// The settlements with [contactId], the most recent first.
List<SettledWithPerson> settledWith(
  FinanceSnapshot snapshot,
  String contactId,
) {
  final lines = {for (final line in snapshot.lines) line.id: line};
  final settled = <SettledWithPerson>[];
  for (final one in snapshot.personSettlements.values) {
    if (one.contactId != contactId) continue;
    final offsets = [
      for (final offset in snapshot.offsets)
        if (offset.settlementId == one.id)
          ?snapshot.transactions[offset.refundTransactionId],
    ];
    final paid = [
      for (final MapEntry(:key, :value) in snapshot.settlementOfLine.entries)
        if (value == one.id) ?lines[key],
    ];
    // Its movements are gone: nothing to show, nor to undo.
    if (offsets.isEmpty && paid.isEmpty) continue;
    settled.add(
      SettledWithPerson(
        id: one.id,
        date: offsets.firstOrNull?.movementDate ?? paid.first.movementDate,
        offsetCents: offsets.fold(0, (sum, side) => sum + side.amountCents),
        paidCents: paid.fold(0, (sum, line) => sum + line.amountCents),
        transactionId: paid.firstOrNull?.transactionId,
      ),
    );
  }
  return settled..sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });
}

/// An item to settle with a person: an advance or a debt, with what is left.
typedef SettleItem = ({String id, int residual});

/// How "Pareggia" closes the items chosen.
@immutable
class SettlePlan {
  const new({
    required this.advances,
    required this.debts,
    required this.offsetCents,
    required this.paidCents,
    required this.restCents,
  });

  /// How much of each advance and of each debt is closed, in cents.
  final Map<String, int> advances;
  final Map<String, int> debts;

  /// What the two sides set against each other.
  final int offsetCents;

  /// What the movement pays, and what it has over: positive.
  final int paidCents;
  final int restCents;

  /// The arguments `advances` and `debts` of `settle_person`.
  Map<String, Object?> toJson() => {
    'advances': [
      for (final MapEntry(:key, :value) in advances.entries)
        {'id': key, 'amount_cents': value},
    ],
    'debts': [
      for (final MapEntry(:key, :value) in debts.entries)
        {'id': key, 'amount_cents': value},
    ],
  };
}

/// How [advances] (what the person owes) and [debts] (what the own member
/// owes) are settled with a movement of [movementCents], signed, or without
/// one (zero); null when they cannot be:
///   - without a movement the two sides close for the same amount;
///   - with one, it pays the difference, which must go in its direction;
///     less than the difference, the last items stay open for what is
///     missing; more, the rest is over.
SettlePlan? settlePlan({
  required List<SettleItem> advances,
  required List<SettleItem> debts,
  int movementCents = 0,
}) {
  int total(List<SettleItem> items) =>
      items.fold(0, (sum, item) => sum + item.residual);
  final toGet = total(advances);
  final toGive = total(debts);
  final movement = movementCents.abs();
  final int closedAdvances;
  final int closedDebts;
  var paid = 0;
  if (movementCents == 0) {
    closedAdvances = closedDebts = math.min(toGet, toGive);
    if (closedAdvances == 0) return null;
  } else {
    final difference = movementCents > 0 ? toGet - toGive : toGive - toGet;
    if (difference <= 0) return null;
    paid = math.min(difference, movement);
    closedAdvances = movementCents > 0 ? toGive + paid : toGet;
    closedDebts = movementCents > 0 ? toGive : toGet + paid;
  }
  return SettlePlan(
    advances: _upTo(advances, closedAdvances),
    debts: _upTo(debts, closedDebts),
    offsetCents: math.min(closedAdvances, closedDebts),
    paidCents: paid,
    restCents: movement - paid,
  );
}

/// [items] closed in their order up to [cents]: the last ones less, or not.
Map<String, int> _upTo(List<SettleItem> items, int cents) {
  final closed = <String, int>{};
  var left = cents;
  for (final item in items) {
    final part = math.min(left, item.residual);
    if (part == 0) break;
    closed[item.id] = part;
    left -= part;
  }
  return closed;
}
