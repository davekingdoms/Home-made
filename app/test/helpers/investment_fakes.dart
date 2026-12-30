import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investments_repository.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/household/household_dates.dart';

import 'finance_fakes.dart';

/// The rows of an invented investment, as Supabase answers them.
Map<String, Object?> investmentRow({
  String id = 'f1',
  String name = 'Fondo Azionario Esempio',
  String? isin = 'ZZ0000000016',
  String assetClass = 'equity',
  bool archived = false,
  int quantity = 250000000,
  int? averagePrice = 8000000,
  int cost = 200000,
  int pending = 0,
  int? price = 8400000,
  String? priceDate = '2031-02-11',
  int value = 210000,
  int? gainBp = 500,
  int? yearGain = 5000,
  int? yearGainBp = 244,
  int realized = 0,
  int? weightBp = 2100,
  bool automatic = false,
  Map<String, Object?> auto = const {},
}) => {
  'id': id,
  'name': name,
  'isin': isin,
  'asset_class': assetClass,
  'archived_at': archived ? '2031-03-01T10:00:00Z' : null,
  'version': 1,
  'quantity': quantity,
  'average_price': averagePrice,
  'cost_cents': cost,
  'pending_cents': pending,
  'price': price,
  'price_date': priceDate,
  'price_source': price == null
      ? null
      : automatic
      ? 'auto'
      : 'manual',
  'value_cents': value,
  'gain_cents': value - cost,
  'gain_bp': gainBp,
  'year_gain_cents': yearGain,
  'year_gain_bp': yearGainBp,
  'realized_cents': realized,
  'weight_bp': weightBp,
  ...auto,
};

/// The automatic price of an investment, as `my_auto_prices` answers it.
Map<String, Object?> autoRow({
  bool available = true,
  bool enabled = true,
  String? checkedAt = '2031-02-12T06:00:00Z',
  String? error,
  int? waiting,
  String? waitingDate,
}) => {
  'auto_available': available,
  'auto_enabled': enabled,
  'auto_checked_at': enabled ? checkedAt : null,
  'auto_error': error,
  'waiting_price': waiting,
  'waiting_date': waitingDate,
};

/// The rows of an operation of the investment `f1`.
Map<String, Object?> operationRow({
  String id = 'o1',
  String kind = 'opening',
  String date = '2031-01-01',
  int? quantity = 250000000,
  int amount = 200000,
  int fees = 0,
  String? lineId,
  bool automatic = false,
  String? planId,
  String? planDueDate,
}) => {
  'id': id,
  'investment_id': 'f1',
  'kind': kind,
  'operation_date': date,
  'quantity': quantity,
  'amount_cents': amount,
  'fees_cents': fees,
  'line_id': lineId,
  'link_origin': lineId == null
      ? null
      : automatic
      ? 'auto'
      : 'manual',
  'plan_id': planId,
  'plan_due_date': planDueDate,
  'version': 1,
};

/// The rows of a savings plan of the investment `f1`, from Banca Uno.
Map<String, Object?> planRow({
  String accountId = bankId,
  int amount = 10000,
  int fees = 200,
  int everyMonths = 1,
  int day = 10,
  String start = '2031-01-10',
  String? end,
  bool autoLink = true,
  bool suspended = false,
  String? next = '2031-03-10',
}) => {
  'id': 'p1',
  'investment_id': 'f1',
  'account_id': accountId,
  'amount_cents': amount,
  'fees_cents': fees,
  'every_months': everyMonths,
  'day_of_month': day,
  'start_date': start,
  'end_date': end,
  'auto_link': autoLink,
  'suspended_at': suspended ? '2031-02-01T10:00:00Z' : null,
  'next_due_date': next,
  'version': 4,
};

/// The row of a movement that can be linked.
Map<String, Object?> candidateRow(
  String transactionId, {
  required String date,
}) => {
  'line_id': 'line-$transactionId',
  'transaction_id': transactionId,
  'movement_date': date,
};

/// The row of a payment of the plan of [planRow] that waits.
Map<String, Object?> paymentRow({
  String due = '2031-02-10',
  String status = 'missing',
  List<Map<String, Object?>> candidates = const [],
}) => {
  'plan_id': 'p1',
  'investment_id': 'f1',
  'due_date': due,
  'amount_cents': 10000,
  'fees_cents': 200,
  'status': status,
  'candidates': candidates,
};

/// The row of what the operation [id] still waits for.
Map<String, Object?> openRow(
  String id, {
  int? estimate,
  List<Map<String, Object?>> candidates = const [],
}) => {
  'operation_id': id,
  'estimated_quantity': estimate,
  'candidates': candidates,
};

/// No investments.
InvestmentsData noInvestments() => investmentsOf(const []);

