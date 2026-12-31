import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/plans/plan_progress.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The two views of Transactions (D1).
enum TransactionsView {
  /// "Da classificare": transactions and instalment plans to classify.
  inbox,

  /// "Tutti": the lines the own member is involved in.
  all,
}

/// The period of a view: every day from the start date, or one month.
@immutable
class TransactionPeriod {
  const new all() : from = null, to = null;

  new month(DateTime day)
    : from = DateTime(day.year, day.month),
      to = DateTime(day.year, day.month + 1, 0);

  /// The days from [from] to [to], both included: a period of the Analysis.
  const new range(DateTime this.from, DateTime this.to);

  /// First and last day; null for every day.
  final DateTime? from;
  final DateTime? to;

  bool get isAll => from == null;

  /// First day of the month, when the period is a whole one.
  DateTime? get month {
    final from = this.from;
    return from != null && this == TransactionPeriod.month(from) ? from : null;
  }

  bool contains(DateTime date) {
    final from = this.from;
    final to = this.to;
    if (from == null || to == null) return true;
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(from) && !day.isAfter(to);
  }

  /// The month before or after, by [months].
  TransactionPeriod shift(int months) =>
      TransactionPeriod.month(DateTime(from!.year, from!.month + months));

  @override
  bool operator ==(Object other) =>
      other is TransactionPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// The sharing of a line for the filter "Ripartizione" of D2
/// (`docs/spec/movimenti.md`, D2.1).
enum SplitFilter {
  /// "Personali": a share of the own member and nobody else involved.
  personal,

  /// "Condivise": a share of the own member and another member involved.
  shared,

  /// "Per altri membri": paid by the own member, without a share of theirs.
  forOthers,
}

/// Names of [SplitFilter] in D2 and on the chips of D1.
const Map<SplitFilter, String> splitFilterNames = {
  SplitFilter.personal: 'Personali',
  SplitFilter.shared: 'Condivise',
  SplitFilter.forOthers: 'Per altri membri',
};

/// The filters of D2, on the lines of "Tutti" (`docs/spec/movimenti.md`,
/// D2): each set empty means every value.
@immutable
class LineFilters {
  const new({
    this.split = const {},
    this.paidBy = const {},
    this.sharedWith = const {},
    this.kinds = const {},
    this.categoryIds = const {},
    this.tagIds = const {},
    this.only730 = false,
    this.onlyReimbursable = false,
    this.withExcluded = true,
  });

  /// "Condivise (tua quota)" or "Personali" of the Summary (D2.2): expenses
  /// in the budget with that sharing.
  new fromSummary(SplitFilter split)
    : this(split: {split}, kinds: const {'expense'}, withExcluded: false);

  /// "Entrate personali" of the Summary (D2.2): the incomes in the budget
  /// with an own share, not the ones of the others.
  const new ownIncome()
    : this(
        split: const {SplitFilter.personal, SplitFilter.shared},
        kinds: const {'income'},
        withExcluded: false,
      );

  final Set<SplitFilter> split;

  /// Member ids.
  final Set<String> paidBy;

  /// Member ids: lines where that member has a share.
  final Set<String> sharedWith;

  /// `expense`, `income`, `saving`, `transfer`, `settlement`, `advance`,
  /// `refund`.
  final Set<String> kinds;

  /// Categories as they were ticked in E2: a macro stands for itself and
  /// its subcategories.
  final Set<String> categoryIds;
  final Set<String> tagIds;

  /// "Solo detraibili 730".
  final bool only730;

  /// "Solo rimborsabili": the lines of kind Anticipo, the ones a person
  /// outside the household pays back.
  final bool onlyReimbursable;

  /// "Mostra anche fuori dal bilancio": on by default.
  final bool withExcluded;

  /// Whether nothing is filtered.
  bool get isEmpty => this == const LineFilters();

  /// The number on the chip "Filtri · 2": one for each value chosen, as the
  /// chips with the "✕" show them.
  int get count =>
      split.length +
      paidBy.length +
      sharedWith.length +
      kinds.length +
      categoryIds.length +
      tagIds.length +
      (only730 ? 1 : 0) +
      (onlyReimbursable ? 1 : 0);

  /// Whether the total row shows: the kind is only Spesa (D1.7).
  bool get expensesOnly => setEquals(kinds, const {'expense'});

