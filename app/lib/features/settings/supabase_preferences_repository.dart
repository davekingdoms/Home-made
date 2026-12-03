import 'package:homemade/features/settings/preferences_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [PreferencesRepository] on `user_settings` and `devices`, under the
/// policies of the signed-in user.
class SupabasePreferencesRepository implements PreferencesRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<AccountPreferences?> readAccount(String userId) async {
    final row = await _client
        .from('user_settings')
        .select('preferences, version')
        .eq('user_id', userId)
        .maybeSingle()
        .retry(enabled: false);
    return switch (row) {
      {
        'preferences': final Map<String, Object?> values,
        'version': final int version,
      } =>
        (values: values, version: version),
      _ => null,
    };
  }

  @override
  Future<Map<String, Object?>> readDevice(String deviceId) async {
    final row = await _client
        .from('devices')
        .select('preferences')
        .eq('id', deviceId)
        .maybeSingle()
        .retry(enabled: false);
    return switch (row) {
      {'preferences': final Map<String, Object?> values} => values,
      _ => const {},
    };
  }

  @override
  Future<bool> writeAccount(
    String userId,
    Map<String, Object?> values, {
    required int version,
  }) async {
    final rows = await _client
        .from('user_settings')
        .update({'preferences': values})
        .eq('user_id', userId)
        .eq('version', version)
        .select('version');
    return rows.isNotEmpty;
  }
}
