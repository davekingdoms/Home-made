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
