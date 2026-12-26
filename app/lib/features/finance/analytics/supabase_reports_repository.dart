import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [ReportsRepository] on the read functions of `docs/spec/schema.md`,
/// section 10.
class SupabaseReportsRepository implements ReportsRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<List<TagSpending>> readTags() async {
    final rows = await _client
        .rpc<List<Object?>>('my_tag_spending')
        .retry(enabled: false);
    return [
      for (final row in rows)
        TagSpending.fromJson(row! as Map<String, Object?>),
    ];
  }

  @override
  Future<List<Deduction>> readDeductions(int year) async {
    final rows = await _client
        .rpc<List<Object?>>('my_deductions', params: {'year': year})
        .retry(enabled: false);
    return [
      for (final row in rows) Deduction.fromJson(row! as Map<String, Object?>),
    ];
  }
}
