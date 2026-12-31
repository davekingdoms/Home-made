import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [ClassificationRemote] on the functions and the tables of
/// `docs/spec/schema.md`, under the policies of the signed-in user. Nothing
/// is retried here: the queue of the classifications decides when.
class SupabaseClassificationRemote implements ClassificationRemote {
  const new(this._client);

  final SupabaseClient _client;

  /// Postgres code of a unique index violated.
  static const _uniqueViolation = '23505';

  @override
  Future<List<OpResult>> classifyLines(List<Map<String, Object?>> ops) async {
    try {
      final rows = await _client
          .rpc<Object?>('classify_lines', params: {'ops': ops})
          .retry(enabled: false);
      return [
        for (final row in (rows! as List<Object?>).cast<Map<String, Object?>>())
          OpResult.fromJson(row),
      ];
    } on PostgrestException catch (error) {
      if (error.message == 'invalid_ops') throw const InvalidOpsException();
      rethrow;
    }
  }

  @override
  Future<OpResult> setManualTransfer({
    required String lineId,
    required int version,
    required String otherAccountId,
    String? otherTransactionId,
    String? fundedTransactionId,
  }) async {
    final row = await _client
        .rpc<Object?>(
          'set_manual_transfer',
          params: {
            'line_id': lineId,
            'version': version,
            'other_account_id': otherAccountId,
            'other_transaction_id': otherTransactionId,
            'funded_transaction_id': fundedTransactionId,
          },
        )
        .retry(enabled: false);
    return OpResult.fromJson(row! as Map<String, Object?>);
  }

  @override
  Future<PaypalConversion> convertPaypalCharges(
    List<Map<String, Object?>> charges,
  ) async {
    final row = await _client
        .rpc<Object?>('convert_paypal_charges', params: {'charges': charges})
        .retry(enabled: false);
    return PaypalConversion.fromJson(row! as Map<String, Object?>);
  }

  @override
  Future<OpResult> splitLine({
    required String lineId,
    required List<LinePart> parts,
  }) => _keyed(() async {
    await _client
        .rpc<Object?>(
          'split_line',
          params: {
            'line_id': lineId,
            'parts': [
              for (final part in parts)
                {'id': part.id, 'amount_cents': part.cents},
            ],
          },
        )
        .retry(enabled: false);
    return const OpResult(status: 'ok');
  });

  @override
  Future<OpResult> setLineAmount({
    required String lineId,
    required int version,
    required int amountCents,
  }) => _result('set_line_amount', {
    'line_id': lineId,
    'version': version,
    'amount_cents': amountCents,
  });

  @override
  Future<OpResult> saveManualMovement(Map<String, Object?> movement) =>
      _keyed(() => _result('save_manual_movement', {'movement': movement}));

  @override
  Future<OpResult> deleteManualMovement({
    required String transactionId,
    required int version,
  }) => _keyed(
    () => _result('delete_manual_movement', {
      'transaction_id': transactionId,
      'version': version,
    }),
  );

  @override
  Future<OpResult> deleteLine({required String lineId, required int version}) =>
      _result('delete_line', {'line_id': lineId, 'version': version});

  @override
  Future<OpResult> setMovementDate({
    required String transactionId,
    required int version,
    required String date,
  }) => _updateTransaction(transactionId, version, {'movement_date': date});

  @override
  Future<OpResult> setCustomName({
    required String transactionId,
    required int version,
    required String? name,
  }) => _updateTransaction(transactionId, version, {'custom_name': name});

  @override
  Future<OpResult> setMovementTime({
    required String transactionId,
    required int version,
    required String? time,
  }) => _updateTransaction(transactionId, version, {'movement_time': time});

  @override
  Future<void> setLineNote(String lineId, String? note) => note == null
      ? _client
            .from('line_notes')
            .delete()
            .eq('line_id', lineId)
            .retry(enabled: false)
      : _client
            .from('line_notes')
            .upsert({'line_id': lineId, 'note': note})
            .retry(enabled: false);

