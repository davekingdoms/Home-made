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
    line.shownName ??
    snapshot.transactions[line.transactionId]?.description ??
    'Movimento';

/// "Bruno", "Bruno e Carla", "Bruno, Carla e Dario".
String joinNames(List<String> names) => names.length < 2
    ? names.join()
    : '${names.take(names.length - 1).join(', ')} e ${names.last}';

/// An advance as the own member, one of its creditors, sees it in Saldi
/// (C2) and in C3.
@immutable
class OwedAdvance {
  const new({
    required this.advance,
    required this.line,
    required this.residual,
    required this.shareCents,
    required this.owedCents,
    required this.others,
    this.refundedOn,
  });

  final CachedAdvance advance;
  final CachedLine line;

  /// What is left of the whole advance.
  final int residual;

  /// The own part of the advance, and what is left of it.
  final int shareCents;
  final int owedCents;

  /// The names of the other creditors.
  final List<String> others;

  /// The date of the last refund, `YYYY-MM-DD`.
  final String? refundedOn;

  bool get open => !advance.writtenOff && residual > 0;

  /// "Condiviso con Bruno" or "Solo a te".
  String get sharedText =>
      others.isEmpty ? 'Solo a te' : 'Condiviso con ${joinNames(others)}';

  /// Days from the date of the expense to [today].
  int daysOn(DateTime today) => daysSince(line.movementDate, today);
}

/// Days from [date], `YYYY-MM-DD`, to [today].
int daysSince(String date, DateTime today) {
  final day = DateTime.parse(date);
  return DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
}

/// The advances, open and closed, the own member is a creditor of; the most
/// recent first.
List<OwedAdvance> owedAdvances(FinanceSnapshot? snapshot) {
  if (snapshot == null || snapshot.advances.isEmpty) return const [];
  final me = snapshot.memberId;
  int own(String lineId) => (snapshot.shares[lineId] ?? const <CachedShare>[])
      .where((share) => share.memberId == me)
      .fold(0, (sum, share) => sum + share.amountCents.abs());
  final lines = {for (final line in snapshot.lines) line.id: line};
  final owed = <OwedAdvance>[];
  for (final advance in snapshot.advances.values) {
    final line = lines[advance.lineId];
    if (line == null || line.deletedAt != null) continue;
    final share = own(line.id);
    if (share == 0) continue;
    final refunds = refundsOf(snapshot, advance.id);
    final residual = residualOf(snapshot, advance);
    final back = refunds.fold(0, (sum, refund) => sum + own(refund.lineId));
    final dates = [
      for (final refund in refunds) ?lines[refund.lineId]?.movementDate,
    ]..sort();
    owed.add(
      OwedAdvance(
        advance: advance,
        line: line,
        residual: residual,
        shareCents: share,
        owedCents: residual == 0 || back > share ? 0 : share - back,
        others: [
          for (final other in snapshot.shares[line.id] ?? const <CachedShare>[])
            if (other.memberId != me) memberName(snapshot, other.memberId),
        ],
        refundedOn: dates.lastOrNull,
      ),
    );
  }
  return owed..sort((a, b) {
    final byDate = b.line.movementDate.compareTo(a.line.movementDate);
    return byDate != 0 ? byDate : a.line.id.compareTo(b.line.id);
  });
}

/// The name of the person of [advance]: the one of the own address book, or
/// the one copied when another member marked it.
String personName(FinanceSnapshot snapshot, CachedAdvance advance) =>
    snapshot.contacts[advance.contactId]?.name ?? advance.contactName;

/// "Ti deve 20,00 € di 40,00 €", or "Ti deve 40,00 €" with nothing back yet.
String owesText(OwedAdvance owed) {
  final left = 'Ti deve ${Money(owed.owedCents).format()}';
  return owed.owedCents == owed.shareCents
      ? left
      : '$left di ${Money(owed.shareCents).format()}';
}

/// "da 23 giorni", "da ieri", "da oggi".
String sinceText(int days) => days <= 0
    ? 'da oggi'
    : days == 1
    ? 'da ieri'
    : 'da $days giorni';

/// The own inflows that can be the refund of [owed] (C3): not linked, in
/// euro, to classify or an income, from the date of the expense on; the
/// most recent first. An order, not a suggestion.
List<CachedLine> refundCandidates(FinanceSnapshot snapshot, OwedAdvance owed) =>
    [
      for (final line in snapshot.lines)
        if (line.deletedAt == null &&
            line.paidByMemberId == snapshot.memberId &&
            line.amountCents > 0 &&
            (line.kind == null || line.kind == 'income') &&
            refundOf(snapshot, line.id) == null &&
            (snapshot.transactions[line.transactionId]?.currency ??
                    Money.euro) ==
                Money.euro &&
            line.movementDate.compareTo(owed.line.movementDate) >= 0)
          line,
    ]..sort((a, b) {
      final byDate = b.movementDate.compareTo(a.movementDate);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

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
  final names = joinNames(others);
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

/// The argument of `save_advance`: [line] at [version] with the category, the
/// shares, the tags and the 730 flag of [state]; [advanceLineId] when the line
/// is split. The flag is null when nobody touched it, so that the server keeps
/// the one it has, or takes the one of a new category.
Map<String, Object?> advanceJson({
  required CachedLine line,
  required int version,
  required String contactId,
  required int expectedCents,
  required LineState state,
  String? advanceLineId,
}) => {
  'line_id': line.id,
  'version': version,
  'contact_id': contactId,
  'expected_cents': expectedCents,
  'advance_line_id': advanceLineId,
  'category_id': state.categoryId,
  'shares': state.shares.toJson(),
  'tag_ids': state.tagIds,
  'deductible_730':
      state.categoryId == line.categoryId &&
          state.deductible730 == line.deductible730
      ? null
      : state.deductible730,
};

/// The text of a refusal of the functions of advances and refunds.
String advanceRefusal(String? key) => key == 'invalid_amount'
    ? "l'importo non va più bene per questa riga"
    : key == 'not_found'
    ? "il movimento non c'è più"
    : refusalText(key);
