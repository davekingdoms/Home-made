import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';

/// The advance of the line [lineId] still open or closed by its refunds;
/// null without one, or when it became an expense ("Trasforma in spesa").
CachedAdvance? advanceOf(FinanceSnapshot snapshot, String lineId) {
  final advance = snapshot.advances[lineId];
  return advance == null || advance.writtenOff ? null : advance;
}

/// The refund the line [lineId] is; null when it is none, or a refund
/// without an advance ("Spesa prima dell'inizio").
CachedRepayment? refundOf(FinanceSnapshot snapshot, String lineId) =>
    snapshot.repayments.where((refund) => refund.lineId == lineId).firstOrNull;

/// The refunds of the advance [advanceId].
List<CachedRepayment> refundsOf(FinanceSnapshot snapshot, String advanceId) => [
  for (final refund in snapshot.repayments)
    if (refund.advanceId == advanceId) refund,
];

/// What is left to get back of [advance], in cents.
int residualOf(FinanceSnapshot snapshot, CachedAdvance advance) =>
    advance.writtenOff
    ? 0
    : advance.expectedCents -
          refundsOf(
            snapshot,
            advance.id,
          ).fold(0, (sum, refund) => sum + refund.amountCents);

/// An advance a refund can be linked to (E5.3): its line and what is left.
@immutable
class OpenAdvance {
  const new({
    required this.advance,
    required this.line,
    required this.residual,
  });

  final CachedAdvance advance;
  final CachedLine line;
  final int residual;
}

/// The open advances the own member has a share of, or paid; the most
/// recent first. An order, not a suggestion.
List<OpenAdvance> openAdvances(FinanceSnapshot snapshot) {
  final me = snapshot.memberId;
  final open = <OpenAdvance>[];
  for (final line in snapshot.lines) {
    final advance = advanceOf(snapshot, line.id);
    if (advance == null || line.deletedAt != null) continue;
    final involved =
        line.paidByMemberId == me ||
        (snapshot.shares[line.id] ?? const []).any(
          (share) => share.memberId == me,
        );
    final residual = residualOf(snapshot, advance);
    if (!involved || residual <= 0) continue;
    open.add(OpenAdvance(advance: advance, line: line, residual: residual));
  }
  return open..sort((a, b) {
    final byDate = b.line.movementDate.compareTo(a.line.movementDate);
    return byDate != 0 ? byDate : a.line.id.compareTo(b.line.id);
  });
}

/// The title of the movement of [line], for the entries that name it.
String lineTitle(FinanceSnapshot snapshot, CachedLine line) =>
    line.counterparty ??
    snapshot.transactions[line.transactionId]?.description ??
    'Movimento';

/// Who a person will give the money back to (E4), in one block:
/// "Ti dovrà 40,00 €" and "Condiviso con Bruno" or "Solo a te"; without an
/// own share "Dovrà 40,00 € a Bruno".
({String owed, String? shared}) creditorsText(
  FinanceSnapshot snapshot,
  List<CachedShare> shares,
) {
  final me = snapshot.memberId;
  final mine = shares.where((share) => share.memberId == me).firstOrNull;
  final others = [
    for (final share in shares)
      if (share.memberId != me) memberName(snapshot, share.memberId),
  ];
  final names = others.length < 2
      ? others.join()
      : '${others.take(others.length - 1).join(', ')} e ${others.last}';
  if (mine == null) {
    final total = shares.fold(0, (sum, share) => sum + share.amountCents);
    return (
      owed: 'Dovrà ${Money(total).abs().format()} a $names',
      shared: null,
    );
  }
  return (
    owed: 'Ti dovrà ${Money(mine.amountCents).abs().format()}',
    shared: others.isEmpty ? 'Solo a te' : 'Condiviso con $names',
  );
}

/// The argument of `save_advance`: the line [lineId] at [version] with the
/// category, the shares and the tags of [state]; [advanceLineId] when the
/// line is split.
Map<String, Object?> advanceJson({
  required String lineId,
  required int version,
  required String contactId,
  required int expectedCents,
  required LineState state,
  String? advanceLineId,
}) => {
  'line_id': lineId,
  'version': version,
  'contact_id': contactId,
  'expected_cents': expectedCents,
  'advance_line_id': advanceLineId,
  'category_id': state.categoryId,
  'shares': state.shares.toJson(),
  'tag_ids': state.tagIds,
};

/// The text of a refusal of the functions of advances and refunds.
String advanceRefusal(String? key) => key == 'invalid_amount'
    ? "l'importo non va più bene per questa riga"
    : key == 'not_found'
    ? "il movimento non c'è più"
    : refusalText(key);
