import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';

/// The kind of an investment, as the database writes it.
enum AssetClass {
  equity('equity', 'Azionario'),
  bond('bond', 'Obbligazionario'),
  balanced('balanced', 'Bilanciato'),
  moneyMarket('money_market', 'Monetario'),
  other('other', 'Altro');

  new(this.key, this.label);

  final String key;
  final String label;

  static AssetClass of(String key) =>
      values.firstWhere((value) => value.key == key, orElse: () => other);
}

/// The kind of an operation, as the database writes it.
enum OperationKind {
  opening('opening'),
  buy('buy'),
  sell('sell'),
  income('income');

  new(this.key);

  final String key;

  static OperationKind of(String key) =>
      values.firstWhere((value) => value.key == key);
}

MicroNumber? _micro(Object? value) =>
    value == null ? null : MicroNumber(value as int);

DateTime? _day(Object? value) =>
    value == null ? null : DateTime.parse(value as String);

/// Why the server could not read an automatic price, as it writes it.
enum AutoPriceError {
  unavailable('unavailable', 'Non riesco a leggere il prezzo dal sito'),
  fundMissing('fund_missing', 'Il fondo non è più sul sito');

  new(this.key, this.label);

  final String key;
  final String label;

  static AutoPriceError? of(Object? key) => key == null
      ? null
      : values.firstWhere(
          (value) => value.key == key,
          orElse: () => unavailable,
        );
}

/// An own investment with its numbers (`my_investments`), all computed by
/// the database. Amounts are EUR cents, percentages basis points.
@immutable
class Investment {
  const new({
    required this.id,
    required this.name,
    required this.assetClass,
    required this.version,
    required this.shares,
    required this.costCents,
    required this.valueCents,
    required this.gainCents,
    this.isin,
    this.archived = false,
    this.averagePrice,
    this.pendingCents = 0,
    this.price,
    this.priceDate,
    this.priceByHand = true,
    this.gainBp,
    this.yearGainCents,
    this.yearGainBp,
    this.realizedCents = 0,
    this.weightBp,
    this.autoAvailable = false,
    this.autoPrice = false,
    this.autoCheckedAt,
    this.autoError,
    this.waitingPrice,
    this.waitingDate,
  });

  /// From the rows of `investments`, `my_investments` and `my_auto_prices`,
  /// in one map; the snapshot has the same shape.
  factory fromJson(Map<String, Object?> json) => Investment(
    id: json['id']! as String,
    name: json['name']! as String,
    assetClass: AssetClass.of(json['asset_class']! as String),
    version: json['version']! as int,
    isin: json['isin'] as String?,
    archived: json['archived_at'] != null,
    shares: json['quantity']! as int,
    averagePrice: _micro(json['average_price']),
    costCents: json['cost_cents']! as int,
    pendingCents: json['pending_cents']! as int,
    price: _micro(json['price']),
    priceDate: switch (json['price_date']) {
      final String date => DateTime.parse(date),
      _ => null,
    },
    priceByHand: json['price_source'] != 'auto',
    valueCents: json['value_cents']! as int,
    gainCents: json['gain_cents']! as int,
    gainBp: json['gain_bp'] as int?,
    yearGainCents: json['year_gain_cents'] as int?,
    yearGainBp: json['year_gain_bp'] as int?,
    realizedCents: json['realized_cents']! as int,
    weightBp: json['weight_bp'] as int?,
    // Not in a snapshot saved before the automatic prices.
    autoAvailable: json['auto_available'] == true,
    autoPrice: json['auto_enabled'] == true,
    autoCheckedAt: _day(json['auto_checked_at'])?.toLocal(),
    autoError: AutoPriceError.of(json['auto_error']),
    waitingPrice: _micro(json['waiting_price']),
    waitingDate: _day(json['waiting_date']),
  );

  final String id;
  final String name;
  final AssetClass assetClass;
  final int version;
  final String? isin;
  final bool archived;

  /// Millionths of a share; zero without shares.
  final int shares;

  /// The cost of one share; null without shares.
  final MicroNumber? averagePrice;

  /// The cost of what is held, [pendingCents] included.
  final int costCents;

  /// The payments whose shares are still to be entered.
  final int pendingCents;

  /// The last price; null when there is none.
  final MicroNumber? price;

  /// The day of [price], a local date at midnight.
  final DateTime? priceDate;
  final bool priceByHand;

  final int valueCents;
  final int gainCents;
  final int? gainBp;

  /// Null without a price up to 31 December for the shares held then.
  final int? yearGainCents;
  final int? yearGainBp;
  final int realizedCents;

  /// The share of accounts and investments; null when it has no meaning.
  final int? weightBp;

