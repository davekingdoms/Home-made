import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investments_repository.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [InvestmentsRepository] on the tables and the functions of
/// `docs/spec/schema.md`, section 11, under the policies of the signed-in
/// user.
class SupabaseInvestmentsRepository implements InvestmentsRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// Rows read at most of operations and of prices, the most recent first.
  static const rowLimit = 1000;

  @override
  Future<InvestmentsData> read(DateTime today) async {
    // Nothing is retried: without network the screens show what they have.
    final results = await Future.wait<Object?>([
      _client
          .from('investments')
          .select('id, name, isin, asset_class, archived_at, version')
          .order('name')
          .order('id')
          .retry(enabled: false),
      _client
          .rpc<Object?>('my_investments', params: {'today': isoDate(today)})
          .retry(enabled: false),
      _client.rpc<Object?>('my_investments_total').retry(enabled: false),
      _client
          .from('investment_operations')
          .select(
            'id, investment_id, kind, operation_date, quantity, '
            'amount_cents, fees_cents, version',
          )
          .isFilter('deleted_at', null)
          .order('operation_date', ascending: false)
          .order('created_at', ascending: false)
          .limit(rowLimit)
          .retry(enabled: false),
      _client
          .from('investment_prices')
          .select('investment_id, price_date, price, source')
          .not('confirmed_at', 'is', null)
          .order('price_date', ascending: false)
          .limit(rowLimit)
          .retry(enabled: false),
    ]);
    final [investments, numbers, total, operations, prices] = [
      for (final result in results)
        (result! as List<Object?>).cast<Map<String, Object?>>(),
    ];
    final numbersOf = {for (final row in numbers) row['investment_id']: row};
    return InvestmentsData({
      'investments': [
        for (final row in investments)
          // One added between the two reads waits for the next one.
          if (numbersOf[row['id']] case final numbers?) {...numbers, ...row},
      ],
      'operations': operations,
      'prices': prices,
      'total': total.single,
    });
  }

  @override
  Future<OpResult> createInvestment({
    required String id,
    required String name,
    required AssetClass assetClass,
    String? isin,
    InvestmentOperation? opening,
    List<InvestmentPrice> prices = const [],
  }) => _call('save_investment', {
    'investment': {
      'id': id,
      'version': null,
      'name': name,
      'isin': isin,
      'asset_class': assetClass.key,
      'archived': false,
      'opening': opening == null
          ? null
          : {
              'id': opening.id,
              'operation_date': isoDate(opening.date),
              'quantity': opening.shares!.micros,
              'amount_cents': opening.amountCents,
            },
      'prices': [
        for (final price in prices)
          {'price_date': isoDate(price.date), 'price': price.price.micros},
      ],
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
  }) => _call('save_investment', {
    'investment': {
      'id': id,
      'version': version,
      'name': name,
      'isin': isin,
      'asset_class': assetClass.key,
      'archived': archived,
    },
  });

  @override
  Future<OpResult> saveOperation(
    InvestmentOperation operation, {
    required bool isNew,
    MicroNumber? price,
  }) => _call('save_investment_operation', {
    'operation': {
      'id': operation.id,
      'version': isNew ? null : operation.version,
      'investment_id': operation.investmentId,
      'kind': operation.kind.key,
      'operation_date': isoDate(operation.date),
      'quantity': operation.shares?.micros,
      'amount_cents': operation.amountCents,
      'fees_cents': operation.feesCents,
      'price': price?.micros,
    },
  });

  @override
  Future<OpResult> deleteOperation({
    required String id,
    required int version,
  }) => _call('delete_investment_operation', {
    'operation_id': id,
    'version': version,
  });

  @override
  Future<OpResult> savePrices(List<PriceEntry> prices) =>
      _call('save_investment_prices', {
        'prices': [
          for (final (:investmentId, :date, :price) in prices)
            {
              'investment_id': investmentId,
              'price_date': isoDate(date),
              'price': price?.micros,
            },
        ],
      });

  /// Safe to send again: the ids come from the device.
  Future<OpResult> _call(String name, Map<String, Object?> params) async =>
      OpResult.fromJson(
        await _client.rpc<Map<String, Object?>>(name, params: params),
      );
}
