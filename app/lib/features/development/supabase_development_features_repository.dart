import 'package:homemade/features/development/development_feature.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [DevelopmentFeaturesRepository] on `development_features`: a row is on, no
/// row is off; the household comes from the session.
class SupabaseDevelopmentFeaturesRepository
    implements DevelopmentFeaturesRepository {
  const new(this._client);

  final SupabaseClient _client;

  static const _table = 'development_features';

  @override
  Future<Set<DevelopmentFeature>> read() async {
    final rows = await _client
        .from(_table)
        .select('feature')
        .retry(enabled: false);
    return {
      for (final row in rows)
        ?DevelopmentFeature.fromName(row['feature'] as String?),
    };
  }

  @override
  Future<void> set(DevelopmentFeature feature, {required bool on}) async {
    if (on) {
      // Someone else may have turned it on already.
      await _client
          .from(_table)
          .upsert(
            {'feature': feature.name},
            onConflict: 'household_id,feature',
            ignoreDuplicates: true,
          )
          .retry(enabled: false);
    } else {
      // The policies show the own household only.
      await _client
          .from(_table)
          .delete()
          .eq('feature', feature.name)
          .retry(enabled: false);
    }
  }
}
