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
      'excluded_from_budget, deductible_730, movement_date, movement_time, '
      'counterparty, custom_name, paid_by_member_id, transfer_id, '
      'settlement_id, installment_plan_id, deleted_at, created_at, '
      'updated_at, version';

  @override
  Future<FinanceBasics> readBasics() async {
    final results = await Future.wait<Object?>([
      _client.rpc<Object?>('current_member_id').retry(enabled: false),
      _client
          .from('households')
          .select('id, start_date')
          .maybeSingle()
          .retry(enabled: false),
      _client
          .from('members')
          .select(
            'id, start_date, joined_at, left_at, '
            'profile:profiles!members_user_id_fkey(display_name)',
          )
          .retry(enabled: false),
      // The policies show the own ones only.
      _client
          .from('accounts')
          .select('id, kind, display_name, archived_at, funding_account_id')
          .retry(enabled: false),
      // The email of the PayPal accounts only: never the IBAN or the card.
      _client
          .from('accounts')
          .select('id, identifier')
          .eq('kind', 'paypal')
          .retry(enabled: false),
      _client
          .from('categories')
          .select(
            'id, parent_id, name, kind, scope, owner_member_id, system_key, '
            'deductible_730_default, position, archived_at, merged_into_id',
          )
          .retry(enabled: false),
      _client
          .from('tags')
          .select('id, name, scope, owner_member_id, archived_at')
          .retry(enabled: false),
      _client
          .from('installment_plans')
          .select(
            'id, account_id, merchant, total_cents, installments_count, '
            'purchase_date, installments_before_start, category_id, status, '
            'next_due_date, deleted_at, version',
          )
          .retry(enabled: false),
      _client.rpc<Object?>('unclassified_count').retry(enabled: false),
      _client
          .from('default_share_sets')
          .select('id, valid_from')
          .retry(enabled: false),
      _client
          .from('default_share_weights')
          .select('set_id, member_id, weight')
          .retry(enabled: false),
      _client
          .from('installment_plan_shares')
          .select('plan_id, member_id, weight')
          .retry(enabled: false),
      // The manual movements merged into a movement of the bank: the
      // policies show them to who entered and who paid.
      _client
          .from('transactions')
          .select('id, merged_into_id, entered_by_member_id, created_at')
          .not('merged_into_id', 'is', null)
          .not('deleted_at', 'is', null)
          .retry(enabled: false),
      // The policies show the own people only, and the advances of the
      // visible lines.
      _pages('contacts', 'id, name, archived_at', (query) => query),
      _pages(
        'advances',
        'id, line_id, contact_id, contact_name, expected_cents, '
            'written_off_at, version',
        (query) => query,
      ),
      _pages(
        'advance_repayments',
        'advance_id, line_id, amount_cents',
        (query) => query,
        orderBy: 'advance_id,line_id',
      ),
      // The policies show the own debts only.
      _pages(
        'debts',
        'id, transaction_id, contact_id, version',
        (query) => query,
      ),
      _pages(
        'debt_repayments',
        'debt_id, line_id, amount_cents',
        (query) => query,
        orderBy: 'debt_id,line_id',
      ),
      _pages(
        'person_settlements',
        'id, contact_id, created_at',
        (query) => query,
      ),
      _pages(
        'person_settlement_lines',
        'line_id, settlement_id',
        (query) => query,
        orderBy: 'line_id',
      ),
      _pages(
        'debt_offsets',
        'id, settlement_id, refund_transaction_id, repayment_transaction_id',
        (query) => query,
      ),
    ]);
    final [
      memberId,
      household,
      members,
      accounts,
      paypalEmails,
      categories,
      tags,
      plans,
      unclassified,
      shareSets,
      shareWeights,
      planShares,
      merges,
      contacts,
      advances,
      repayments,
      debts,
      debtRepayments,
      personSettlements,
      personSettlementLines,
      offsets,
    ] = results;
    final (householdId, startDate) = switch (household) {
      {'id': final String id, 'start_date': final String date} => (id, date),
      _ => throw StateError('no household for the signed-in user'),
    };
    if (memberId is! String) {
      throw StateError('no member for the signed-in user');
    }
    final emails = {
      for (final row in _rows(paypalEmails))
        row['id']! as String: row['identifier'] as String?,
    };
    final ownAccounts = [
      for (final row in _rows(accounts)) _account(row, emails),
    ];
    final ownIds = {for (final account in ownAccounts) account.id};
    final ownPlans = [
      for (final row in _rows(plans))
        if (ownIds.contains(row['account_id'])) _plan(row),
    ];
    final ownPlanIds = {for (final plan in ownPlans) plan.id};
    return FinanceBasics(
      memberId: memberId,
      householdId: householdId,
      householdStartDate: startDate,
      members: [for (final row in _rows(members)) _member(row)],
      accounts: ownAccounts,
      categories: [for (final row in _rows(categories)) _category(row)],
      tags: [for (final row in _rows(tags)) _tag(row)],
      // Also the plans where the own member has a weight are visible: only
      // the ones of the own accounts count here.
      plans: ownPlans,
      planShares: [
        for (final row in _rows(planShares))
          if (ownPlanIds.contains(row['plan_id']))
            CachedPlanShare(
              planId: row['plan_id']! as String,
              memberId: row['member_id']! as String,
              weight: '${row['weight']}',
            ),
      ],
      shareSets: [
        for (final row in _rows(shareSets))
          CachedShareSet(
            id: row['id']! as String,
            validFrom: row['valid_from']! as String,
          ),
      ],
      shareWeights: [
        for (final row in _rows(shareWeights))
          CachedShareWeight(
            setId: row['set_id']! as String,
            memberId: row['member_id']! as String,
            weight: '${row['weight']}',
          ),
      ],
      unclassified: unclassified! as int,
      merges: [
        for (final row in _rows(merges))
          CachedMerge(
            bankTransactionId: row['merged_into_id']! as String,
            manualTransactionId: row['id']! as String,
            enteredByMemberId: row['entered_by_member_id'] as String?,
            enteredAt: row['created_at']! as String,
          ),
      ],
      contacts: [
        for (final row in _rows(contacts))
          CachedContact(
            id: row['id']! as String,
            name: row['name']! as String,
            archived: row['archived_at'] != null,
          ),
      ],
      advances: [
        for (final row in _rows(advances))
          CachedAdvance(
            id: row['id']! as String,
            lineId: row['line_id']! as String,
            contactId: row['contact_id']! as String,
            contactName: row['contact_name']! as String,
            expectedCents: row['expected_cents']! as int,
            writtenOff: row['written_off_at'] != null,
            version: row['version']! as int,
          ),
      ],
      repayments: [
        for (final row in _rows(repayments))
          CachedRepayment(
            advanceId: row['advance_id']! as String,
            lineId: row['line_id']! as String,
            amountCents: row['amount_cents']! as int,
          ),
      ],
      debts: [
        for (final row in _rows(debts))
          CachedDebt(
            id: row['id']! as String,
            transactionId: row['transaction_id']! as String,
            contactId: row['contact_id']! as String,
            version: row['version']! as int,
          ),
      ],
      debtRepayments: [
        for (final row in _rows(debtRepayments))
          CachedDebtRepayment(
            debtId: row['debt_id']! as String,
            lineId: row['line_id']! as String,
            amountCents: row['amount_cents']! as int,
          ),
      ],
      personSettlements: [
        for (final row in _rows(personSettlements))
          CachedPersonSettlement(
            id: row['id']! as String,
            contactId: row['contact_id']! as String,
            createdAt: row['created_at']! as String,
          ),
      ],
      personSettlementLines: [
        for (final row in _rows(personSettlementLines))
          CachedPersonSettlementLine(
            lineId: row['line_id']! as String,
            settlementId: row['settlement_id']! as String,
          ),
      ],
      offsets: [
        for (final row in _rows(offsets))
          CachedOffset(
            settlementId: row['settlement_id']! as String,
            refundTransactionId: row['refund_transaction_id']! as String,
            repaymentTransactionId: row['repayment_transaction_id']! as String,
          ),
      ],
    );
  }

  @override
  Future<List<CachedTransaction>> readTransactions({
    required String from,
    String? changedSince,
  }) async => [
    for (final row in await _pages(
      'transactions',
      'id, account_id, source, paid_by_member_id, entered_by_member_id, '
          'movement_date, movement_time, '
          'booking_date, amount_cents, currency, original_amount_cents, '
          'original_currency, exchange_rate, early_payment_on, '
          'early_payment_name, description, counterparty, '
          'custom_name, installment_plan_id, deleted_at, '
          'created_at, updated_at, version',
      (query) => _changed(query.gte('movement_date', from), changedSince),
    ))
      CachedTransaction(
        id: row['id']! as String,
        accountId: row['account_id'] as String?,
        source: row['source']! as String,
        paidByMemberId: row['paid_by_member_id']! as String,
        enteredByMemberId: row['entered_by_member_id'] as String?,
        movementDate: row['movement_date']! as String,
        movementTime: _time(row['movement_time']),
        bookingDate: row['booking_date'] as String?,
        amountCents: row['amount_cents']! as int,
        currency: row['currency']! as String,
        originalAmountCents: row['original_amount_cents'] as int?,
        originalCurrency: row['original_currency'] as String?,
        exchangeRate: switch (row['exchange_rate']) {
          null => null,
          final Object rate => '$rate',
        },
        earlyPaymentOn: row['early_payment_on'] as String?,
        earlyPaymentName: row['early_payment_name'] as String?,
        description: row['description'] as String?,
        counterparty: row['counterparty'] as String?,
        customName: row['custom_name'] as String?,
        installmentPlanId: row['installment_plan_id'] as String?,
        deletedAt: row['deleted_at'] as String?,
        createdAt: row['created_at']! as String,
        updatedAt: row['updated_at']! as String,
        version: row['version']! as int,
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
    // A function: a movement deleted leaves its lines as they were, and who
    // is only involved in them never reads it.
    for (final row in await _allPages(
      () => _client
          .rpc<List<Map<String, dynamic>>>(
            'visible_line_ids',
            params: {'from_date': from},
          )
          .order('id', ascending: true),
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
  Future<List<CachedLineTag>> readLineTags() async => [
    for (final row in await _pages(
      'line_tags',
      'line_id, tag_id',
      (query) => query,
      orderBy: 'line_id,tag_id',
    ))
      CachedLineTag(
        lineId: row['line_id']! as String,
        tagId: row['tag_id']! as String,
      ),
  ];

  @override
  Future<List<CachedLineNote>> readLineNotes() async => [
    for (final row in await _pages(
      'line_notes',
      'line_id, note',
      (query) => query,
      orderBy: 'line_id',
    ))
      CachedLineNote(
        lineId: row['line_id']! as String,
        note: row['note']! as String,
      ),
  ];

  @override
  Future<List<CachedShare>> readSharesOf(List<String> lineIds) async => [
    for (final row in await _byIds(
      'line_shares',
      'line_id, member_id, weight, amount_cents',
      'line_id',
      lineIds,
    ))
      CachedShare(
        lineId: row['line_id']! as String,
        memberId: row['member_id']! as String,
        weight: '${row['weight']}',
        amountCents: row['amount_cents']! as int,
      ),
  ];

  @override
  Future<List<CachedLineTag>> readLineTagsOf(List<String> lineIds) async => [
    for (final row in await _byIds(
      'line_tags',
      'line_id, tag_id',
      'line_id',
      lineIds,
    ))
      CachedLineTag(
        lineId: row['line_id']! as String,
        tagId: row['tag_id']! as String,
      ),
  ];

  /// The rows of [table] whose [column] is one of [ids], a few ids at a
  /// time.
  Future<List<Map<String, dynamic>>> _byIds(
    String table,
    String columns,
    String column,
    List<String> ids,
  ) async {
    final rows = <Map<String, dynamic>>[];
    for (var start = 0; start < ids.length; start += idsPerRead) {
      final end = start + idsPerRead > ids.length
          ? ids.length
          : start + idsPerRead;
      rows.addAll(
        await _client
            .from(table)
            .select(columns)
            .inFilter(column, ids.sublist(start, end))
            .retry(enabled: false),
      );
    }
    return rows;
  }

  @override
  Future<List<CachedTransfer>> readTransfers({String? changedSince}) async => [
    for (final row in await _pages(
      'transfers',
      'id, from_account_id, to_account_id, out_transaction_id, '
          'in_transaction_id, funded_transaction_id, origin, deleted_at, '
          'updated_at, version',
      (query) => _changed(query, changedSince),
    ))
      CachedTransfer(
        id: row['id']! as String,
        fromAccountId: row['from_account_id']! as String,
        toAccountId: row['to_account_id']! as String,
        outTransactionId: row['out_transaction_id'] as String?,
        inTransactionId: row['in_transaction_id'] as String?,
        fundedTransactionId: row['funded_transaction_id'] as String?,
        origin: row['origin']! as String,
        deletedAt: row['deleted_at'] as String?,
        updatedAt: row['updated_at']! as String,
        version: row['version']! as int,
      ),
  ];

  @override
  Future<List<CachedSettlement>> readSettlements({
    String? changedSince,
  }) async => [
    for (final row in await _pages(
      'settlements',
      'id, origin, deleted_at, updated_at, version, expense_line_id',
      (query) => _changed(query, changedSince),
    ))
      CachedSettlement(
        id: row['id']! as String,
        origin: row['origin']! as String,
        deletedAt: row['deleted_at'] as String?,
        updatedAt: row['updated_at']! as String,
        version: row['version']! as int,
        expenseLineId: row['expense_line_id'] as String?,
      ),
  ];

  @override
  Future<List<OpenSettlement>> readOpenSettlements({
    required String otherMemberId,
    required bool outgoing,
    required int cents,
  }) async {
    final me = await _client
        .rpc<Object?>('current_member_id')
        .retry(enabled: false);
    if (me is! String) return const [];
    final rows = await _client
        .from('settlements')
        .select('id, settled_on')
        .isFilter('deleted_at', null)
        .eq('currency', 'EUR')
        .eq('amount_cents', cents)
        .eq('payer_member_id', outgoing ? me : otherMemberId)
        .eq('payee_member_id', outgoing ? otherMemberId : me)
        .isFilter(
          outgoing ? 'payer_transaction_id' : 'payee_transaction_id',
          null,
        )
        .order('settled_on', ascending: false)
        .limit(50)
        .retry(enabled: false);
    return [
      for (final row in rows)
        if (row case {'id': final String id, 'settled_on': final String date})
          (id: id, settledOn: date),
    ];
  }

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
  }) => _allPages(() {
    var query = filter(_client.from(table).select(columns))
        .order(orderBy.split(',').first, ascending: true);
    for (final column in orderBy.split(',').skip(1)) {
      query = query.order(column, ascending: true);
    }
    return query;
  });

  /// Every row of [query], which has an order, page by page.
  static Future<List<Map<String, dynamic>>> _allPages(
    PostgrestTransformBuilder<List<Map<String, dynamic>>> Function() query,
  ) async {
    final rows = <Map<String, dynamic>>[];
    while (true) {
      final page = await query()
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

  /// `HH:MM` of a time of Supabase, `HH:MM:SS`.
  static String? _time(Object? time) => (time as String?)?.substring(0, 5);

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
    movementTime: _time(row['movement_time']),
    counterparty: row['counterparty'] as String?,
    customName: row['custom_name'] as String?,
    paidByMemberId: row['paid_by_member_id']! as String,
    transferId: row['transfer_id'] as String?,
    settlementId: row['settlement_id'] as String?,
    installmentPlanId: row['installment_plan_id'] as String?,
    deletedAt: row['deleted_at'] as String?,
    createdAt: row['created_at']! as String,
    updatedAt: row['updated_at']! as String,
    version: row['version']! as int,
  );

  static CachedMember _member(Map<String, dynamic> row) => CachedMember(
    id: row['id']! as String,
    displayName: switch (row['profile']) {
      {'display_name': final String name} => name,
      _ => null,
    },
    startDate: row['start_date']! as String,
    joinedAt: row['joined_at']! as String,
    active: row['left_at'] == null,
  );

  static CachedAccount _account(
    Map<String, dynamic> row,
    Map<String, String?> paypalEmails,
  ) => CachedAccount(
    id: row['id']! as String,
    kind: row['kind']! as String,
    displayName: row['display_name']! as String,
    archived: row['archived_at'] != null,
    fundingAccountId: row['funding_account_id'] as String?,
    identifier: row['kind'] == 'paypal' ? paypalEmails[row['id']] : null,
  );

  static CachedCategory _category(Map<String, dynamic> row) => CachedCategory(
    id: row['id']! as String,
    parentId: row['parent_id'] as String?,
    name: row['name']! as String,
    kind: row['kind']! as String,
    scope: row['scope']! as String,
    ownerMemberId: row['owner_member_id'] as String?,
    systemKey: row['system_key'] as String?,
    deductible730Default: row['deductible_730_default']! as bool,
    position: row['position']! as int,
    archived: row['archived_at'] != null,
    mergedIntoId: row['merged_into_id'] as String?,
  );

  static CachedTag _tag(Map<String, dynamic> row) => CachedTag(
    id: row['id']! as String,
    name: row['name']! as String,
    scope: row['scope']! as String,
    ownerMemberId: row['owner_member_id'] as String?,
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
    nextDueDate: row['next_due_date'] as String?,
    cancelled: row['deleted_at'] != null,
    version: row['version']! as int,
  );
}
