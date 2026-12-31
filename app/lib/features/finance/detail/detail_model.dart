import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A line of the detail (E1), as the screens show it: the cache with the
/// operations waiting applied on top.
@immutable
class DetailLine {
  const new({
    required this.line,
    required this.shares,
    required this.tagIds,
    this.op,
    this.advance,
    this.refund,
    this.repayment,
    this.personSettlement,
    this.investment,
  });

  final CachedLine line;

  /// The shares shown, with the payer first.
  final List<CachedShare> shares;
  final List<String> tagIds;

  /// The operation of the line still on the device: waiting, sent or
  /// refused.
  final PendingOp? op;

  /// The advance of the line, not made an expense (E4).
  final CachedAdvance? advance;

  /// The refund of an advance the line is.
  final CachedRepayment? refund;

  /// The repayment of a debt the line is (`docs/spec/debiti.md`).
  final CachedDebtRepayment? repayment;

  /// The settlement with a person that linked the line ("Pareggia"): only
  /// undone whole.
  final CachedPersonSettlement? personSettlement;

  /// The operation of an own investment the line is linked to.
  final InvestmentOperation? investment;

  String get id => line.id;

  /// A line without a kind: to classify.
  bool get toClassify => line.kind == null;

  /// A line with a transfer, a settlement, an advance, a refund or an
  /// investment is not classified again: the link goes first (E1.4).
  bool get linked =>
      line.transferId != null ||
      line.settlementId != null ||
      advance != null ||
      refund != null ||
      repayment != null ||
      investment != null;

  /// The state shown, as the next operation starts from it.
  LineState? state(FinanceSnapshot snapshot) => stateFrom(line, shares, tagIds);
}

/// A transaction as E1 shows it (`docs/spec/dettaglio.md`, E1.2).
@immutable
class TransactionDetail {
  const new({
    required this.transactionId,
    required this.lines,
    required this.payerId,
    this.transaction,
  });

  final String transactionId;

  /// The own transaction; null for who is only involved, who never reads
  /// it.
  final CachedTransaction? transaction;

  /// The lines the own member sees, by position.
  final List<DetailLine> lines;

  final String payerId;

  bool get owner => transaction != null;

  bool get toClassify => lines.any((line) => line.toClassify);
}

/// The detail of [transactionId] in [snapshot] with [ops]; null when no
/// line of it is visible. The links with the [investments] show once they
/// are read.
TransactionDetail? detailOf(
  FinanceSnapshot snapshot,
  List<PendingOp> ops,
  String transactionId, {
  InvestmentsData? investments,
}) {
  final lines =
      [
        for (final line in snapshot.lines)
          if (line.transactionId == transactionId && line.deletedAt == null)
            line,
      ]..sort((a, b) {
        final byPosition = a.position.compareTo(b.position);
        return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
      });
  if (lines.isEmpty) return null;
  final transaction = snapshot.transactions[transactionId];
  final me = snapshot.memberId;
  // Who is only involved sees only the lines they pay or have a share of.
  final visible = transaction != null
      ? lines
      : [
          for (final line in lines)
            if (line.paidByMemberId == me ||
                (snapshot.shares[line.id] ?? const []).any(
                  (share) => share.memberId == me,
                ))
              line,
        ];
  if (visible.isEmpty) return null;
  PendingOp? opOf(String lineId) {
    PendingOp? found;
    for (final op in ops) {
      if (op.lineId != lineId || op.op != OpKind.classifyLine) continue;
      if (op.status == OpStatus.sent && found != null) continue;
      found = op;
    }
    return found;
  }

  return TransactionDetail(
    transactionId: transactionId,
    transaction: transaction,
    payerId: visible.first.paidByMemberId,
    lines: [
      for (final line in visible)
        DetailLine(
          line: line,
          shares: _payerFirst(
            snapshot,
            snapshot.shares[line.id] ?? const [],
            line.paidByMemberId,
          ),
          tagIds: snapshot.lineTags[line.id] ?? const [],
          op: opOf(line.id),
          advance: advanceOf(snapshot, line.id),
          refund: refundOf(snapshot, line.id),
          repayment: debtRepaymentOf(snapshot, line.id),
          personSettlement: personSettlementOf(snapshot, line),
          investment: investments?.operationOfLine(line.id),
        ),
    ],
  );
}