  /// The owner can turn on the automatic price of it.
  final bool autoAvailable;

  /// The server reads its price once a day.
  final bool autoPrice;

  /// The last reading that worked.
  final DateTime? autoCheckedAt;

  /// Why the last reading failed; null when it worked.
  final AutoPriceError? autoError;

  /// An automatic price too far from the last one, with its day: not used
  /// until the owner confirms it.
  final MicroNumber? waitingPrice;
  final DateTime? waitingDate;
}

/// A movement that can be the one of an operation or of a payment: the
/// database chooses it, the owner links it.
@immutable
class MovementCandidate {
  const new({
    required this.lineId,
    required this.transactionId,
    required this.date,
  });

  factory fromJson(Map<String, Object?> json) => MovementCandidate(
    lineId: json['line_id']! as String,
    transactionId: json['transaction_id']! as String,
    date: DateTime.parse(json['movement_date']! as String),
  );

  static List<MovementCandidate> listOf(Object? json) => [
    for (final row in (json! as List<Object?>).cast<Map<String, Object?>>())
      MovementCandidate.fromJson(row),
  ];

  final String lineId;
  final String transactionId;

  /// A local date at midnight.
  final DateTime date;
}

/// An operation of an investment, not deleted.
@immutable
class InvestmentOperation {
  const new({
    required this.id,
    required this.investmentId,
    required this.kind,
    required this.date,
    required this.amountCents,
    required this.version,
    this.shares,
    this.feesCents = 0,
    this.lineId,
    this.automatic = false,
    this.planId,
    this.planDueDate,
  });

  factory fromJson(Map<String, Object?> json) => InvestmentOperation(
    id: json['id']! as String,
    investmentId: json['investment_id']! as String,
    kind: OperationKind.of(json['kind']! as String),
    date: DateTime.parse(json['operation_date']! as String),
    shares: _micro(json['quantity']),
    amountCents: json['amount_cents']! as int,
    feesCents: json['fees_cents']! as int,
    lineId: json['line_id'] as String?,
    automatic: json['link_origin'] == 'auto',
    planId: json['plan_id'] as String?,
    planDueDate: _day(json['plan_due_date']),
    version: json['version']! as int,
  );

  final String id;
  final String investmentId;
  final OperationKind kind;

  /// A local date at midnight.
  final DateTime date;

  /// Null for income, and for a purchase with the shares to enter.
  final MicroNumber? shares;

  /// Total cost, paid with the fees, or net received.
  final int amountCents;
  final int feesCents;

  /// The line of the movement linked to it, if any.
  final String? lineId;

  /// The server linked it, for a payment of a savings plan.
  final bool automatic;

  /// The savings plan and the day of the payment it is, if any.
  final String? planId;
  final DateTime? planDueDate;
  final int version;

  /// A purchase whose shares are still to be entered.
  bool get missingShares => kind == OperationKind.buy && shares == null;

  /// The same, to change the one at [version].
  InvestmentOperation at(int version) => InvestmentOperation(
    id: id,
    investmentId: investmentId,
    kind: kind,
    date: date,
    shares: shares,
    amountCents: amountCents,
    feesCents: feesCents,
    lineId: lineId,
    automatic: automatic,
    planId: planId,
    planDueDate: planDueDate,
    version: version,
  );
}

/// A savings plan of an investment, the open one: the app recognises its
/// payments, it does not make them.
@immutable
class InvestmentPlan {
  const new({
    required this.id,
    required this.investmentId,
    required this.accountId,
    required this.amountCents,
    required this.everyMonths,
    required this.dayOfMonth,
    required this.startDate,
    required this.version,
    this.feesCents = 0,
    this.endDate,
    this.autoLink = true,
    this.suspended = false,
    this.nextDueDate,
  });

  factory fromJson(Map<String, Object?> json) => InvestmentPlan(
    id: json['id']! as String,
    investmentId: json['investment_id']! as String,
    accountId: json['account_id']! as String,
    amountCents: json['amount_cents']! as int,
    feesCents: json['fees_cents']! as int,
    everyMonths: json['every_months']! as int,
    dayOfMonth: json['day_of_month']! as int,
    startDate: DateTime.parse(json['start_date']! as String),
    endDate: _day(json['end_date']),
    autoLink: json['auto_link']! as bool,
    suspended: json['suspended_at'] != null,
    nextDueDate: _day(json['next_due_date']),
    version: json['version']! as int,
  );

  /// The periods a plan can have, in months.
  static const periods = [1, 2, 3, 6, 12];

  final String id;
  final String investmentId;
  final String accountId;

  /// What leaves the account each time, [feesCents] included.
  final int amountCents;
  final int feesCents;
  final int everyMonths;