InvestmentsData investmentsOf(
  List<Map<String, Object?>> investments, {
  List<Map<String, Object?>> operations = const [],
  List<Map<String, Object?>> prices = const [],
  List<Map<String, Object?>> plans = const [],
  List<Map<String, Object?>> payments = const [],
  List<Map<String, Object?>> open = const [],
}) {
  final active = investments.where((row) => row['archived_at'] == null);
  int sum(String key) => active.fold(0, (sum, row) => sum + (row[key]! as int));
  final cost = sum('cost_cents');
  final gain = sum('value_cents') - cost;
  return InvestmentsData({
    'investments': investments,
    'operations': operations,
    'prices': prices,
    'plans': plans,
    'payments': payments,
    'open': open,
    'total': {
      'value_cents': cost + gain,
      'gain_cents': gain,
      'gain_bp': cost == 0 ? null : (gain * 10000 / cost).round(),
    },
  });
}

/// Two invented funds, one up and one down.
InvestmentsData twoFunds({
  List<Map<String, Object?>>? operations,
  List<Map<String, Object?>> plans = const [],
  List<Map<String, Object?>> payments = const [],
  List<Map<String, Object?>> open = const [],
}) => investmentsOf(
  [
    investmentRow(),
    investmentRow(
      id: 'f2',
      name: 'Fondo Obbligazionario Esempio',
      isin: null,
      assetClass: 'bond',
      quantity: 300000000,
      averagePrice: 5100000,
      cost: 153000,
      price: 5000000,
      value: 150000,
      gainBp: -196,
      yearGain: null,
      yearGainBp: null,
      weightBp: 1500,
    ),
  ],
  operations: operations ?? [operationRow()],
  plans: plans,
  payments: payments,
  open: open,
  prices: [
    {
      'investment_id': 'f1',
      'price_date': '2031-02-11',
      'price': 8400000,
      'source': 'manual',
    },
    {
      'investment_id': 'f1',
      'price_date': '2030-12-31',
      'price': 8200000,
      'source': 'manual',
    },
  ],
);

/// A change of a price, as `investment_price_history` answers it.
Map<String, Object?> priceChangeRow(
  String at, {
  int? before,
  int? after,
  bool automaticBefore = false,
  bool automaticAfter = false,
}) => {
  'old_price': before,
  'old_source': before == null
      ? null
      : automaticBefore
      ? 'auto'
      : 'manual',
  'new_price': after,
  'new_source': after == null
      ? null
      : automaticAfter
      ? 'auto'
      : 'manual',
  'changed_at': at,
};

/// A day of the history of the prices.
Map<String, Object?> priceDayRow(
  String date, {
  int? price,
  bool automatic = false,
  int? change,
  int? changeBp,
  List<Map<String, Object?>> changes = const [],
}) => {
  'price_date': date,
  'price': price,
  'source': price == null
      ? null
      : automatic
      ? 'auto'
      : 'manual',
  'change': change,
  'change_bp': changeBp,
  'changes': changes,
};

/// Invented days: an automatic price, one corrected, one deleted, the first.
List<Map<String, Object?>> priceDays() => [
  priceDayRow(
    '2031-02-11',
    price: 8400000,
    automatic: true,
    change: -100000,
    changeBp: -118,
    changes: [
      priceChangeRow(
        '2031-02-12T12:00:00Z',
        after: 8400000,
        automaticAfter: true,
      ),
    ],
  ),
  priceDayRow(
    '2031-02-10',
    price: 8500000,
    change: 300000,
    changeBp: 366,
    changes: [
      priceChangeRow(
        '2031-02-10T12:00:00Z',
        after: 8050000,
        automaticAfter: true,
      ),
      priceChangeRow(
        '2031-02-11T12:00:00Z',
        before: 8050000,
        automaticBefore: true,
        after: 8500000,
      ),
    ],
  ),
  priceDayRow(
    '2031-01-15',
    changes: [
      priceChangeRow('2031-01-15T12:00:00Z', after: 82000000),
      priceChangeRow('2031-01-16T12:00:00Z', before: 82000000),
    ],
  ),
  priceDayRow(
    '2030-12-31',
    price: 8200000,
    changes: [priceChangeRow('2031-01-02T12:00:00Z', after: 8200000)],
  ),
];

/// The investments in memory: it answers [data] and keeps the calls of the
/// writes, in order, as maps.
class FakeInvestmentsRepository implements InvestmentsRepository {
  new([InvestmentsData? data]) : data = data ?? noInvestments();

  InvestmentsData data;

  /// When set, [read] throws it.
  Exception? error;

  /// When set, every write throws it.
  Exception? writeError;

  /// What the writes answer.
  OpResult result = const OpResult(status: 'ok', version: 2);

  /// The movements [lineCandidates] finds.
  List<MovementCandidate> candidates = const [];