List<CachedShare> _payerFirst(
  FinanceSnapshot snapshot,
  List<CachedShare> shares,
  String payer,
) => [...shares]
  ..sort((a, b) {
    if ((a.memberId == payer) != (b.memberId == payer)) {
      return a.memberId == payer ? -1 : 1;
    }
    return joinedAtOf(
      snapshot,
      a.memberId,
    ).compareTo(joinedAtOf(snapshot, b.memberId));
  });

/// Whether the household has more than one member: only then the shares
/// show (E1.3).
bool manyMembers(FinanceSnapshot snapshot) =>
    snapshot.members.values.where((member) => member.active).length > 1;

/// The name of [memberId]: "Tu" for the own member, "Ex membro" for who
/// left.
String memberName(FinanceSnapshot snapshot, String memberId) {
  if (memberId == snapshot.memberId) return 'Tu';
  final member = snapshot.members[memberId];
  return member != null && member.active && member.displayName != null
      ? member.displayName!
      : formerMember;
}

/// The name whose initial the avatar of [memberId] shows: the real one,
/// also for the own member.
String avatarName(FinanceSnapshot snapshot, String memberId) {
  final member = snapshot.members[memberId];
  return member != null && member.active && member.displayName != null
      ? member.displayName!
      : formerMember;
}

/// The name of [memberId] inside a sentence: "te" for the own member.
String memberNameInText(FinanceSnapshot snapshot, String memberId) =>
    memberId == snapshot.memberId ? 'te' : memberName(snapshot, memberId);

/// "Mia", "Condivisa con Bruno", "Condivisa · 3 membri", "Per Bruno",
/// "Per 2 membri", "Per te" (E1.2): the result of the shares of a line paid
/// by [payer].
String sharingLabel(
  FinanceSnapshot snapshot,
  String payer,
  Iterable<String> holders,
) {
  final me = snapshot.memberId;
  final members = holders.toSet();
  if (members.isEmpty) return 'Scegli almeno un membro';
  if (members.length == 1 && members.single == payer) {
    return payer == me ? 'Mia' : 'Per ${memberName(snapshot, payer)}';
  }
  if (!members.contains(payer)) {
    if (members.length == 1) {
      return 'Per ${memberNameInText(snapshot, members.single)}';
    }
    return 'Per ${members.length} membri';
  }
  final others = members.difference({payer});
  if (members.length == 2) {
    final other = members.firstWhere((member) => member != me);
    return 'Condivisa con ${memberName(snapshot, other)}';
  }
  return 'Condivisa · ${others.length + 1} membri';
}

/// "Spesa", or "Spesa (reso o storno)" for an expense with a positive
/// amount.
String kindLabel(String kind, int amountCents) =>
    kind == 'expense' && amountCents > 0
    ? 'Spesa (reso o storno)'
    : kindNames[kind] ?? 'Movimento';

/// "Cibo › Spesa"; a macro alone by its name.
String? categoryLabel(FinanceSnapshot snapshot, String? categoryId) {
  final category = snapshot.categories[categoryId];
  if (category == null) return null;
  final parent = snapshot.categories[category.parentId];
  return parent == null ? category.name : '${parent.name} › ${category.name}';
}

/// The names of the tags, or "Nessuno".
String tagsLabel(FinanceSnapshot snapshot, List<String> tagIds) {
  final names = [for (final id in tagIds) ?snapshot.tags[id]?.name];
  return names.isEmpty ? 'Nessuno' : names.join(', ');
}

const _weekdays = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];

/// "ven 6 novembre 2026": the date of the expense in E1.
String longDate(DateTime date) =>
    '${_weekdays[date.weekday - 1]} ${date.day} ${italianMonth(date)} '
    '${date.year}';

/// "Contabilizzata il 9 nov", when the bank booked it another day.
String? bookingText(CachedTransaction transaction) {
  final booking = transaction.bookingDate;
  if (booking == null || booking == transaction.movementDate) return null;
  final date = DateTime.parse(booking);
  return 'Contabilizzata il ${date.day} '
      '${italianMonth(date).substring(0, 3)}';
}

/// "3 gen", "1° gen": a short date of the texts.
String shortDayText(String date) {
  final day = DateTime.parse(date);
  final number = day.day == 1 ? '1°' : '${day.day}';
  return '$number ${italianMonth(day).substring(0, 3)}';
}

