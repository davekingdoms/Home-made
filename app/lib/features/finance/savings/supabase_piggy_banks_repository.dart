import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_banks_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [PiggyBanksRepository] on the functions of `docs/spec/schema.md`,
/// section 11.
class SupabasePiggyBanksRepository implements PiggyBanksRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<PiggyBanksData> read(DateTime today) async => PiggyBanksData(
    // Not retried: without network the screens show what they have.
    await _client
        .rpc<List<Object?>>('my_piggy_banks', params: {'today': isoDate(today)})
        .retry(enabled: false),
  );

  @override
  Future<OpResult> save({
    required String id,
    required String name,
    required List<String> memberIds,
    int? version,
    int? targetCents,
  }) => _call('save_piggy_bank', {
    'piggy_bank_id': id,
    'version': version,
    'name': name,
    'target_cents': targetCents,
    'member_ids': memberIds,
  });

  @override
  Future<OpResult> archive({
    required String id,
    required int version,
    required bool archived,
  }) => _call('archive_piggy_bank', {
    'piggy_bank_id': id,
    'version': version,
    'archived': archived,
  });

  @override
  Future<OpResult> saveEntry(PiggyBankEntryDraft entry) =>
      _call('save_piggy_bank_entry', entry.toParams());

  @override
  Future<OpResult> deleteEntry({required String id, required int version}) =>
      _call('delete_piggy_bank_entry', {'entry_id': id, 'version': version});

  @override
  Future<OpResult> linkSaving({required String lineId, String? bankId}) =>
      _call('link_saving', {'line_id': lineId, 'piggy_bank_id': bankId});

  Future<OpResult> _call(String function, Map<String, Object?> params) async =>
      OpResult.fromJson(
        await _client.rpc<Map<String, Object?>>(function, params: params),
      );
}