  /// Writes [values] on the transaction [transactionId], when it is still at
  /// [version].
  Future<OpResult> _updateTransaction(
    String transactionId,
    int version,
    Map<String, Object?> values,
  ) => _keyed(() async {
    final rows = await _client
        .from('transactions')
        .update(values)
        .eq('id', transactionId)
        .eq('version', version)
        .select('version')
        .retry(enabled: false);
    return switch (rows) {
      [{'version': final int version}] => OpResult(
        status: 'ok',
        version: version,
      ),
      _ => const OpResult(status: 'conflict'),
    };
  });

  @override
  Future<OpResult> moveManualToCash({
    required String transactionId,
    required int version,
  }) => _keyed(
    () => _result('move_manual_to_cash', {
      'transaction_id': transactionId,
      'version': version,
    }),
  );

  @override
  Future<OpResult> clearManualAccount({
    required String transactionId,
    required int version,
    required String payerId,
  }) => _keyed(() async {
    // Only an expense entered by another member: the only form without
    // account that the insert allows.
    final rows = await _client
        .from('transactions')
        .update({'account_id': null})
        .eq('id', transactionId)
        .eq('source', 'manual')
        .eq('paid_by_member_id', payerId)
        .neq('entered_by_member_id', payerId)
        .lt('amount_cents', 0)
        .eq('version', version)
        .select('version')
        .retry(enabled: false);
    return switch (rows) {
      [{'version': final int version}] => OpResult(
        status: 'ok',
        version: version,
      ),
      _ => const OpResult(status: 'conflict'),
    };
  });

  @override
  Future<OpResult> separateManualMovement({
    required String transactionId,
    required int version,
  }) => _keyed(
    () => _result('separate_manual_movement', {
      'transaction_id': transactionId,
      'version': version,
    }),
  );

  @override
  Future<OpResult> setManualSettlement({
    required String lineId,
    required int version,
    required String otherMemberId,
    String? settlementId,
  }) => _result('set_manual_settlement', {
    'line_id': lineId,
    'version': version,
    'other_member_id': otherMemberId,
    'settlement_id': settlementId,
  });

  @override
  Future<OpResult> cancelSettlement({
    required String settlementId,
    required int version,
  }) => _result('cancel_settlement', {
    'settlement_id': settlementId,
    'version': version,
  });

  @override
  Future<OpResult> cancelTransfer({
    required String transferId,
    required int version,
  }) => _result('cancel_transfer', {
    'transfer_id': transferId,
    'version': version,
  });

  @override
  Future<PlanResult> classifyPlan({
    required String planId,
    required int version,
    required String categoryId,
    required Map<String, Object?> shares,
    bool includeClassified = false,
  }) async {
    final row = await _client
        .rpc<Object?>(
          'classify_plan',
          params: {
            'plan_id': planId,
            'version': version,
            'category_id': categoryId,
            'shares': shares,
            'include_classified': includeClassified,
          },
        )
        .retry(enabled: false);
    return PlanResult.fromJson(row! as Map<String, Object?>);
  }

  @override
  Future<OpResult> cancelPlan({
    required String planId,
    required int version,
  }) async {
    final row = await _client
        .rpc<Object?>(
          'cancel_plan',
          params: {'plan_id': planId, 'version': version},
        )
        .retry(enabled: false);
    return OpResult.fromJson(row! as Map<String, Object?>);
  }

  @override
  Future<PlanResult> restorePlan({
    required String planId,
    required int version,
  }) async {
    final row = await _client
        .rpc<Object?>(
          'restore_plan',
          params: {'plan_id': planId, 'version': version},
        )
        .retry(enabled: false);
    return PlanResult.fromJson(row! as Map<String, Object?>);
  }

  @override
  Future<OpResult> setFundingAccount({
    required String accountId,
    String? fundingAccountId,
  }) => _keyed(() async {
    await _client
        .from('accounts')
        .update({'funding_account_id': fundingAccountId})
        .eq('id', accountId)
        .retry(enabled: false);
    return const OpResult(status: 'ok');
  });

  @override
  Future<OpResult> saveAdvance(Map<String, Object?> advance) =>
      _keyed(() => _result('save_advance', {'advance': advance}));