  LineFilters copyWith({
    Set<SplitFilter>? split,
    Set<String>? paidBy,
    Set<String>? sharedWith,
    Set<String>? kinds,
    Set<String>? categoryIds,
    Set<String>? tagIds,
    bool? only730,
    bool? onlyReimbursable,
    bool? withExcluded,
  }) => LineFilters(
    split: split ?? this.split,
    paidBy: paidBy ?? this.paidBy,
    sharedWith: sharedWith ?? this.sharedWith,
    kinds: kinds ?? this.kinds,
    categoryIds: categoryIds ?? this.categoryIds,
    tagIds: tagIds ?? this.tagIds,
    only730: only730 ?? this.only730,
    onlyReimbursable: onlyReimbursable ?? this.onlyReimbursable,
    withExcluded: withExcluded ?? this.withExcluded,
  );

  @override
  bool operator ==(Object other) =>
      other is LineFilters &&
      setEquals(other.split, split) &&
      setEquals(other.paidBy, paidBy) &&
      setEquals(other.sharedWith, sharedWith) &&
      setEquals(other.kinds, kinds) &&
      setEquals(other.categoryIds, categoryIds) &&
      setEquals(other.tagIds, tagIds) &&
      other.only730 == only730 &&
      other.onlyReimbursable == onlyReimbursable &&
      other.withExcluded == withExcluded;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(split),
    Object.hashAllUnordered(paidBy),
    Object.hashAllUnordered(sharedWith),
    Object.hashAllUnordered(kinds),
    Object.hashAllUnordered(categoryIds),
    Object.hashAllUnordered(tagIds),
    only730,
    onlyReimbursable,
    withExcluded,
  );
}

/// Period and accounts of a view, the chips of D1, and in "Tutti" the
/// filters of D2.
@immutable
class TransactionFilters {
  const new({
    required this.period,
    this.accountIds = const {},
    this.lines = const LineFilters(),
  });

  /// The default of [view] on [today]: every day for "Da classificare", the
  /// current month for "Tutti" (D1.4).
  factory initial(TransactionsView view, DateTime today) => TransactionFilters(
    period: view == TransactionsView.inbox
        ? const TransactionPeriod.all()
        : TransactionPeriod.month(today),
  );

  final TransactionPeriod period;

  /// The own accounts chosen; empty for every account.
  final Set<String> accountIds;

  /// The filters of D2: only in "Tutti" (D2.2).
  final LineFilters lines;

  TransactionFilters copyWith({
    TransactionPeriod? period,
    Set<String>? accountIds,
    LineFilters? lines,
  }) => TransactionFilters(
    period: period ?? this.period,
    accountIds: accountIds ?? this.accountIds,
    lines: lines ?? this.lines,
  );

  @override
  bool operator ==(Object other) =>
      other is TransactionFilters &&
      other.period == period &&
      setEquals(other.accountIds, accountIds) &&
      other.lines == lines;

  @override
  int get hashCode =>
      Object.hash(period, Object.hashAllUnordered(accountIds), lines);
}

/// How the amount of a row is coloured (`docs/spec/movimenti.md`, section
/// 2): never by the colour alone, the sign is always there.
enum AmountTone {
  /// Positive amount: `credito`, with "+".
  income,

  /// Negative amount: `onSurface`, with "−".
  expense,

  /// Out of the budget, with its sign: `fuoriBilancio`.
  offBudget,

  /// A plan, which is not a movement: `onSurfaceVariant`.
  muted,
}

/// A row of the list, with every text ready (D1.5, D1.6).
@immutable
class TransactionItem {
  const new({
    required this.key,
    required this.date,
    required this.arrivedAt,
    required this.icon,
    required this.classified,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.tone,
    required this.semanticLabel,
    this.transactionId,
    this.planId,
    this.accountId,
    this.time,
    this.secondLine,
    this.share,
    this.tags = const [],
    this.lines = const [],
    this.amountCents = 0,
  });

  /// Unique in the list, and the row chosen in the double pane.
  final String key;

  /// The transaction E1 opens; null for a plan.
  final String? transactionId;

  /// The plan E6 opens; null for a movement.
  final String? planId;

  /// The own account; null for the lines of other members.
  final String? accountId;

  /// Date of the expense.
  final DateTime date;

  /// `HH:MM` of the movement; null without one.
  final String? time;

  /// When it arrived, for the order within a day.
  final DateTime arrivedAt;

  final IconData icon;

  /// Whether the icon is the one of a category (`secondaryContainer`) or
  /// the arrow of a movement to classify (`surfaceContainerHighest`).
  final bool classified;

  final String title;
  final String subtitle;

