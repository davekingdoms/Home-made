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
            'amount_cents, fees_cents, line_id, link_origin, plan_id, '
            'plan_due_date, version',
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
      _client
          .from('investment_plans')
          .select(
            'id, investment_id, account_id, amount_cents, fees_cents, '
            'every_months, day_of_month, start_date, end_date, auto_link, '
            'suspended_at, version',
          )
          .isFilter('closed_at', null)
          .retry(enabled: false),
      _client
          .rpc<Object?>(
            'my_investment_plans',
            params: {'today': isoDate(today)},
          )
          .retry(enabled: false),
      _client
          .rpc<Object?>('my_plan_payments', params: {'today': isoDate(today)})
          .retry(enabled: false),
      _client.rpc<Object?>('my_open_operations').retry(enabled: false),
      _client.rpc<Object?>('my_auto_prices').retry(enabled: false),
    ]);
    final [
      investments,
      numbers,
      total,
      operations,
      prices,
      plans,
      dueDates,
      payments,
      open,
      autoPrices,
    ] = [
      for (final result in results)
        (result! as List<Object?>).cast<Map<String, Object?>>(),
    ];
    final numbersOf = {for (final row in numbers) row['investment_id']: row};
    final autoOf = {for (final row in autoPrices) row['investment_id']: row};
    final dueDateOf = {
      for (final row in dueDates) row['plan_id']: row['next_due_date'],
    };
    return InvestmentsData({
      'investments': [
        for (final row in investments)
          // One added between the two reads waits for the next one.
          if (numbersOf[row['id']] case final numbers?)
            {...numbers, ...?autoOf[row['id']], ...row},
      ],
      'operations': operations,
      'prices': prices,
      'total': total.single,
      'plans': [
        for (final row in plans)
          {...row, 'next_due_date': dueDateOf[row['id']]},
      ],
      'payments': payments,
      'open': open,
    });
  }

  @override
  Future<List<PriceDay>> readPriceHistory(String id) async {
    final days = await _client
        .rpc<Object?>('investment_price_history', params: {'investment_id': id})
        .retry(enabled: false);
    return [
      for (final day in days! as List<Object?>)
        PriceDay.fromJson(day! as Map<String, Object?>),
    ];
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
    bool linkDismissed = false,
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
      // The movement and the plan go with a new one only.
      if (isNew) ...{
        'line_id': ?operation.lineId,
        if (linkDismissed) 'link_dismissed': true,
        if (operation.planDueDate case final dueDate?) ...{
          'plan_id': operation.planId,
          'plan_due_date': isoDate(dueDate),
        },
      },
    },
  });

  @override
  Future<List<MovementCandidate>> lineCandidates({
    required OperationKind kind,
    required int amountCents,
    required DateTime date,
  }) async => MovementCandidate.listOf(
    await _client
        .rpc<Object?>(
          'investment_line_candidates',
          params: {
            'kind': kind.key,
            'amount_cents': amountCents,
            'operation_date': isoDate(date),
          },
        )
        .retry(enabled: false),
  );

  @override
  Future<OpResult> linkOperation({
    required String id,
    required int version,
    required String lineId,
  }) => _call('link_investment_operation', {
    'operation_id': id,
    'version': version,
    'line_id': lineId,
  });

  @override
  Future<OpResult> unlinkOperation({
    required String id,
    required int version,
  }) => _call('unlink_investment_operation', {
    'operation_id': id,
    'version': version,
  });

  @override
  Future<OpResult> savePlan(
    InvestmentPlan plan, {
    required bool isNew,
    String? successorId,
  }) => _call('save_investment_plan', {
    'plan': {
      'id': plan.id,
      'version': isNew ? null : plan.version,
      'investment_id': plan.investmentId,
      'account_id': plan.accountId,
      'amount_cents': plan.amountCents,
      'fees_cents': plan.feesCents,
      'every_months': plan.everyMonths,
      'day_of_month': plan.dayOfMonth,
      'start_date': isoDate(plan.startDate),
      'end_date': switch (plan.endDate) {
        final day? => isoDate(day),
        null => null,
      },
      'auto_link': plan.autoLink,
      'suspended': plan.suspended,
      'successor_id': successorId,
    },
  });

  @override
  Future<OpResult> deletePlan({required String id, required int version}) =>
      _call('delete_investment_plan', {'plan_id': id, 'version': version});

  @override
  Future<OpResult> skipPayment({
    required String planId,
    required DateTime dueDate,
    required bool skipped,
  }) => _call('skip_plan_payment', {
    'plan_id': planId,
    'due_date': isoDate(dueDate),
    'skipped': skipped,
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

  @override
  Future<OpResult> startAutoPrice(String id) async {
    try {
      await _client.functions.invoke(
        'fund-prices',
        body: {'investment_id': id},
      );
      return const OpResult(status: 'ok');
    } on FunctionException catch (error) {
      // An answer of the server: with its key, or without one.
      return OpResult(
        status: 'error',
        error: switch (error.details) {
          {'error': final String key} => key,
          _ => null,
        },
      );
    }
  }

  @override
  Future<OpResult> stopAutoPrice(String id) =>
      _call('stop_auto_price', {'investment_id': id});

  @override
  Future<OpResult> resolveAutoPrice({
    required String id,
    required DateTime date,
    required bool accepted,
  }) => _call('resolve_auto_price', {
    'investment_id': id,
    'price_date': isoDate(date),
    'accepted': accepted,
  });

  /// Safe to send again: the ids come from the device.
  Future<OpResult> _call(String name, Map<String, Object?> params) async =>
      OpResult.fromJson(
        await _client.rpc<Map<String, Object?>>(name, params: params),
      );
}