  /// 1-31: in a shorter month, its last day.
  final int dayOfMonth;
  final DateTime startDate;
  final DateTime? endDate;

  /// Whether the server links the movements on its own.
  final bool autoLink;
  final bool suspended;

  /// Null when it is suspended or has ended.
  final DateTime? nextDueDate;
  final int version;

  /// The payments of the two plans fall on the same days, with the same
  /// amount, from the same account.
  bool sameSchedule(InvestmentPlan other) =>
      accountId == other.accountId &&
      amountCents == other.amountCents &&
      feesCents == other.feesCents &&
      everyMonths == other.everyMonths &&
      dayOfMonth == other.dayOfMonth;

  /// The same, suspended or resumed.
  InvestmentPlan withSuspended({required bool suspended}) =>
      _copy(suspended: suspended);

  /// The same, to change the one at [version].
  InvestmentPlan at(int version) => _copy(version: version);

  InvestmentPlan _copy({bool? suspended, int? version}) => InvestmentPlan(
    id: id,
    investmentId: investmentId,
    accountId: accountId,
    amountCents: amountCents,
    feesCents: feesCents,
    everyMonths: everyMonths,
    dayOfMonth: dayOfMonth,
    startDate: startDate,
    endDate: endDate,
    autoLink: autoLink,
    suspended: suspended ?? this.suspended,
    nextDueDate: nextDueDate,
    version: version ?? this.version,
  );
}

/// Why a payment of a savings plan waits for the owner.
enum PaymentStatus {
  /// One or more movements can be it.
  proposed,

  /// Its account is not linked to the bank: no movement will come alone.
  manual,

  /// No movement 10 days after the day it was due.
  missing,
}

/// A payment of a savings plan still without its purchase.
@immutable
class PlanPayment {
  const new({
    required this.planId,
    required this.investmentId,
    required this.dueDate,
    required this.amountCents,
    required this.status,
    this.feesCents = 0,
    this.candidates = const [],
  });

  factory fromJson(Map<String, Object?> json) => PlanPayment(
    planId: json['plan_id']! as String,
    investmentId: json['investment_id']! as String,
    dueDate: DateTime.parse(json['due_date']! as String),
    amountCents: json['amount_cents']! as int,
    feesCents: json['fees_cents']! as int,
    status: PaymentStatus.values.byName(json['status']! as String),
    candidates: MovementCandidate.listOf(json['candidates']),
  );

  final String planId;
  final String investmentId;
  final DateTime dueDate;
  final int amountCents;
  final int feesCents;
  final PaymentStatus status;
  final List<MovementCandidate> candidates;
}

/// What an operation still waits for: its movement, among [candidates], or
/// its shares, with an estimate when there is a price near its day.
@immutable
class OpenOperation {
  const new({this.estimatedShares, this.candidates = const []});

  factory fromJson(Map<String, Object?> json) => OpenOperation(
    estimatedShares: _micro(json['estimated_quantity']),
    candidates: MovementCandidate.listOf(json['candidates']),
  );

  final MicroNumber? estimatedShares;
  final List<MovementCandidate> candidates;
}

/// The price of an investment on a day.
@immutable
class InvestmentPrice {
  const new({
    required this.investmentId,
    required this.date,
    required this.price,
    this.byHand = true,
  });

  factory fromJson(Map<String, Object?> json) => InvestmentPrice(
    investmentId: json['investment_id']! as String,
    date: DateTime.parse(json['price_date']! as String),
    price: MicroNumber(json['price']! as int),
    byHand: json['source'] != 'auto',
  );

  final String investmentId;

  /// A local date at midnight.
  final DateTime date;
  final MicroNumber price;
  final bool byHand;
}

/// A change of the price of a day, as it was kept: [before] is null when
/// that day had no price, [after] when the price was deleted.
@immutable
class PriceChange {
  const new({
    required this.at,
    this.before,
    this.beforeByHand = true,
    this.after,
    this.afterByHand = true,
  });

  factory fromJson(Map<String, Object?> json) => PriceChange(
    at: DateTime.parse(json['changed_at']! as String).toLocal(),
    before: _micros(json['old_price']),
    beforeByHand: json['old_source'] != 'auto',
    after: _micros(json['new_price']),
    afterByHand: json['new_source'] != 'auto',
  );

  final DateTime at;
  final MicroNumber? before;
  final bool beforeByHand;
  final MicroNumber? after;
  final bool afterByHand;
}

/// A day of the history of the prices (`investment_price_history`).
@immutable
class PriceDay {
  const new({
    required this.date,
    this.price,
    this.byHand = true,
    this.change,
    this.changeBp,
    this.changes = const [],
  });