  /// The members involved, or the purchase of a plan before the start date.
  final String? secondLine;

  final String amount;
  final AmountTone tone;

  /// "tua quota 41,20 €", for the shared lines.
  final String? share;

  final List<RowTag> tags;

  /// The one label of the row for the screen reader.
  final String semanticLabel;

  /// The lines behind the row: every line of a transaction to classify,
  /// the one line of a row of "Tutti", none for a plan.
  final List<CachedLine> lines;

  /// The amount of the row, with its sign: the transaction, or the line.
  final int amountCents;

  /// The lines without a kind, of a transaction to classify.
  Iterable<CachedLine> get linesToClassify =>
      lines.where((line) => line.kind == null);

  /// Whether the row can be chosen in the multiple selection (D1.8): a
  /// transaction with only one line without a kind. A plan is classified
  /// from E6, a transaction with more lines to classify from E1.
  bool get selectable => planId == null && linesToClassify.length == 1;
}

/// An entry of the list: a month, a day or a row.
sealed class ListEntry {
  const new();
}

/// "Ottobre 2026", before the first day of each month when the list covers
/// more months.
class MonthHeader extends ListEntry {
  const new(this.label);
  final String label;
}

/// "Oggi", "Ieri", "lun 4 novembre".
class DayHeader extends ListEntry {
  const new(this.label);
  final String label;
}

class ItemEntry extends ListEntry {
  const new(this.item);
  final TransactionItem item;
}

/// Names of the kinds of movement (`docs/spec/categorie.md`, section 1).
const kindNames = {
  'expense': 'Spesa',
  'income': 'Entrata',
  'saving': 'Risparmio',
  'transfer': 'Giroconto',
  'settlement': 'Conguaglio',
  'advance': 'Anticipo',
  'refund': 'Rimborso',
  'repayment': 'Restituzione',
};

/// Icons of the macro categories of the initial list
/// (`docs/spec/categorie.md`, sections 7 and 8), by name; a renamed or new
/// macro has [defaultCategoryIcon] (`docs/spec/movimenti.md`, D1.5).
final Map<String, IconData> macroIcons = {
  'casa': Symbols.home_rounded,
  'cibo': Symbols.restaurant_rounded,
  'trasporti': Symbols.directions_car_rounded,
  'salute': Symbols.medication_rounded,
  'persona': Symbols.person_rounded,
  'animali': Symbols.pets_rounded,
  'tempo libero': Symbols.local_activity_rounded,
  'viaggi': Symbols.flight_rounded,
  'regali e donazioni': Symbols.redeem_rounded,
  'formazione': Symbols.school_rounded,
  'finanza': Symbols.account_balance_rounded,
  'varie': Symbols.more_horiz_rounded,
  'stipendio': Symbols.payments_rounded,
  'rendimenti': Symbols.trending_up_rounded,
  'vendite usato': Symbols.sell_rounded,
  'regali ricevuti': Symbols.card_giftcard_rounded,
  'rimborsi': Symbols.currency_exchange_rounded,
};

const IconData defaultCategoryIcon = Symbols.category_rounded;

/// Icons of the kinds without a category.
const Map<String, IconData> _kindIcons = {
  'transfer': Symbols.swap_horiz_rounded,
  'settlement': Symbols.handshake_rounded,
  'saving': Symbols.savings_rounded,
  'refund': Symbols.undo_rounded,
  'repayment': Symbols.redo_rounded,
};

/// What the queue says of a line, as a small label of its row.
enum LineMark {
  /// "Da inviare": the first try to send it got no answer.
  unsent,

  /// "Non salvato": Supabase refused it.
  refused,

  /// "Non inviato": Supabase refused a new movement
  /// (`docs/spec/inserimento.md`).
  notSent,
}

/// The labels of [marks], after the others of a row.
List<RowTag> markTags(Iterable<LineMark> marks) => [
  if (marks.contains(LineMark.unsent))
    const RowTag(Symbols.schedule_rounded, 'Da inviare'),
  if (marks.contains(LineMark.refused))
    const RowTag(Symbols.error_rounded, 'Non salvato', error: true),
  if (marks.contains(LineMark.notSent))
    const RowTag(Symbols.error_rounded, 'Non inviato', error: true),
];

/// "Ex membro": a member who left, or whose profile is gone.
const formerMember = 'Ex membro';