/// "Pagamento PayPal del 28 nov a Negozio di prova, prima della data di
/// inizio": the payment of a charge, when the app does not have it because
/// it came before the start date (`docs/spec/dettaglio.md`, E1.2).
String? earlyPaymentText(CachedTransaction transaction) {
  final day = transaction.earlyPaymentOn;
  if (day == null) return null;
  final name = transaction.earlyPaymentName;
  return 'Pagamento PayPal del ${shortDayText(day)}'
      '${name == null ? '' : ' a $name'}, prima della data di inizio';
}

/// The name the bank gave to [transaction], when who paid wrote another one.
String? bankName(CachedTransaction transaction) =>
    transaction.source == 'bank' && transaction.customName != null
    ? transaction.counterparty
    : null;

/// "12,00 USD · cambio 0,92" for a movement in another currency.
String? exchangeText(CachedTransaction transaction) {
  final currency = transaction.originalCurrency;
  final cents = transaction.originalAmountCents;
  if (currency == null || cents == null || currency == Money.euro) {
    return null;
  }
  final amount = Money(cents, currency: currency).abs().format();
  final rate = transaction.exchangeRate;
  if (rate == null) return amount;
  var text = rate.contains('.') ? rate.replaceFirst(RegExp(r'0+$'), '') : rate;
  final dot = text.indexOf('.');
  if (dot < 0) {
    text = '$text.00';
  } else if (text.length - dot - 1 < 2) {
    text = text.padRight(dot + 3, '0');
  }
  return '$amount · cambio ${text.replaceFirst('.', ',')}';
}

/// The icon of the circle of E1: the arrows of a movement to classify, a
/// transfer, a settlement, an instalment, or the macro category.
IconData detailIcon(FinanceSnapshot snapshot, TransactionDetail detail) {
  final first = detail.lines.first.line;
  final amount = detail.transaction?.amountCents ?? first.amountCents;
  if (detail.toClassify) {
    return amount < 0 ? Symbols.north_east_rounded : Symbols.south_west_rounded;
  }
  switch (first.kind) {
    case 'transfer':
      return Symbols.swap_horiz_rounded;
    case 'settlement':
      return Symbols.handshake_rounded;
    case 'saving':
      return Symbols.savings_rounded;
    case 'refund':
      return Symbols.undo_rounded;
    case 'repayment':
      return Symbols.redo_rounded;
    case 'advance' when first.categoryId == null:
      return Symbols.person_add_rounded;
  }
  if (first.installmentPlanId != null) return Symbols.calendar_month_rounded;
  final category = snapshot.categories[first.categoryId];
  final macro = category?.parentId == null
      ? category
      : snapshot.categories[category!.parentId];
  return macroIcons[macro?.name.toLowerCase()] ?? defaultCategoryIcon;
}

/// The amount at the top of E1: the whole transaction for its owner, the
/// own lines for who is only involved.
int detailAmount(TransactionDetail detail) =>
    detail.transaction?.amountCents ??
    detail.lines.fold(0, (sum, line) => sum + line.line.amountCents);

/// The member [state] names who cannot have a share at the date of [line]:
/// one who left, or who starts later (`member_not_eligible`).
String? ineligibleMember(
  FinanceSnapshot snapshot,
  CachedLine line,
  LineState state,
) {
  final members = switch (state.shares) {
    CustomShares(:final weights) => weights.keys,
    _ => const <String>[],
  };
  for (final id in members) {
    final member = snapshot.members[id];
    if (member == null) continue;
    if (!member.active || member.startDate.compareTo(line.movementDate) > 0) {
      return member.displayName ?? formerMember;
    }
  }
  return null;
}

/// The initial state of a line to classify (E1.4): the kind by the sign,
/// "Mia", no category, no tag, 730 from the category, in the budget unless
/// the server left it out (a payment made before the start date).
LineState initialState(CachedLine line) => LineState(
  kind: line.amountCents < 0 ? 'expense' : 'income',
  shares: const PayerOnlyShares(),
  excludedFromBudget: line.excludedFromBudget,
);

/// Whether [state] can be saved: a saving, a refund without an advance, or
/// a kind with its category.
bool complete(LineState state) =>
    state.kind == 'saving' ||
    state.kind == 'refund' ||
    state.categoryId != null;
