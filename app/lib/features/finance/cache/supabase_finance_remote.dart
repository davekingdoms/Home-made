import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [FinanceRemote] on the tables and the functions of `docs/spec/schema.md`,
/// under the policies of the signed-in user. Nothing is retried: without
/// network the cache stays as it is.
class SupabaseFinanceRemote implements FinanceRemote {
  const new(this._client);

  final SupabaseClient _client;

  /// Rows of one page: the most Supabase gives in one answer.
  static const pageSize = 1000;

  /// Ids in one filter, so that the address stays short.
  static const idsPerRead = 100;

  static const _lineColumns =
      'id, transaction_id, position, amount_cents, kind, category_id, '
      'excluded_from_budget, deductible_730, movement_date, counterparty, '
      'paid_by_member_id, transfer_id, settlement_id, installment_plan_id, '
      'deleted_at, created_at, updated_at';

  @override
  Future<FinanceBasics> readBasics() async {
    final results = await Future.wait<Object?>([
      _client.rpc<Object?>('current_member_id').retry(enabled: false),
      _client
          .from('households')
          .select('start_date')
          .maybeSingle()
          .retry(enabled: false),
      _client
          .from('members')
          .select(
            'id, start_date, left_at, '
            'profile:profiles!members_user_id_fkey(display_name)',
          )
          .retry(enabled: false),
      // The policies show the own ones only.
      _client
          .from('accounts')
          .select('id, kind, display_name, archived_at')
          .retry(enabled: false),
      _client
          .from('categories')
          .select('id, parent_id, name, kind, scope, archived_at')
          .retry(enabled: false),
      _client
          .from('tags')
          .select('id, name, scope, archived_at')
          .retry(enabled: false),
      _client
          .from('installment_plans')
          .select(
            'id, account_id, merchant, total_cents, installments_count, '
            'purchase_date, installments_before_start, category_id, status',
          )
          .isFilter('deleted_at', null)
          .retry(enabled: false),
      _client.rpc<Object?>('unclassified_count').retry(enabled: false),
    ]);
    final [
      memberId,
      household,
      members,
      accounts,
      categories,
      tags,
      plans,
      unclassified,
    ] = results;
    final startDate = switch (household) {
      {'start_date': final String date} => date,
      _ => throw StateError('no household for the signed-in user'),
    };
    if (memberId is! String) {
      throw StateError('no member for the signed-in user');
    }
    final ownAccounts = [for (final row in _rows(accounts)) _account(row)];
    final ownIds = {for (final account in ownAccounts) account.id};
    return FinanceBasics(
      memberId: memberId,
      householdStartDate: startDate,
      members: [for (final row in _rows(members)) _member(row)],
      accounts: ownAccounts,
      categories: [for (final row in _rows(categories)) _category(row)],
      tags: [for (final row in _rows(tags)) _tag(row)],
      // Also the plans where the own member has a weight are visible: only
      // the ones of the own accounts count here.
      plans: [
        for (final row in _rows(plans))
          if (ownIds.contains(row['account_id'])) _plan(row),
      ],
      unclassified: unclassified! as int,
    );
  }

  @override
  Future<List<CachedTransaction>> readTransactions({
    required String from,
    String? changedSince,
  }) async => [
    for (final row in await _pages(
      'transactions',
      'id, account_id, paid_by_member_id, movement_date, amount_cents, '
          'currency, description, counterparty, installment_plan_id, '
          'deleted_at, created_at, updated_at',
      (query) => _changed(query.gte('movement_date', from), changedSince),
    ))
      CachedTransaction(
        id: row['id']! as String,
        accountId: row['account_id'] as String?,
        paidByMemberId: row['paid_by_member_id']! as String,
        movementDate: row['movement_date']! as String,
        amountCents: row['amount_cents']! as int,
        currency: row['currency']! as String,
        description: row['description'] as String?,
        counterparty: row['counterparty'] as String?,
        installmentPlanId: row['installment_plan_id'] as String?,
        deletedAt: row['deleted_at'] as String?,
        createdAt: row['created_at']! as String,
        updatedAt: row['updated_at']! as String,
      ),
  ];

  @override
  Future<List<CachedLine>> readLines({
    required String from,
    String? changedSince,
  }) async => [
    for (final row in await _pages(
      'transaction_lines',
      _lineColumns,
      (query) => _changed(query.gte('movement_date', from), changedSince),
    ))
      _line(row),
  ];

  @override
  Future<List<CachedLine>> readLinesById(List<String> ids) async {
    final lines = <CachedLine>[];
    for (var start = 0; start < ids.length; start += idsPerRead) {
      final chunk = ids.sublist(
        start,
        start + idsPerRead > ids.length ? ids.length : start + idsPerRead,
      );
      final rows = await _client
          .from('transaction_lines')
          .select(_lineColumns)
          .inFilter('id', chunk)
          .retry(enabled: false);
      lines.addAll(rows.map(_line));
    }
    return lines;
  }

  @override
  Future<List<String>> readVisibleLineIds({required String from}) async => [
    for (final row in await _pages(
      'transaction_lines',
      'id',
      (query) => query.gte('movement_date', from).isFilter('deleted_at', null),
    ))
      row['id']! as String,
  ];

