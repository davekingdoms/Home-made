import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investments_repository.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/household/household_dates.dart';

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
  'price_source': price == null ? null : 'manual',
  'value_cents': value,
  'gain_cents': value - cost,
  'gain_bp': gainBp,
  'year_gain_cents': yearGain,
  'year_gain_bp': yearGainBp,
  'realized_cents': realized,
  'weight_bp': weightBp,
};

/// The rows of an operation of the investment `f1`.
Map<String, Object?> operationRow({
  String id = 'o1',
  String kind = 'opening',
  String date = '2031-01-01',
  int? quantity = 250000000,
  int amount = 200000,
  int fees = 0,
}) => {
  'id': id,
  'investment_id': 'f1',
  'kind': kind,
  'operation_date': date,
  'quantity': quantity,
  'amount_cents': amount,
  'fees_cents': fees,
  'version': 1,
};

/// No investments.
InvestmentsData noInvestments() => investmentsOf(const []);

InvestmentsData investmentsOf(
  List<Map<String, Object?>> investments, {
  List<Map<String, Object?>> operations = const [],
  List<Map<String, Object?>> prices = const [],
}) {
  final active = investments.where((row) => row['archived_at'] == null);
  int sum(String key) => active.fold(0, (sum, row) => sum + (row[key]! as int));
  final cost = sum('cost_cents');
  final gain = sum('value_cents') - cost;
  return InvestmentsData({
    'investments': investments,
    'operations': operations,
    'prices': prices,
    'total': {
      'value_cents': cost + gain,
      'gain_cents': gain,
      'gain_bp': cost == 0 ? null : (gain * 10000 / cost).round(),
    },
  });
}

/// Two invented funds, one up and one down.
InvestmentsData twoFunds() => investmentsOf(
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
  operations: [operationRow()],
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
  }) => _write({
    'operation': operation.kind.key,
    'id': operation.id,
    'new': isNew,
    'date': isoDate(operation.date),
    'shares': operation.shares?.micros,
    'amount': operation.amountCents,
    'fees': operation.feesCents,
    'price': price?.micros,
  });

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
}
