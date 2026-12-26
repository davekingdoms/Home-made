import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';

/// The own share of the expenses of some lines, with how many lines it
/// adds up: the total row of Transactions (`docs/spec/movimenti.md`, D1.7)
/// and, from iteration 6, the Summary (C1.6), with the same rules.
@immutable
class ExpenseTotal {
  const new({
    required this.cents,
    required this.wholeCents,
    required this.count,
  });

  /// What the own member spent, as a positive number of cents: a return
  /// (an expense with a positive amount) lowers it.
  final int cents;

  /// The whole of the same lines, whoever pays them.
  final int wholeCents;

  /// The lines summed.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is ExpenseTotal &&
      other.cents == cents &&
      other.wholeCents == wholeCents &&
      other.count == count;

  @override
  int get hashCode => Object.hash(cents, wholeCents, count);

  @override
  String toString() => 'ExpenseTotal($cents, $wholeCents, $count)';
}

/// The share of [memberId] in [lines] (shares by line id in [shares]) that
/// counts in the budget: lines of kind Spesa, not out of the budget, from
/// [startDate] (`YYYY-MM-DD`), with a share of the member. With one member
/// the share is the whole line.
ExpenseTotal expenseTotal(
  Iterable<CachedLine> lines,
  Map<String, List<CachedShare>> shares, {
  required String memberId,
  required String startDate,
}) {
  var cents = 0;
  var wholeCents = 0;
  var count = 0;
  for (final line in lines) {
    if (line.kind != 'expense' ||
        line.excludedFromBudget ||
        line.movementDate.compareTo(startDate) < 0) {
      continue;
    }
    final own = (shares[line.id] ?? const <CachedShare>[])
        .where((share) => share.memberId == memberId)
        .firstOrNull;
    if (own == null) continue;
    cents -= own.amountCents;
    wholeCents -= line.amountCents;
    count++;
  }
  return ExpenseTotal(cents: cents, wholeCents: wholeCents, count: count);
}