/// The rows of "Da classificare" (D1.3): the own transactions with a line
/// without a kind that is not linked to a plan to classify, and the plans
/// of the own accounts without a category. The same rule as
/// `unclassified_count()`.
List<TransactionItem> inboxItems(
  FinanceSnapshot snapshot, {
  Map<String, LineMark> marks = const {},
}) {
  final rows = _Rows(snapshot, marks);
  final linesByTransaction = <String, List<CachedLine>>{};
  for (final line in snapshot.lines) {
    (linesByTransaction[line.transactionId] ??= []).add(line);
  }
  bool toClassify(CachedLine line) {
    if (line.kind != null) return false;
    final plan = snapshot.plans[line.installmentPlanId];
    return plan == null || plan.categoryId != null;
  }

  return [
    for (final transaction in snapshot.transactions.values)
      if (transaction.paidByMemberId == snapshot.memberId &&
          (linesByTransaction[transaction.id] ?? const []).any(toClassify))
        rows.inboxTransaction(
          transaction,
          linesByTransaction[transaction.id] ?? const [],
        ),
    for (final plan in snapshot.plans.values)
      if (plan.categoryId == null) rows.plan(plan, inbox: true),
  ]..sort(_newestFirst);
}

/// How many rows "Da classificare" has on the cache.
int inboxCount(FinanceSnapshot snapshot) => inboxItems(snapshot).length;

/// Whether the own member of [snapshot] paid [line], has a share of it or
/// entered it by hand: the lines of "Tutti", and of the export. The internal
/// movements of an offset with a person are not among them
/// (`docs/spec/debiti.md`, section 4).
bool involvesOwnMember(CachedLine line, FinanceSnapshot snapshot) {
  final me = snapshot.memberId;
  if (snapshot.transactions[line.transactionId]?.source == 'offset') {
    return false;
  }
  return line.paidByMemberId == me ||
      snapshot.transactions[line.transactionId]?.enteredByMemberId == me ||
      (snapshot.shares[line.id] ?? const <CachedShare>[]).any(
        (share) => share.memberId == me,
      );
}

/// The title of [line]: the name written by who paid, who it was paid to,
/// or the text of the bank. A
/// manual movement without a description shows its category
/// (`docs/spec/inserimento.md`, F2).
String rowTitle(CachedLine line, FinanceSnapshot snapshot) =>
    line.customName ?? originalTitle(line, snapshot);

/// The title of [line] without a name written by hand: what an empty name
/// brings back (`docs/spec/dettaglio.md`, E1.2).
String originalTitle(CachedLine line, FinanceSnapshot snapshot) {
  final transaction = snapshot.transactions[line.transactionId];
  return line.counterparty ??
      transaction?.description ??
      (transaction?.source == 'manual'
          ? snapshot.categories[line.categoryId]?.name
          : null) ??
      'Movimento';
}

/// The rows of "Tutti" (D1.3): every line the own member paid, has a share
/// of or entered by hand for another member (`docs/spec/inserimento.md`,
/// "Pagato da"), and the plans of the own accounts bought from the start
/// date. The income of the other members is not among them (section 2).
List<TransactionItem> allItems(
  FinanceSnapshot snapshot, {
  Map<String, LineMark> marks = const {},
}) {
  final rows = _Rows(snapshot, marks);
  final start = _date(snapshot.memberStartDate);
  return [
    for (final line in snapshot.lines)
      if (involvesOwnMember(line, snapshot)) rows.line(line),
    for (final plan in snapshot.plans.values)
      if (!_date(plan.purchaseDate).isBefore(start))
        rows.plan(plan, inbox: false),
  ]..sort(_newestFirst);
}

/// [items] within [filters]: the period, the own accounts chosen and, on
/// the lines of "Tutti", the filters of D2 with [snapshot]. [ignorePeriod]
/// for the search, which covers every day from the start date (D1.9).
List<TransactionItem> filterItems(
  List<TransactionItem> items,
  TransactionFilters filters, {
  FinanceSnapshot? snapshot,
  bool ignorePeriod = false,
}) => [
  for (final item in items)
    if ((ignorePeriod || filters.period.contains(item.date)) &&
        (filters.accountIds.isEmpty ||
            filters.accountIds.contains(item.accountId)) &&
        (snapshot == null || lineFiltersMatch(filters.lines, item, snapshot)))
      item,
];