  @override
  Future<List<CachedShare>> readShares() async => [
    for (final row in await _pages(
      'line_shares',
      'line_id, member_id, weight, amount_cents',
      (query) => query,
      orderBy: 'line_id,member_id',
    ))
      CachedShare(
        lineId: row['line_id']! as String,
        memberId: row['member_id']! as String,
        weight: '${row['weight']}',
        amountCents: row['amount_cents']! as int,
      ),
  ];

  @override
  Future<List<CachedTransfer>> readTransfers({String? changedSince}) async => [
    for (final row in await _pages(
      'transfers',
      'id, from_account_id, to_account_id, origin, deleted_at, updated_at',
      (query) => _changed(query, changedSince),
    ))
      CachedTransfer(
        id: row['id']! as String,
        fromAccountId: row['from_account_id']! as String,
        toAccountId: row['to_account_id']! as String,
        origin: row['origin']! as String,
        deletedAt: row['deleted_at'] as String?,
        updatedAt: row['updated_at']! as String,
      ),
  ];

  @override
  Future<List<CachedSettlement>> readSettlements({
    String? changedSince,
  }) async => [
    for (final row in await _pages(
      'settlements',
      'id, origin, deleted_at, updated_at',
      (query) => _changed(query, changedSince),
    ))
      CachedSettlement(
        id: row['id']! as String,
        origin: row['origin']! as String,
        deletedAt: row['deleted_at'] as String?,
        updatedAt: row['updated_at']! as String,
      ),
  ];

  /// Every row of [table] that [filter] keeps, page after page in the order
  /// of [orderBy].
  Future<List<Map<String, dynamic>>> _pages(
    String table,
    String columns,
    PostgrestFilterBuilder<List<Map<String, dynamic>>> Function(
      PostgrestFilterBuilder<List<Map<String, dynamic>>> query,
    )
    filter, {
    String orderBy = 'id',
  }) async {
    final rows = <Map<String, dynamic>>[];
    while (true) {
      var query = filter(_client.from(table).select(columns))
          .order(orderBy.split(',').first, ascending: true);
      for (final column in orderBy.split(',').skip(1)) {
        query = query.order(column, ascending: true);
      }
      final page = await query
          .range(rows.length, rows.length + pageSize - 1)
          .retry(enabled: false);
      rows.addAll(page);
      if (page.length < pageSize) return rows;
    }
  }

  /// [query] limited to the rows changed since [since], deleted ones
  /// included; without it, to the rows that are not deleted.
  static PostgrestFilterBuilder<T> _changed<T>(
    PostgrestFilterBuilder<T> query,
    String? since,
  ) => since == null
      ? query.isFilter('deleted_at', null)
      : query.gte('updated_at', since);

  static List<Map<String, dynamic>> _rows(Object? rows) =>
      (rows! as List<Object?>).cast<Map<String, dynamic>>();

  static CachedLine _line(Map<String, dynamic> row) => CachedLine(
    id: row['id']! as String,
    transactionId: row['transaction_id']! as String,
    position: row['position']! as int,
    amountCents: row['amount_cents']! as int,
    kind: row['kind'] as String?,
    categoryId: row['category_id'] as String?,
    excludedFromBudget: row['excluded_from_budget']! as bool,
    deductible730: row['deductible_730']! as bool,
    movementDate: row['movement_date']! as String,
    counterparty: row['counterparty'] as String?,
    paidByMemberId: row['paid_by_member_id']! as String,
    transferId: row['transfer_id'] as String?,
    settlementId: row['settlement_id'] as String?,
    installmentPlanId: row['installment_plan_id'] as String?,
    deletedAt: row['deleted_at'] as String?,
    createdAt: row['created_at']! as String,
    updatedAt: row['updated_at']! as String,
  );

  static CachedMember _member(Map<String, dynamic> row) => CachedMember(
    id: row['id']! as String,
    displayName: switch (row['profile']) {
      {'display_name': final String name} => name,
      _ => null,
    },
    startDate: row['start_date']! as String,
    active: row['left_at'] == null,
  );

  static CachedAccount _account(Map<String, dynamic> row) => CachedAccount(
    id: row['id']! as String,
    kind: row['kind']! as String,
    displayName: row['display_name']! as String,
    archived: row['archived_at'] != null,
  );

  static CachedCategory _category(Map<String, dynamic> row) => CachedCategory(
    id: row['id']! as String,
    parentId: row['parent_id'] as String?,
    name: row['name']! as String,
    kind: row['kind']! as String,
    scope: row['scope']! as String,
    archived: row['archived_at'] != null,
  );

  static CachedTag _tag(Map<String, dynamic> row) => CachedTag(
    id: row['id']! as String,
    name: row['name']! as String,
    scope: row['scope']! as String,
    archived: row['archived_at'] != null,
  );

  static CachedPlan _plan(Map<String, dynamic> row) => CachedPlan(
    id: row['id']! as String,
    accountId: row['account_id']! as String,
    merchant: row['merchant']! as String,
    totalCents: row['total_cents']! as int,
    installmentsCount: row['installments_count']! as int,
    purchaseDate: row['purchase_date']! as String,
    installmentsBeforeStart: row['installments_before_start']! as int,
    categoryId: row['category_id'] as String?,
    status: row['status']! as String,
  );
}
