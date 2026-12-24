import 'package:homemade/features/notifications/app_release.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [AppReleaseRepository] on the `app_releases` table, which every signed-in
/// user reads.
class SupabaseAppReleaseRepository implements AppReleaseRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<AppRelease?> readLatest() async {
    final row = await _client
        .from('app_releases')
        .select('build, name, url')
        .order('build', ascending: false)
        .limit(1)
        .maybeSingle()
        .retry(enabled: false);
    return switch (row) {
      {'build': final int build, 'name': final String name} => AppRelease(
        build: build,
        name: name,
        url: switch (row['url']) {
          final String url => Uri.tryParse(url),
          _ => null,
        },
      ),
      _ => null,
    };
  }
}