/// [items] without the charges of the bank that fund a PayPal payment in
/// [items] too (A55-16): a payment is one row, the charge only in its
/// description. A filter that leaves out the payment (the account of the
/// charge alone, Tipo = Giroconto) shows the charge again.
List<TransactionItem> withoutFundingCharges(
  List<TransactionItem> items,
  FinanceSnapshot snapshot,
) {
  final shown = {
    for (final item in items)
      for (final line in item.lines) line.transactionId,
  };
  bool hidden(TransactionItem item) {
    if (item.planId != null || item.lines.length != 1) return false;
    final line = item.lines.single;
    final transfer = snapshot.transfers[line.transferId];
    final funded = transfer?.fundedTransactionId;
    return transfer != null &&
        transfer.deletedAt == null &&
        funded != null &&
        transfer.outTransactionId == line.transactionId &&
        shown.contains(funded);
  }

  return [
    for (final item in items)
      if (!hidden(item)) item,
  ];
}

/// The sharing of [line] for the own member of [snapshot]; null when the
/// own member neither paid it nor has a share of it.
SplitFilter? splitOf(CachedLine line, FinanceSnapshot snapshot) {
  final me = snapshot.memberId;
  final holders = {
    for (final share in snapshot.shares[line.id] ?? const <CachedShare>[])
      share.memberId,
  };
  if (holders.contains(me)) {
    final others = {...holders, line.paidByMemberId}..remove(me);
    return others.isEmpty ? SplitFilter.personal : SplitFilter.shared;
  }
  return line.paidByMemberId == me ? SplitFilter.forOthers : null;
}

/// Whether [item] passes [filters] (D2.1). A plan, which is not a line,
/// passes only when nothing about the lines is chosen.
bool lineFiltersMatch(
  LineFilters filters,
  TransactionItem item,
  FinanceSnapshot snapshot,
) {
  if (filters.isEmpty) return true;
  if (item.lines.length != 1 || item.planId != null) {
    return filters.copyWith(withExcluded: true).isEmpty;
  }
  final line = item.lines.single;
  if (!filters.withExcluded && line.excludedFromBudget) return false;
  if (filters.only730 && !line.deductible730) return false;
  if (filters.onlyReimbursable && line.kind != 'advance') return false;
  if (filters.split.isNotEmpty &&
      !filters.split.contains(splitOf(line, snapshot))) {
    return false;
  }
  if (filters.paidBy.isNotEmpty &&
      !filters.paidBy.contains(line.paidByMemberId)) {
    return false;
  }
  final shares = snapshot.shares[line.id] ?? const <CachedShare>[];
  if (filters.sharedWith.isNotEmpty &&
      !shares.any((share) => filters.sharedWith.contains(share.memberId))) {
    return false;
  }
  if (filters.kinds.isNotEmpty && !filters.kinds.contains(line.kind)) {
    return false;
  }
  if (filters.categoryIds.isNotEmpty) {
    final category = snapshot.categories[line.categoryId];
    if (category == null ||
        !(filters.categoryIds.contains(category.id) ||
            filters.categoryIds.contains(category.parentId))) {
      return false;
    }
  }
  if (filters.tagIds.isNotEmpty &&
      !(snapshot.lineTags[line.id] ?? const <String>[]).any(
        filters.tagIds.contains,
      )) {
    return false;
  }
  return true;
}

/// [text] for the search (D1.9): lower case, without accents.
String searchable(String text) {
  final lower = text.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_plain[char] ?? char);
  }
  return buffer.toString();
}

const _plain = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', //
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', //
  'ç': 'c', 'ñ': 'n', 'ß': 'ss', '’': "'",
};

/// An amount in the search (D1.9): "82" finds every amount from 82,00 to
/// 82,99 of either sign, "82,4" and "82,40" the amount itself.
({int cents, bool whole})? searchedAmount(String query) {
  final text = query.trim();
  final whole = RegExp(r'^\d{1,9}$').firstMatch(text);
  if (whole != null) return (cents: int.parse(text) * 100, whole: true);
  final exact = RegExp(r'^(\d{1,9}),(\d{1,2})$').firstMatch(text);
  if (exact == null) return null;
  final cents = exact.group(2)!.padRight(2, '0');
  return (
    cents: int.parse(exact.group(1)!) * 100 + int.parse(cents),
    whole: false,
  );
}

