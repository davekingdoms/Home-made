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
  Future<void> insertCategory({
    required String id,
    required String householdId,
    required String parentId,
    required String name,
    required String kind,
    required String scope,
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
