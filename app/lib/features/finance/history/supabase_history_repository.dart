import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/history/history_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [HistoryRepository] on the functions of `docs/spec/schema.md`.
class SupabaseHistoryRepository implements HistoryRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<HistoryKind, HistoryLine>> readTotals(DateTime today) async {
    final rows = await _rows('my_wealth_history', const {}, today);
    return {
      for (final row in rows)
        for (final kind in HistoryKind.values)
          if (kind.total != null && kind.total == row['kind'])
            kind: HistoryLine.fromJson(row),
    };
  }

  @override
  Future<HistoryLine?> read(HistoryKind kind, String id, DateTime today) async {
    final (function, key) = switch (kind) {
      HistoryKind.account => ('my_account_history', 'account_id'),
      HistoryKind.investment => ('my_investment_history', 'investment_id'),
      HistoryKind.piggyBank => ('my_piggy_bank_history', 'piggy_bank_id'),
      _ => throw ArgumentError.value(kind, 'kind', 'A total has no id'),
    };
    final rows = await _rows(function, {key: id}, today);
    return rows.isEmpty ? null : HistoryLine.fromJson(rows.first);
  }

  Future<List<Map<String, Object?>>> _rows(
    String function,
    Map<String, Object?> params,
    DateTime today,
  ) async {
    // Not retried: without them the screen has no chart.
    final rows = await _client
        .rpc<List<Object?>>(
          function,
          params: {...params, 'today': isoDate(today)},
        )
        .retry(enabled: false);
    return [for (final row in rows) row! as Map<String, Object?>];
  }
}