/// Whether [item] is found by [query] (D1.9): the name written by hand,
/// the note, the counterparty, the title
/// and the bank description of the own transactions, the merchant of a
/// plan, the name of the category and of its macro, the names of the tags,
/// the amount. Who is only involved never searches the description of
/// another member's bank.
bool matchesSearch(
  TransactionItem item,
  FinanceSnapshot snapshot,
  String query,
) {
  final wanted = searchable(query.trim());
  if (wanted.isEmpty) return true;
  final amount = searchedAmount(query);
  if (amount != null) {
    final cents = item.amountCents.abs();
    final found = amount.whole
        ? cents ~/ 100 * 100 == amount.cents
        : cents == amount.cents;
    if (found && item.planId == null) return true;
  }
  final me = snapshot.memberId;
  final texts = <String?>[item.title];
  void category(String? id) {
    final found = snapshot.categories[id];
    if (found == null) return;
    texts
      ..add(found.name)
      ..add(snapshot.categories[found.parentId]?.name);
  }

  if (item.planId case final planId?) {
    final plan = snapshot.plans[planId];
    texts.add(plan?.merchant);
    category(plan?.categoryId);
  }
  for (final line in item.lines) {
    texts
      ..add(line.shownName)
      ..add(line.counterparty)
      ..add(snapshot.lineNotes[line.id]);
    category(line.categoryId);
    for (final tag in snapshot.lineTags[line.id] ?? const <String>[]) {
      texts.add(snapshot.tags[tag]?.name);
    }
    final transaction = snapshot.transactions[line.transactionId];
    if (transaction != null && transaction.paidByMemberId == me) {
      texts
        ..add(transaction.counterparty)
        ..add(transaction.description);
    }
  }
  return texts.any((text) => text != null && searchable(text).contains(wanted));
}

/// [items] by day, from the newest (D1.4): a header for each day and, when
/// they cover more months, one for each month.
List<ListEntry> groupByDay(List<TransactionItem> items, DateTime today) {
  final months = {
    for (final item in items) DateTime(item.date.year, item.date.month),
  };
  final entries = <ListEntry>[];
  DateTime? day;
  DateTime? month;
  for (final item in items) {
    final itemMonth = DateTime(item.date.year, item.date.month);
    if (months.length > 1 && itemMonth != month) {
      entries.add(MonthHeader(monthLabel(itemMonth)));
    }
    month = itemMonth;
    if (day == null || !isSameDay(day, item.date)) {
      entries.add(DayHeader(dayLabel(item.date, today)));
    }
    day = item.date;
    entries.add(ItemEntry(item));
  }
  return entries;
}

const _weekdays = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];

/// "Oggi", "Ieri", then "lun 4 novembre" (D1.4).
String dayLabel(DateTime date, DateTime today) {
  if (isSameDay(date, today)) return 'Oggi';
  if (isSameDay(date, DateTime(today.year, today.month, today.day - 1))) {
    return 'Ieri';
  }
  return '${_weekdays[date.weekday - 1]} ${date.day} ${italianMonth(date)}';
}

/// "Ottobre 2026".
String monthLabel(DateTime month) {
  final name = italianMonth(month);
  return '${name[0].toUpperCase()}${name.substring(1)} ${month.year}';
}

/// [money] as the screen reader says it: "82,40 euro".
String spokenAmount(Money money) {
  final text = money.abs().format();
  return text.endsWith('${Money.symbolSeparator}€')
      ? '${text.substring(0, text.length - 2)} euro'
      : text;
}

/// From the newest: the day, then the time, then the rows without a time as
/// they arrived.
int _newestFirst(TransactionItem a, TransactionItem b) {
  final byDate = b.date.compareTo(a.date);
  if (byDate != 0) return byDate;
  final byTime = (b.time ?? '').compareTo(a.time ?? '');
  return byTime != 0 ? byTime : b.arrivedAt.compareTo(a.arrivedAt);
}

DateTime _date(String value) => dateOnly(DateTime.parse(value));

/// "18 ott": a day with the short month.
String _shortDate(DateTime date) =>
    '${date.day} ${italianMonth(date).substring(0, 3)}';

/// Builds the rows of a snapshot.
class _Rows {
  new(this.s, this.marks)
    : _alone = s.members.values.where((member) => member.active).length < 2;

  final FinanceSnapshot s;

  /// The labels of the queue, by line.
  final Map<String, LineMark> marks;

  /// With one member nothing is said about the shares (D1.12).
  final bool _alone;

  /// The instalments of each own plan, from the first.
  late final Map<String, List<CachedTransaction>> _instalments = () {
    final byPlan = <String, List<CachedTransaction>>{};
    for (final transaction in s.transactions.values) {
      final plan = transaction.installmentPlanId;
      if (plan != null) (byPlan[plan] ??= []).add(transaction);
    }
    for (final list in byPlan.values) {
      list.sort(
        (a, b) => a.movementDate == b.movementDate
            ? a.createdAt.compareTo(b.createdAt)
            : a.movementDate.compareTo(b.movementDate),
      );
    }
    return byPlan;
  }();