  /// A price without its history: what the device has without network.
  new of(InvestmentPrice price)
    : this(date: price.date, price: price.price, byHand: price.byHand);

  factory fromJson(Map<String, Object?> json) => PriceDay(
    date: DateTime.parse(json['price_date']! as String),
    price: _micros(json['price']),
    byHand: json['source'] != 'auto',
    change: _micros(json['change']),
    changeBp: json['change_bp'] as int?,
    changes: [
      for (final row in json['changes']! as List<Object?>)
        PriceChange.fromJson(row! as Map<String, Object?>),
    ],
  );

  /// A local date at midnight.
  final DateTime date;

  /// Null when it was deleted.
  final MicroNumber? price;
  final bool byHand;

  /// The difference from the price in use before this one, and its basis
  /// points; null for the first price.
  final MicroNumber? change;
  final int? changeBp;

  /// The changes of this day, the oldest first.
  final List<PriceChange> changes;
}

MicroNumber? _micros(Object? value) =>
    value == null ? null : MicroNumber(value as int);

/// The investments not archived, together (`my_investments_total`).
typedef InvestmentsTotal = ({int valueCents, int gainCents, int? gainBp});

/// Everything the screens of the investments show, as read once. It keeps
/// the rows as they came: they are also the snapshot of the device.
@immutable
class InvestmentsData {
  new(this._rows)
    : investments = [
        for (final row in _list(_rows, 'investments')) Investment.fromJson(row),
      ],
      operations = [
        for (final row in _list(_rows, 'operations'))
          InvestmentOperation.fromJson(row),
      ],
      prices = [
        for (final row in _list(_rows, 'prices')) InvestmentPrice.fromJson(row),
      ],
      plans = [
        for (final row in _list(_rows, 'plans')) InvestmentPlan.fromJson(row),
      ],
      payments = [
        for (final row in _list(_rows, 'payments')) PlanPayment.fromJson(row),
      ],
      open = {
        for (final row in _list(_rows, 'open'))
          row['operation_id']! as String: OpenOperation.fromJson(row),
      };

  static Iterable<Map<String, Object?>> _list(
    Map<String, Object?> rows,
    String key,
  ) =>
      // A snapshot saved before the savings plans does not have their rows.
      (rows[key] as List<Object?>? ?? const []).cast<Map<String, Object?>>();

  final Map<String, Object?> _rows;

  /// Every own investment, archived ones too, by name.
  final List<Investment> investments;

  /// The operations not deleted, the most recent first.
  final List<InvestmentOperation> operations;

  /// The prices in use, the most recent first.
  final List<InvestmentPrice> prices;

  /// The savings plans not removed, one at most for an investment.
  final List<InvestmentPlan> plans;

  /// The payments of the plans that wait for the owner, the oldest first.
  final List<PlanPayment> payments;

  /// The operations with something to complete, by id.
  final Map<String, OpenOperation> open;

  InvestmentsTotal get total {
    final row = _rows['total']! as Map<String, Object?>;
    return (
      valueCents: row['value_cents']! as int,
      gainCents: row['gain_cents']! as int,
      gainBp: row['gain_bp'] as int?,
    );
  }

  List<Investment> get active => [
    for (final one in investments)
      if (!one.archived) one,
  ];

  List<Investment> get archived => [
    for (final one in investments)
      if (one.archived) one,
  ];

  Investment? investment(String id) {
    for (final one in investments) {
      if (one.id == id) return one;
    }
    return null;
  }

  Investment? withIsin(String isin) {
    for (final one in investments) {
      if (one.isin == isin) return one;
    }
    return null;
  }

  List<InvestmentOperation> operationsOf(String id) => [
    for (final one in operations)
      if (one.investmentId == id) one,
  ];

  InvestmentPlan? planOf(String id) {
    for (final one in plans) {
      if (one.investmentId == id) return one;
    }
    return null;
  }

  List<PlanPayment> paymentsOf(String id) => [
    for (final one in payments)
      if (one.investmentId == id) one,
  ];

  /// The operation linked to the line [lineId] of a movement.
  InvestmentOperation? operationOfLine(String lineId) {
    for (final one in operations) {
      if (one.lineId == lineId) return one;
    }
    return null;
  }

  List<InvestmentPrice> pricesOf(String id) => [
    for (final one in prices)
      if (one.investmentId == id) one,
  ];

  /// The price the gain of the year of [today] starts from: the last one up
  /// to 31 December.
  InvestmentPrice? yearStartPrice(String id, DateTime today) {
    for (final one in pricesOf(id)) {
      if (one.date.year < today.year) return one;
    }
    return null;
  }

  Map<String, Object?> toJson() => _rows;
}