  /// The calls of [lineCandidates]: "buy 10000 2031-02-12".
  final searches = <String>[];

  /// The days [readPriceHistory] answers, as the server does; null answers
  /// the prices of [data], each written once.
  List<Map<String, Object?>>? history;

  final reads = <DateTime>[];
  final writes = <Map<String, Object?>>[];

  Future<OpResult> _write(Map<String, Object?> call) async {
    writes.add(call);
    if (writeError case final error?) throw error;
    return result;
  }

  @override
  Future<InvestmentsData> read(DateTime today) async {
    reads.add(today);
    if (error case final error?) throw error;
    return data;
  }

  @override
  Future<List<PriceDay>> readPriceHistory(String id) async {
    if (error case final error?) throw error;
    return history?.map(PriceDay.fromJson).toList() ??
        data.pricesOf(id).map(PriceDay.of).toList();
  }

  @override
  Future<OpResult> createInvestment({
    required String id,
    required String name,
    required AssetClass assetClass,
    String? isin,
    InvestmentOperation? opening,
    List<InvestmentPrice> prices = const [],
  }) => _write({
    'create': name,
    'id': id,
    'isin': isin,
    'class': assetClass.key,
    'shares': opening?.shares?.micros,
    'cost': opening?.amountCents,
    'prices': {
      for (final price in prices) isoDate(price.date): price.price.micros,
    },
  });

  @override
  Future<OpResult> updateInvestment({
    required String id,
    required int version,
    required String name,
    required AssetClass assetClass,
    required bool archived,
    String? isin,
  }) => _write({
    'update': id,
    'version': version,
    'name': name,
    'isin': isin,
    'class': assetClass.key,
    'archived': archived,
  });

  @override
  Future<OpResult> saveOperation(
    InvestmentOperation operation, {
    required bool isNew,
    MicroNumber? price,
    bool linkDismissed = false,
  }) => _write({
    'operation': operation.kind.key,
    'id': operation.id,
    'new': isNew,
    'date': isoDate(operation.date),
    'shares': operation.shares?.micros,
    'amount': operation.amountCents,
    'fees': operation.feesCents,
    'price': price?.micros,
    if (isNew) ...{
      'line': ?operation.lineId,
      if (linkDismissed) 'dismissed': true,
      if (operation.planDueDate case final day?)
        'payment': '${operation.planId} ${isoDate(day)}',
    },
  });

  @override
  Future<List<MovementCandidate>> lineCandidates({
    required OperationKind kind,
    required int amountCents,
    required DateTime date,
  }) async {
    searches.add('${kind.key} $amountCents ${isoDate(date)}');
    return candidates;
  }

  @override
  Future<OpResult> linkOperation({
    required String id,
    required int version,
    required String lineId,
  }) => _write({'link': id, 'version': version, 'line': lineId});

  @override
  Future<OpResult> unlinkOperation({
    required String id,
    required int version,
  }) => _write({'unlink': id, 'version': version});

  @override
  Future<OpResult> savePlan(
    InvestmentPlan plan, {
    required bool isNew,
    String? successorId,
  }) => _write({
    'plan': plan.id,
    'new': isNew,
    'version': plan.version,
    'account': plan.accountId,
    'amount': plan.amountCents,
    'fees': plan.feesCents,
    'every': plan.everyMonths,
    'day': plan.dayOfMonth,
    'start': isoDate(plan.startDate),
    'end': switch (plan.endDate) {
      final day? => isoDate(day),
      null => null,
    },
    'auto': plan.autoLink,
    'suspended': plan.suspended,
    'successor': successorId,
  });

  @override
  Future<OpResult> deletePlan({required String id, required int version}) =>
      _write({'delete plan': id, 'version': version});

  @override
  Future<OpResult> skipPayment({
    required String planId,
    required DateTime dueDate,
    required bool skipped,
  }) => _write({'skip': '$planId ${isoDate(dueDate)}', 'skipped': skipped});

  @override
  Future<OpResult> deleteOperation({
    required String id,
    required int version,
  }) => _write({'delete': id, 'version': version});

  @override
  Future<OpResult> savePrices(List<PriceEntry> prices) => _write({
    'prices': [
      for (final (:investmentId, :date, :price) in prices)
        '$investmentId ${isoDate(date)} ${price?.micros}',
    ],
  });

  @override
  Future<OpResult> startAutoPrice(String id) => _write({'auto on': id});

  @override
  Future<OpResult> stopAutoPrice(String id) => _write({'auto off': id});

  @override
  Future<OpResult> resolveAutoPrice({
    required String id,
    required DateTime date,
    required bool accepted,
  }) => _write({'resolve': '$id ${isoDate(date)}', 'accepted': accepted});
}