  String _name(String memberId) {
    final member = s.members[memberId];
    return member != null && member.active && member.displayName != null
        ? member.displayName!
        : formerMember;
  }

  String? _account(String? accountId) => accountName(s.accounts, accountId);

  TransactionItem inboxTransaction(
    CachedTransaction transaction,
    List<CachedLine> lines,
  ) {
    final money = Money(
      transaction.amountCents,
      currency: transaction.currency,
    );
    final title =
        transaction.shownName ?? transaction.description ?? 'Movimento';
    final account = _account(transaction.accountId);
    final date = _date(transaction.movementDate);
    final tags = [
      ?_instalmentTag(transaction.installmentPlanId, transaction),
      ...markTags([for (final line in lines) ?marks[line.id]]),
    ];
    return TransactionItem(
      key: 'transaction:${transaction.id}',
      transactionId: transaction.id,
      accountId: transaction.accountId,
      date: date,
      time: transaction.movementTime,
      arrivedAt: DateTime.parse(transaction.createdAt),
      icon: money.isNegative
          ? Symbols.north_east_rounded
          : Symbols.south_west_rounded,
      classified: false,
      title: title,
      subtitle: [
        ?transaction.movementTime,
        'Da classificare',
        ?account,
      ].join(' · '),
      amount: money.format(sign: MoneySign.always),
      tone: money.isNegative ? AmountTone.expense : AmountTone.income,
      tags: tags,
      lines: lines,
      amountCents: transaction.amountCents,
      semanticLabel: [
        title,
        _spokenDirection(money),
        'da classificare',
        ?account,
        for (final tag in tags) tag.label,
        formatItalianDayInYear(date, date),
        if (transaction.movementTime case final time?) 'ore $time',
      ].join(', '),
    );
  }

  TransactionItem plan(CachedPlan plan, {required bool inbox}) {
    final arrived = _instalments[plan.id] ?? const <CachedTransaction>[];
    final count = plan.installmentsCount;
    final paid = PlanProgress.of(
      plan,
      arrivedCents: [
        for (final instalment in arrived) instalment.amountCents.abs(),
      ],
    ).paid;
    final purchase = _date(plan.purchaseDate);
    final account = _account(plan.accountId);
    final before = purchase.isBefore(_date(s.memberStartDate));
    // In "Da classificare" the plan stands at its last instalment; in
    // "Tutti" at its purchase (D1.6).
    final date = inbox && arrived.isNotEmpty
        ? _date(arrived.last.movementDate)
        : purchase;
    final instalment = Money(plan.totalCents ~/ count);
    final category = s.categories[plan.categoryId];
    final subtitle = [
      'Piano in $count rate',
      '$paid/$count pagate',
      ?account,
    ].join(' · ');
    final secondLine = before
        ? 'Acquisto del ${_shortDate(purchase)}, prima dell’inizio'
        : null;
    return TransactionItem(
      key: 'plan:${plan.id}',
      planId: plan.id,
      accountId: plan.accountId,
      date: date,
      arrivedAt: date,
      icon: Symbols.calendar_month_rounded,
      classified: category != null,
      title: plan.merchant,
      subtitle: subtitle,
      secondLine: secondLine,
      amount: '$count × ${instalment.format()}',
      tone: AmountTone.muted,
      semanticLabel: [
        plan.merchant,
        'piano in $count rate da ${spokenAmount(instalment)}',
        '$paid di $count pagate',
        ?account,
        ?secondLine,
      ].join(', '),
    );
  }

