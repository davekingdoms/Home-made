import 'package:homemade/features/settings/account_settings_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [AccountSettingsRepository] on `profiles` and `user_settings`, under the
/// policies of the signed-in user.
class SupabaseAccountSettingsRepository implements AccountSettingsRepository {
  const new(this._client);

  final SupabaseClient _client;

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw StateError('no signed-in user');
    return id;
  }

  @override
  Future<NoticeRead?> readNotice() async {
    final row = await _client
        .from('user_settings')
        .select('privacy_notice_version, privacy_notice_read_at')
        .eq('user_id', _userId)
        .maybeSingle()
        .retry(enabled: false);
    return switch (row) {
      {
        'privacy_notice_version': final String version,
        'privacy_notice_read_at': final String readAt,
      } =>
        switch (DateTime.tryParse(readAt)) {
          final DateTime at => (version: version, readAt: at.toLocal()),
          null => null,
        },
      _ => null,
    };
  }

  @override
  Future<void> setDisplayName(String name) => _client
      .from('profiles')
      .update({'display_name': name.trim()})
      .eq('id', _userId);
}