  @override
  Future<OpResult> clearAdvance({
    required String lineId,
    required int version,
  }) => _keyed(
    () => _result('clear_advance', {'line_id': lineId, 'version': version}),
  );

  @override
  Future<OpResult> linkRefund({
    required String lineId,
    required int version,
    required String advanceId,
    required int amountCents,
    String? refundLineId,
    Map<String, Object?>? rest,
  }) => _keyed(
    () => _result('link_refund', {
      'line_id': lineId,
      'version': version,
      'advance_id': advanceId,
      'amount_cents': amountCents,
      'refund_line_id': refundLineId,
      'rest': rest,
    }),
  );

  @override
  Future<OpResult> cancelRefund({
    required String lineId,
    required int version,
  }) => _keyed(
    () => _result('cancel_refund', {'line_id': lineId, 'version': version}),
  );

  @override
  Future<OpResult> saveCashRefund({
    required String id,
    required String advanceId,
    required int amountCents,
    required String date,
  }) => _keyed(
    () => _result('save_cash_refund', {
      'id': id,
      'advance_id': advanceId,
      'amount_cents': amountCents,
      'movement_date': date,
    }),
  );

  @override
  Future<OpResult> writeOffAdvance({
    required String advanceId,
    required int version,
    required String categoryId,
    required String expenseLineId,
  }) => _keyed(
    () => _result('write_off_advance', {
      'advance_id': advanceId,
      'version': version,
      'category_id': categoryId,
      'expense_line_id': expenseLineId,
    }),
  );

  @override
  Future<OpResult> setDebtContact({
    required String debtId,
    required int version,
    required String contactId,
  }) => _keyed(
    () => _result('set_debt_contact', {
      'debt_id': debtId,
      'version': version,
      'contact_id': contactId,
    }),
  );

  @override
  Future<OpResult> waiveDebt({required String debtId, required int version}) =>
      _keyed(
        () => _result('waive_debt', {'debt_id': debtId, 'version': version}),
      );

  @override
  Future<OpResult> linkRepayment({
    required String lineId,
    required int version,
    required String debtId,
    required int amountCents,
    String? repaymentLineId,
    Map<String, Object?>? rest,
  }) => _keyed(
    () => _result('link_repayment', {
      'line_id': lineId,
      'version': version,
      'debt_id': debtId,
      'amount_cents': amountCents,
      'repayment_line_id': repaymentLineId,
      'rest': rest,
    }),
  );

  @override
  Future<OpResult> cancelRepayment({
    required String lineId,
    required int version,
  }) => _keyed(
    () => _result('cancel_repayment', {'line_id': lineId, 'version': version}),
  );

  @override
  Future<OpResult> saveCashRepayment({
    required String id,
    required String debtId,
    required int amountCents,
    required String date,
  }) => _keyed(
    () => _result('save_cash_repayment', {
      'id': id,
      'debt_id': debtId,
      'amount_cents': amountCents,
      'movement_date': date,
    }),
  );

  @override
  Future<OpResult> settlePerson(Map<String, Object?> settlement) =>
      _keyed(() => _result('settle_person', {'settlement': settlement}));

  @override
  Future<OpResult> cancelPersonSettlement(String settlementId) => _keyed(
    () => _result('cancel_person_settlement', {'settlement_id': settlementId}),
  );

  @override
  Future<void> moveDebts({required String from, required String to}) => _client
      .rpc<void>('move_debts', params: {'from_id': from, 'to_id': to})
      .retry(enabled: false);

  @override
  Future<void> updateContact(String id, {String? name, bool? archived}) =>
      _client
          .from('contacts')
          .update({
            'name': ?name,
            if (archived != null)
              'archived_at': archived
                  ? DateTime.now().toUtc().toIso8601String()
                  : null,
          })
          .eq('id', id)
          .retry(enabled: false);

  @override
  Future<void> moveAdvances({required String from, required String to}) =>
      _client
          .from('advances')
          .update({'contact_id': to})
          .eq('contact_id', from)
          .retry(enabled: false);

  @override
  Future<void> insertContact({
    required String id,
    required String householdId,
    required String ownerMemberId,
    required String name,
  }) => _client
      .from('contacts')
      .insert({
        'id': id,
        'household_id': householdId,
        'owner_member_id': ownerMemberId,
        'name': name,
      })
      .retry(enabled: false);

