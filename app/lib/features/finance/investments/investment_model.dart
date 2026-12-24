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
  });

  /// From the row of `investments` and the one of `my_investments`, in one
  /// map; the snapshot has the same shape.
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
  });

  factory fromJson(Map<String, Object?> json) => InvestmentOperation(
    id: json['id']! as String,
    investmentId: json['investment_id']! as String,
    kind: OperationKind.of(json['kind']! as String),
    date: DateTime.parse(json['operation_date']! as String),
    shares: _micro(json['quantity']),
    amountCents: json['amount_cents']! as int,
    feesCents: json['fees_cents']! as int,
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
    version: version,
  );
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
      ];

  static Iterable<Map<String, Object?>> _list(
    Map<String, Object?> rows,
    String key,
  ) => (rows[key]! as List<Object?>).cast<Map<String, Object?>>();

  final Map<String, Object?> _rows;

  /// Every own investment, archived ones too, by name.
  final List<Investment> investments;

  /// The operations not deleted, the most recent first.
  final List<InvestmentOperation> operations;

  /// The prices in use, the most recent first.
  final List<InvestmentPrice> prices;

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
