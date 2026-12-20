import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart'
    show formatShortDate;

/// The expenses a settlement between [payerId] and [payeeId] can refer to
/// (it6-8, `docs/spec/schema.md`, 10): lines of kind expense paid by one of
/// the two, with a share of the other; the most recent first, at most
/// [limit].
List<CachedLine> expenseCandidates(
  FinanceSnapshot snapshot,
  String payerId,
  String payeeId, {
  int limit = 40,
}) {
  final found = [
    for (final line in snapshot.lines)
      if (line.kind == 'expense' &&
          (line.paidByMemberId == payerId || line.paidByMemberId == payeeId) &&
          (snapshot.shares[line.id] ?? const <CachedShare>[]).any(
            (share) =>
                share.memberId ==
                (line.paidByMemberId == payerId ? payeeId : payerId),
          ))
        line,
  ]..sort((a, b) => b.movementDate.compareTo(a.movementDate));
  return found.take(limit).toList();
}

/// How many days before a settlement its proposed expense can be (it6-9b).
const proposalWindowDays = 60;

/// The expenses to propose for a settlement of [cents] from [payerId] to
/// [payeeId] on [settledOn] (it6-9b, `docs/spec/riepilogo-saldi.md`, C5):
/// paid by [payeeId], with the share of [payerId] equal to [cents], from
/// [proposalWindowDays] days before [settledOn] to that day, and not the
/// expense of another settlement than [settlementId]; the most recent
/// first. Only a suggestion: who confirms it is the member.
List<CachedLine> proposedExpenses(
  FinanceSnapshot snapshot, {
  required String payerId,
  required String payeeId,
  required int cents,
  required DateTime settledOn,
  String? settlementId,
}) {
  if (cents <= 0) return const [];
  final last = DateTime(settledOn.year, settledOn.month, settledOn.day);
  final first = DateTime(last.year, last.month, last.day - proposalWindowDays);
  final taken = {
    for (final settlement in snapshot.settlements.values)
      if (settlement.id != settlementId && settlement.expenseLineId != null)
        settlement.expenseLineId,
  };
  final found = [
    for (final line in snapshot.lines)
      if (line.kind == 'expense' &&
          line.paidByMemberId == payeeId &&
          !taken.contains(line.id) &&
          !DateTime.parse(line.movementDate).isBefore(first) &&
          !DateTime.parse(line.movementDate).isAfter(last) &&
          (snapshot.shares[line.id] ?? const <CachedShare>[]).any(
            (share) =>
                share.memberId == payerId && share.amountCents.abs() == cents,
          ))
        line,
  ]..sort((a, b) => b.movementDate.compareTo(a.movementDate));
  return found;
}

/// The expense line [id] in [snapshot], while it is visible and an
/// expense; null otherwise.
CachedLine? expenseLine(FinanceSnapshot? snapshot, String? id) {
  if (snapshot == null || id == null) return null;
  for (final line in snapshot.lines) {
    if (line.id == id) return line.kind == 'expense' ? line : null;
  }
  return null;
}

/// "5 dic · Negozio di prova · 30,00 €": an expense in the lists of C5.
String expenseLabel(CachedLine line) => [
  formatShortDate(DateTime.parse(line.movementDate)),
  ?line.counterparty,
  Money(line.amountCents.abs()).format(),
].join(' · ');

/// "per Negozio di prova": the expense of a settlement in the history.
String expenseShortText(CachedLine line) {
  final what =
      line.counterparty ?? formatShortDate(DateTime.parse(line.movementDate));
  return 'per $what';
}