  /// A function with the common outcome `{status, error, version}`.
  Future<OpResult> _result(String function, Map<String, Object?> params) async {
    final row = await _client
        .rpc<Object?>(function, params: params)
        .retry(enabled: false);
    return OpResult.fromJson(row! as Map<String, Object?>);
  }

  /// Runs [call]; an error of the server with a key becomes an outcome
  /// with that key, a line the caller cannot change `not_found`.
  static Future<OpResult> _keyed(Future<OpResult> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (error) {
      if (error.code == _insufficientPrivilege) {
        return const OpResult(status: 'error', error: 'not_found');
      }
      if (error.code == _raised && _key.hasMatch(error.message)) {
        return OpResult(status: 'error', error: error.message);
      }
      rethrow;
    }
  }

  /// Postgres code of `raise exception` without a code.
  static const _raised = 'P0001';

  /// Postgres code of a permission refused.
  static const _insufficientPrivilege = '42501';

  /// The keys of the errors of the functions (`docs/spec/schema.md`,
  /// section 1).
  static final _key = RegExp(r'^[a-z][a-z0-9_]*$');

  @override
  Future<void> insertCategory({
    required String id,
    required String householdId,
    required String name,
    required String kind,
    required String scope,
    String? parentId,
    String? ownerMemberId,
  }) => _unique(
    () => _client
        .from('categories')
        .insert({
          'id': id,
          'household_id': householdId,
          'parent_id': parentId,
          'name': name,
          'kind': kind,
          'scope': scope,
          'owner_member_id': ownerMemberId,
        })
        .retry(enabled: false),
  );

  @override
  Future<void> shareCategory(String id) => _unique(
    () => _client
        .from('categories')
        .update({'scope': 'shared'})
        .eq('id', id)
        .retry(enabled: false),
  );

  @override
  Future<void> updateCategory(
    String id, {
    String? name,
    String? parentId,
    bool? deductible,
    bool share = false,
  }) => _unique(
    () => _client
        .from('categories')
        .update({
          'name': ?name,
          'parent_id': ?parentId,
          'deductible_730_default': ?deductible,
          if (share) 'scope': 'shared',
        })
        .eq('id', id)
        .retry(enabled: false),
  );

  @override
  Future<void> archiveCategory(String id, {required bool archived}) => _unique(
    () => _client
        .rpc<void>(
          'archive_category',
          params: {'category_id': id, 'archived': archived},
        )
        .retry(enabled: false),
  );

  @override
  Future<void> mergeCategories({required String from, required String into}) =>
      _client
          .rpc<void>(
            'merge_categories',
            params: {'from_id': from, 'into_id': into},
          )
          .retry(enabled: false);

  @override
  Future<void> updateTag(
    String id, {
    String? name,
    bool? archived,
    bool share = false,
  }) => _unique(
    () => _client
        .from('tags')
        .update({
          'name': ?name,
          if (archived != null)
            'archived_at': archived
                ? DateTime.now().toUtc().toIso8601String()
                : null,
          if (share) 'scope': 'shared',
        })
        .eq('id', id)
        .retry(enabled: false),
  );

  @override
  Future<void> mergeTags({required String from, required String into}) =>
      _client
          .rpc<void>('merge_tags', params: {'from_id': from, 'into_id': into})
          .retry(enabled: false);

  @override
  Future<void> insertTag({
    required String id,
    required String householdId,
    required String name,
    required String scope,
    String? ownerMemberId,
  }) => _unique(
    () => _client
        .from('tags')
        .insert({
          'id': id,
          'household_id': householdId,
          'name': name,
          'scope': scope,
          'owner_member_id': ownerMemberId,
        })
        .retry(enabled: false),
  );

  /// Runs [write], with a name already used as [DuplicateNameException].
  static Future<void> _unique(Future<Object?> Function() write) async {
    try {
      await write();
    } on PostgrestException catch (error) {
      if (error.code == _uniqueViolation) throw const DuplicateNameException();
      rethrow;
    }
  }
}
