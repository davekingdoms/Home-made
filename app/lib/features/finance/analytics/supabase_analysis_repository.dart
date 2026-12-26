import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [AnalysisRepository] on the read functions of `docs/spec/schema.md`,
/// section 10.
class SupabaseAnalysisRepository implements AnalysisRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// Nothing is retried: without network the Analysis shows what it has.
  Future<Object?> _rpc(String name, [Map<String, Object?>? params]) =>
      _client.rpc<Object?>(name, params: params).retry(enabled: false);

  @override
  Future<AnalysisOverview> readOverview(DateTime now) async {
    final today = dateOnly(now);
    final [
      memberRows,
      memberId,
      installments,
      recurring,
      choices,
      unclassified,
    ] = await Future.wait<Object?>([
      // Every member, the ones who left too: their income stays.
      _client
          .from('members')
          .select(
            'id, start_date, left_at, joined_at, '
            'profile:profiles!members_user_id_fkey(display_name)',
          )
          .order('joined_at')
          .retry(enabled: false),
      _rpc('current_member_id'),
      _rpc('my_open_installments'),
      _rpc('my_recurring', {'today': isoDate(today)}),
      _client
          .from('recurring_choices')
          .select('counterparty_key, recurring')
          .retry(enabled: false),
      _rpc('unclassified_count'),
    ]);
    if (memberId is! String) {
      throw StateError('no member for the signed-in user');
    }
    return AnalysisOverview(
      today: today,
      memberId: memberId,
      members: [
        for (final row in memberRows! as List<Object?>)
          if (row case {
            'id': final String id,
            'start_date': final String date,
            'left_at': final String? leftAt,
          })
            SummaryMember(
              id: id,
              active: leftAt == null,
              startDate: dateOnly(DateTime.parse(date)),
              name: switch (row['profile']) {
                {'display_name': final String name} => name,
                _ => null,
              },
            ),
      ],
      installments: [
        for (final row in installments! as List<Object?>)
          OpenInstallments.fromJson(row! as Map<String, Object?>),
      ],
      recurring: [
        for (final row in recurring! as List<Object?>)
          RecurringExpense.fromJson(row! as Map<String, Object?>),
      ],
      choices: {
        for (final row in choices! as List<Object?>)
          if (row case {
            'counterparty_key': final String key,
            'recurring': final bool recurring,
          })
            key: recurring,
      },
      unclassified: unclassified! as int,
    );
  }

  @override
  Future<AnalysisNumbers> readNumbers(
    DateTime from,
    DateTime to,
    DateTime now,
  ) async {
    final today = isoDate(dateOnly(now));
    final json = await _rpc('my_analysis', {
      'from_date': isoDate(from),
      'to_date': isoDate(to),
      'today': today,
    });
    return AnalysisNumbers.fromJson({
      ...json! as Map<String, Object?>,
      'today': today,
    });
  }

  @override
  Future<void> setRecurring(
    String counterparty, {
    required bool? recurring,
  }) async {
    await _rpc('set_recurring', {
      'counterparty': counterparty,
      'recurring': recurring,
    });
  }
}