  TransactionItem line(CachedLine line) {
    final me = s.memberId;
    final transaction = s.transactions[line.transactionId];
    final money = Money(
      line.amountCents,
      currency: transaction?.currency ?? Money.euro,
    );
    final own = line.paidByMemberId == me;
    final category = s.categories[line.categoryId];
    final title = rowTitle(line, s);
    final macro = category?.parentId == null
        ? category
        : s.categories[category!.parentId];
    final kind = line.kind;
    final transfer = s.transfers[line.transferId];

    final String what;
    final String? where;
    if (kind == null) {
      what = 'Da classificare';
      where = own
          ? _account(transaction?.accountId)
          : 'Pagata da ${_name(line.paidByMemberId)}';
    } else if (kind == 'transfer' && transfer != null) {
      what = 'Giroconto';
      final from = _account(transfer.fromAccountId);
      final to = _account(transfer.toAccountId);
      where = from != null && to != null ? '$from → $to' : null;
    } else {
      what = category?.name ?? kindNames[kind] ?? 'Movimento';
      where = own
          ? _account(transaction?.accountId)
          : 'Pagata da ${_name(line.paidByMemberId)}';
    }

    final shares = s.shares[line.id] ?? const <CachedShare>[];
    final holders = {for (final share in shares) share.memberId};
    final others = {...holders, line.paidByMemberId}..remove(me);
    String? sharing;
    var shared = false;
    if (!_alone && others.isNotEmpty) {
      if (own && !holders.contains(me)) {
        sharing = holders.length == 1
            ? 'Per ${_name(holders.single)}'
            : 'Per ${holders.length} membri';
      } else if (!own && holders.length == 1 && holders.contains(me)) {
        sharing = 'Per te';
      } else {
        shared = true;
        sharing = others.length == 1
            ? 'Condivisa con ${_name(others.single)}'
            : 'Condivisa · ${others.length + 1} membri';
      }
    }
    final mine = shares.where((share) => share.memberId == me).firstOrNull;
    final share = shared && mine != null
        ? Money(mine.amountCents, currency: money.currency).abs()
        : null;

    final settlement = s.settlements[line.settlementId];
    final automatic =
        (kind == 'transfer' && transfer?.origin == 'auto') ||
        (kind == 'settlement' &&
            settlement != null &&
            settlement.origin != 'manual');
    final tags = <RowTag>[
      if (automatic) const RowTag(Symbols.sync_rounded, 'Automatico'),
      ?_instalmentTag(
        line.installmentPlanId ?? transaction?.installmentPlanId,
        transaction,
      ),
      if (line.excludedFromBudget)
        const RowTag(
          Symbols.block_rounded,
          'Fuori dal bilancio',
          offBudget: true,
        ),
      if (line.deductible730) const RowTag(Symbols.receipt_rounded, '730'),
      ...markTags([?marks[line.id]]),
    ];
    final date = _date(line.movementDate);
    final subtitle = [?line.movementTime, what, ?where].join(' · ');
    return TransactionItem(
      key: 'line:${line.id}',
      transactionId: line.transactionId,
      accountId: own ? transaction?.accountId : null,
      date: date,
      time: line.movementTime,
      arrivedAt: DateTime.parse(line.createdAt),
      icon: kind == null
          ? (money.isNegative
                ? Symbols.north_east_rounded
                : Symbols.south_west_rounded)
          : _kindIcons[kind] ??
                (kind == 'advance' && category == null
                    ? Symbols.person_add_rounded
                    : null) ??
                macroIcons[macro?.name.toLowerCase()] ??
                defaultCategoryIcon,
      classified: kind != null,
      title: title,
      subtitle: subtitle,
      secondLine: sharing,
      amount: money.format(sign: MoneySign.always),
      tone: line.excludedFromBudget
          ? AmountTone.offBudget
          : money.isNegative
          ? AmountTone.expense
          : AmountTone.income,
      share: share == null ? null : 'tua quota ${share.format()}',
      tags: tags,
      lines: [line],
      amountCents: line.amountCents,
      semanticLabel: [
        title,
        _spokenDirection(money),
        if (kind == null) 'da classificare' else what,
        ?where,
        if (sharing != null)
          '${sharing[0].toLowerCase()}${sharing.substring(1)}',
        if (share != null) 'tua quota ${spokenAmount(share)}',
        for (final tag in tags) tag.label,
        formatItalianDayInYear(date, date),
        if (line.movementTime case final time?) 'ore $time',
      ].join(', '),
    );
  }

  /// "Rata 2/3" for an instalment of an own plan.
  RowTag? _instalmentTag(String? planId, CachedTransaction? transaction) {
    final plan = s.plans[planId];
    if (plan == null || transaction == null) return null;
    final index = (_instalments[plan.id] ?? const []).indexWhere(
      (instalment) => instalment.id == transaction.id,
    );
    if (index < 0) return null;
    final number = plan.installmentsBeforeStart + index + 1;
    return RowTag(
      Symbols.calendar_month_rounded,
      'Rata $number/${plan.installmentsCount}',
    );
  }

  static String _spokenDirection(Money money) =>
      '${spokenAmount(money)} ${money.isNegative ? 'in uscita' : 'in entrata'}';
}
