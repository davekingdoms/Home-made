import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [SummaryRepository] on the tables and the read functions of
/// `docs/spec/schema.md`, under the policies of the signed-in user. The
/// accounts come from [BankLinkRepository.readOverview], as in H1, so that
/// C1 and H1 say the same.
class SupabaseSummaryRepository implements SummaryRepository {
  const new(this._client, this._banks);

  final SupabaseClient _client;
  final BankLinkRepository _banks;

  /// Settlements read at most: the history of C3 included.
  static const settlementLimit = 500;

  @override
  Future<SummaryData> readSummary(DateTime now) async {
    final today = dateOnly(now);
    // Nothing is retried: without network the Summary shows what it has.
    final results = await Future.wait<Object?>([
      _client
          .from('households')
          .select('start_date')
          .maybeSingle()
          .retry(enabled: false),
      // Every member, the ones who left too: their profile is not visible,
      // and they show as "Ex membro".
      _client
          .from('members')
          .select(
            'id, start_date, left_at, joined_at, '
            'profile:profiles!members_user_id_fkey'
            '(display_name, avatar_url, paypal_me)',
          )
          .order('joined_at')
          .retry(enabled: false),
      _client.rpc<Object?>('current_member_id').retry(enabled: false),
      _client.rpc<Object?>('unclassified_count').retry(enabled: false),
      _client
          .rpc<Object?>(
            'my_spending_by_month',
            params: {'today': isoDate(today), 'months': 1},
          )
          .retry(enabled: false),
      _client.rpc<Object?>('member_balances').retry(enabled: false),
      // The policies show the own ones only.
      _client
          .from('settlements')
          .select(
            'id, payer_member_id, payee_member_id, amount_cents, '
            'currency, settled_on, payer_transaction_id, '
            'payee_transaction_id',
          )
          .isFilter('deleted_at', null)
          .eq('currency', 'EUR')
          .order('settled_on', ascending: false)
          .order('created_at', ascending: false)
          .limit(settlementLimit)
          .retry(enabled: false),
      _client
          .from('initial_balances')
          .select('member_id, amount_cents')
          .retry(enabled: false),
      _banks.readOverview(),
    ]);
    final [
      household,
      memberRows,
      memberId,
      unclassified,
      spending,
      balanceRows,
      settlementRows,
      initialRows,
      overview,
    ] = results;

    final householdStart = switch (household) {
      {'start_date': final String date} => _date(date),
      _ => throw StateError('no household for the signed-in user'),
    };
    if (memberId is! String) {
      throw StateError('no member for the signed-in user');
    }
    DateTime? memberStart;
    final members = <SummaryMember>[];
    for (final row in memberRows! as List<Object?>) {
      if (row case {
        'id': final String id,
        'start_date': final String date,
        'left_at': final String? leftAt,
      }) {
        if (id == memberId) memberStart = _date(date);
        final profile = row['profile'];
        members.add(
          SummaryMember(
            id: id,
            active: leftAt == null,
            name: profile is Map ? profile['display_name'] as String? : null,
            avatarUrl: profile is Map ? profile['avatar_url'] as String? : null,
            paypalMe: profile is Map ? profile['paypal_me'] as String? : null,
          ),
        );
      }
    }
    if (memberStart == null) {
      throw StateError('no member for the signed-in user');
    }
    final (
      shared,
      personal,
    ) = switch ((spending! as List<Object?>).lastOrNull) {
      {
        'shared_cents': final int shared,
        'personal_cents': final int personal,
      } =>
        (shared, personal),
      _ => (0, 0),
    };
    final initial = initialRows! as List<Object?>;
    return SummaryData(
      today: today,
      memberId: memberId,
      householdStartDate: householdStart,
      memberStartDate: memberStart,
      members: members,
      balances: {
        for (final row in balanceRows! as List<Object?>)
          if (row case {
            'member_id': final String id,
            'net_cents': final int net,
          })
            id: net,
      },
      settlements: [
        for (final row in settlementRows! as List<Object?>)
          if (row case {
            'id': final String id,
            'payer_member_id': final String payer,
            'payee_member_id': final String payee,
            'amount_cents': final int cents,
            'settled_on': final String date,
          })
            SummarySettlement(
              id: id,
              payerId: payer,
              payeeId: payee,
              cents: cents,
              settledOn: _date(date),
              linked:
                  row['payer_transaction_id'] != null ||
                  row['payee_transaction_id'] != null,
            ),
      ],
      initialBalances: initial.isEmpty
          ? null
          : {
              for (final row in initial)
                if (row case {
                  'member_id': final String id,
                  'amount_cents': final int cents,
                })
                  id: cents,
            },
      sharedCents: shared,
      personalCents: personal,
      accounts: summaryAccountsOf(overview! as AccountsOverview, now),
      unclassified: unclassified! as int,
      bankProblems: [
        for (final connection in (overview as AccountsOverview).connections)
          ?bankProblemOf(
            BankConnection(
              id: connection.id,
              bankName: connection.bankName,
              status: connection.status,
              validUntil: connection.validUntil,
              lastSyncAt: connection.lastSyncAt,
              lastSuccessAt: connection.lastSuccessAt,
              lastError: connection.lastError,
            ),
            now,
          ),
      ],
    );
  }

  static DateTime _date(String value) => dateOnly(DateTime.parse(value));
}

/// The card "I tuoi conti" of [overview] at [now], the time of the device,
/// with the rules of H1 (`docs/spec/conti.md`).
SummaryAccounts summaryAccountsOf(AccountsOverview overview, DateTime now) {
  final hasCredentials = overview.credentials != null;
  final statusOf = <String, BankStatus>{};
  final lastSuccess = <DateTime>[];
  for (final connection in overview.connections) {
    final status = bankStatusOf(
      connection,
      now,
      hasCredentials: hasCredentials,
    );
    if (status == null) continue;
    statusOf[connection.id] = status;
    if (connection.lastSuccessAt case final time?) lastSuccess.add(time);
  }
  lastSuccess.sort();
  OwnAccount? cash;
  var hasAccounts = false;
  var hasBank = false;
  var notUpdated = 0;
  for (final account in overview.accounts) {
    if (account.archived) continue;
    if (account.kind == 'cash') cash ??= account;
    if (account.fromBank) hasBank = true;
    if (account.fromBank ||
        account.kind == 'manual' ||
        account.openingBalanceCents != null) {
      hasAccounts = true;
    }
    if (isNotUpdated(account, statusOf[account.connectionId])) notUpdated++;
  }
  return SummaryAccounts(
    totalCents: overview.total,
    hasAccounts: hasAccounts,
    hasBank: hasBank,
    notUpdated: notUpdated,
    lastSuccessAt: lastSuccess.lastOrNull,
    cashAccountId: cash?.id,
    cashOpeningSet: cash?.openingBalanceCents != null,
  );
}
