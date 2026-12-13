import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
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
  const new all() : month = null;

  new month(DateTime day) : month = DateTime(day.year, day.month);

  /// First day of the month; null for every day.
  final DateTime? month;

  bool get isAll => month == null;

  bool contains(DateTime date) {
    final month = this.month;
    return month == null ||
        (date.year == month.year && date.month == month.month);
  }

  /// The month before or after, by [months].
  TransactionPeriod shift(int months) =>
      TransactionPeriod.month(DateTime(month!.year, month!.month + months));

  @override
  bool operator ==(Object other) =>
      other is TransactionPeriod && other.month == month;

  @override
  int get hashCode => month.hashCode;
}

/// Period and accounts of a view: the chips of D1.
@immutable
class TransactionFilters {
  const new({required this.period, this.accountIds = const {}});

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

  TransactionFilters copyWith({
    TransactionPeriod? period,
    Set<String>? accountIds,
  }) => TransactionFilters(
    period: period ?? this.period,
    accountIds: accountIds ?? this.accountIds,
  );

  @override
  bool operator ==(Object other) =>
      other is TransactionFilters &&
      other.period == period &&
      setEquals(other.accountIds, accountIds);

  @override
  int get hashCode => Object.hash(period, Object.hashAllUnordered(accountIds));
}

/// How the amount of a row is coloured (`docs/spec/movimenti.md`, section
/// 2): never by the colour alone, the sign is always there.
enum AmountTone {
  /// Positive amount: `credito`, with "+".
  income,

  /// Negative amount: `onSurface`, with "−".
  expense,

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
    this.secondLine,
    this.share,
    this.tags = const [],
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
};

const IconData defaultCategoryIcon = Symbols.category_rounded;

/// Icons of the kinds without a category.
const Map<String, IconData> _kindIcons = {
  'transfer': Symbols.swap_horiz_rounded,
  'settlement': Symbols.handshake_rounded,
  'saving': Symbols.savings_rounded,
};

/// What the queue says of a line, as a small label of its row.
enum LineMark {
  /// "Da inviare": the first try to send it got no answer.
  unsent,

  /// "Non salvato": Supabase refused it.
  refused,
}

/// The labels of [marks], after the others of a row.
List<RowTag> markTags(Iterable<LineMark> marks) => [
  if (marks.contains(LineMark.unsent))
    const RowTag(Symbols.schedule_rounded, 'Da inviare'),
  if (marks.contains(LineMark.refused))
    const RowTag(Symbols.error_rounded, 'Non salvato', error: true),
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

/// The rows of "Tutti" (D1.3): every line the own member paid or has a
/// share of, and the plans of the own accounts bought from the start date.
/// The income of the other members is not among them (section 2).
List<TransactionItem> allItems(
  FinanceSnapshot snapshot, {
  Map<String, LineMark> marks = const {},
}) {
  final rows = _Rows(snapshot, marks);
  final me = snapshot.memberId;
  final start = _date(snapshot.memberStartDate);
  return [
    for (final line in snapshot.lines)
      if (line.paidByMemberId == me ||
          (snapshot.shares[line.id] ?? const []).any(
            (share) => share.memberId == me,
          ))
        rows.line(line),
    for (final plan in snapshot.plans.values)
      if (!_date(plan.purchaseDate).isBefore(start))
        rows.plan(plan, inbox: false),
  ]..sort(_newestFirst);
}

/// [items] within [filters]: the period, and the own accounts chosen.
List<TransactionItem> filterItems(
  List<TransactionItem> items,
  TransactionFilters filters,
) => [
  for (final item in items)
    if (filters.period.contains(item.date) &&
        (filters.accountIds.isEmpty ||
            filters.accountIds.contains(item.accountId)))
      item,
];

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

int _newestFirst(TransactionItem a, TransactionItem b) {
  final byDate = b.date.compareTo(a.date);
  return byDate != 0 ? byDate : b.arrivedAt.compareTo(a.arrivedAt);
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

  String? _account(String? accountId) => s.accounts[accountId]?.displayName;

  TransactionItem inboxTransaction(
    CachedTransaction transaction,
    List<CachedLine> lines,
  ) {
    final money = Money(
      transaction.amountCents,
      currency: transaction.currency,
    );
    final title =
        transaction.counterparty ?? transaction.description ?? 'Movimento';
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
      arrivedAt: DateTime.parse(transaction.createdAt),
      icon: money.isNegative
          ? Symbols.north_east_rounded
          : Symbols.south_west_rounded,
      classified: false,
      title: title,
      subtitle: ['Da classificare', ?account].join(' · '),
      amount: money.format(sign: MoneySign.always),
      tone: money.isNegative ? AmountTone.expense : AmountTone.income,
      tags: tags,
      semanticLabel: [
        title,
        _spokenDirection(money),
        'da classificare',
        ?account,
        for (final tag in tags) tag.label,
        formatItalianDayInYear(date, date),
      ].join(', '),
    );
  }

  TransactionItem plan(CachedPlan plan, {required bool inbox}) {
    final arrived = _instalments[plan.id] ?? const <CachedTransaction>[];
    final count = plan.installmentsCount;
    final paid = (plan.installmentsBeforeStart + arrived.length).clamp(
      0,
      count,
    );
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
    final title = line.counterparty ?? transaction?.description ?? 'Movimento';
    final own = line.paidByMemberId == me;
    final category = s.categories[line.categoryId];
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
        const RowTag(Symbols.block_rounded, 'Fuori dal bilancio'),
      if (line.deductible730) const RowTag(Symbols.receipt_rounded, '730'),
      ...markTags([?marks[line.id]]),
    ];
    final date = _date(line.movementDate);
    final subtitle = [what, ?where].join(' · ');
    return TransactionItem(
      key: 'line:${line.id}',
      transactionId: line.transactionId,
      accountId: own ? transaction?.accountId : null,
      date: date,
      arrivedAt: DateTime.parse(line.createdAt),
      icon: kind == null
          ? (money.isNegative
                ? Symbols.north_east_rounded
                : Symbols.south_west_rounded)
          : _kindIcons[kind] ??
                macroIcons[macro?.name.toLowerCase()] ??
                defaultCategoryIcon,
      classified: kind != null,
      title: title,
      subtitle: subtitle,
      secondLine: sharing,
      amount: money.format(sign: MoneySign.always),
      tone: money.isNegative ? AmountTone.expense : AmountTone.income,
      share: share == null ? null : 'tua quota ${share.format()}',
      tags: tags,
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
