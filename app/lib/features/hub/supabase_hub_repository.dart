import 'package:homemade/features/finance/summary/payment_plan.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [HubRepository] on the tables and the read functions of
/// `docs/spec/schema.md`, under the policies of the signed-in user.
class SupabaseHubRepository implements HubRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// Kinds of the accounts that come from a bank.
  static const _bankKinds = {'bank', 'card', 'paypal'};

  @override
  Future<HubData> readHub(DateTime now) async {
    final today = dateOnly(now);
    // The active members, each with their profile: the own one among them.
    final members = _members();
    // Nothing is retried: without network the hub shows what it has at once.
    final results = await Future.wait<Object?>([
      _client
          .from('households')
          .select('name, start_date')
          .maybeSingle()
          .retry(enabled: false),
      members,
      _client.rpc<Object?>('current_member_id').retry(enabled: false),
      _client.rpc<Object?>('unclassified_count').retry(enabled: false),
      _client
          .rpc<Object?>(
            'my_spending_by_month',
            params: {'today': isoDate(today), 'months': hubMonths},
          )
          .retry(enabled: false),
      _client
          .from('accounts')
          .select('kind, opening_balance_cents')
          .isFilter('archived_at', null)
          .retry(enabled: false),
      // The number of the pill depends on how many members there are.
      members.then<Object?>(
        (rows) => _client
            .rpc<Object?>(
              rows.length < 2 ? 'my_accounts_total' : 'member_balances',
            )
            .retry(enabled: false),
      ),
      // The policies show the own ones only.
      _client
          .from('bank_connections')
          .select(
            'id, aspsp_name, status, valid_until, last_sync_at, '
            'last_success_at, last_error',
          )
          .retry(enabled: false),
    ]);
    final [
      household,
      memberRows,
      memberId,
      unclassified,
      spending,
      accounts,
      pill,
      connections,
    ] = results;

    final (name, startDate) = switch (household) {
      {'name': final String name, 'start_date': final String date} => (
        name,
        _date(date),
      ),
      _ => throw StateError('no household for the signed-in user'),
    };
    final (memberStart, displayName, avatarUrl) = switch (_rowWith(
      memberRows,
      'id',
      memberId,
    )) {
      {
        'start_date': final String date,
        'profile':
            {'display_name': final String displayName} &&
            final Map<Object?, Object?> profile,
      } =>
        (_date(date), displayName, profilePhotoUrl(profile)),
      _ => throw StateError('no member for the signed-in user'),
    };
    final accountRows = accounts! as List<Object?>;
    final activeMembers = (memberRows! as List<Object?>).length;
    final alone = activeMembers < 2;
    return HubData(
      today: today,
      householdName: name,
      householdStartDate: startDate,
      memberStartDate: memberStart,
      activeMembers: activeMembers,
      displayName: displayName,
      avatarUrl: avatarUrl,
      unclassified: unclassified! as int,
      spendingByMonth: [
        for (final row in spending! as List<Object?>)
          if (row case {
            'shared_cents': final int shared,
            'personal_cents': final int personal,
          })
            shared + personal,
      ],
      hasBank: accountRows.any(
        (row) => switch (row) {
          {'kind': final String kind} => _bankKinds.contains(kind),
          _ => false,
        },
      ),
      cashSet: accountRows.any(
        (row) => switch (row) {
          {'kind': 'cash', 'opening_balance_cents': int()} => true,
          _ => false,
        },
      ),
      accountsTotalCents: alone ? pill! as int : null,
      netBalanceCents: alone
          ? null
          : switch (_rowWith(pill, 'member_id', memberId)) {
              {'net_cents': final int net} => net,
              _ => throw StateError('no balance for the signed-in user'),
            },
      paymentsToMake: alone ? 0 : _paymentsOf(pill, memberId),
      bankProblems: [
        for (final row in connections! as List<Object?>)
          if (_connection(row) case final connection?)
            ?bankProblemOf(connection, now),
      ],
    );
  }

  Future<List<Object?>> _members() async => await _client
      .from('members')
      .select(
        'id, start_date, '
        'profile:profiles!members_user_id_fkey'
        '(display_name, $profilePhotoColumns)',
      )
      .isFilter('left_at', null)
      .retry(enabled: false);

  /// The payments of the plan of [rows] of `member_balances()` that
  /// [memberId] makes.
  static int _paymentsOf(Object? rows, Object? memberId) => paymentPlan({
    for (final row in rows! as List<Object?>)
      if (row case {'member_id': final String id, 'net_cents': final int net})
        id: net,
  }).where((payment) => payment.payerId == memberId).length;

  /// The row of [rows] whose [key] is [value].
  static Object? _rowWith(Object? rows, String key, Object? value) {
    for (final row in rows! as List<Object?>) {
      if (row is Map && value != null && row[key] == value) return row;
    }
    return null;
  }

  static BankConnection? _connection(Object? row) => switch (row) {
    {
      'aspsp_name': final String name,
      'status': final String status,
      'valid_until': final String? validUntil,
      'last_sync_at': final String? lastSync,
      'last_success_at': final String? lastSuccess,
      'last_error': final String? lastError,
    } =>
      BankConnection(
        id: row['id'] as String?,
        bankName: name,
        status: status,
        validUntil: _time(validUntil),
        lastSyncAt: _time(lastSync),
        lastSuccessAt: _time(lastSuccess),
        lastError: lastError,
      ),
    _ => null,
  };

  static DateTime? _time(String? value) =>
      value == null ? null : DateTime.parse(value);

  static DateTime _date(String value) => dateOnly(DateTime.parse(value));
}
