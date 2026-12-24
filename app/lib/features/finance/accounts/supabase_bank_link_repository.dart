import 'package:homemade/features/finance/accounts/account_notes.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// [BankLinkRepository] on the Edge Functions of Enable Banking, with the
/// JWT of the signed-in user, and on `bank_connections`, `accounts`,
/// `members` and `my_eb_credentials()` under their policies.
class SupabaseBankLinkRepository implements BankLinkRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<AccountsOverview> readOverview() async {
    final memberId = await _client.rpc<Object?>('current_member_id');
    if (memberId is! String) {
      throw StateError('no member for the signed-in user');
    }
    final since = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: noteDays))
        .toIso8601String();
    final results = await Future.wait<Object?>([
      // The policies show the members of the own household only.
      _client.from('members').select('id, start_date, left_at'),
      // The policies show the own connections only.
      _client
          .from('bank_connections')
          .select(
            'id, aspsp_name, aspsp_country, status, valid_until, '
            'last_sync_at, last_success_at, last_error, updated_at',
          )
          .order('aspsp_name'),
      _client
          .from('accounts')
          .select(
            'id, display_name, kind, connection_id, identifier, '
            'cash_account_type, currency, preferred_balance_type, '
            'excluded_from_total, opening_balance_cents, archived_at, '
            'archived_by_server, version',
          )
          .eq('owner_member_id', memberId)
          .order('display_name'),
      readCredentials(),
      _client.rpc<List<Object?>>('my_accounts'),
      _client.rpc<Object?>('my_accounts_total'),
      _client
          .from('account_balances')
          .select(
            'account_id, currency, balance_type, amount_cents, fetched_at',
          ),
      _client
          .from('sync_runs')
          .select(
            'connection_id, account_id, status, trigger, started_at, '
            'error_code, history_incomplete, history_from, rows_invalid, '
            'purchase_already_classified',
          )
          .or(
            'started_at.gte.$since,history_incomplete.is.true,'
            'error_code.eq.paypal_email_taken',
          )
          .order('started_at', ascending: false)
          .limit(1000),
      _client.from('paypal_emails').select('email'),
    ]);
    final [
      memberRows,
      connectionRows,
      accountRows,
      credentials,
      shownRows,
      total,
      balanceRows,
      runRows,
      emailRows,
    ] = results;

    DateTime? startDate;
    var otherMembers = false;
    for (final row in memberRows! as List<Object?>) {
      if (row case {'id': final String id, 'start_date': final String date}) {
        if (id == memberId) {
          startDate = dateOnly(DateTime.parse(date));
        } else if (row['left_at'] == null) {
          otherMembers = true;
        }
      }
    }
    if (startDate == null) {
      throw StateError('no member for the signed-in user');
    }

    final shown = <String, AccountBalance>{};
    for (final row in shownRows! as List<Object?>) {
      if (row case {
        'account_id': final String id,
        'balance_cents': final num cents,
      }) {
        shown[id] = AccountBalance(
          currency: 'EUR',
          type: row['balance_type'] as String? ?? '',
          cents: cents.toInt(),
          fetchedAt: _time(row['balance_fetched_at'] as String?)?.toLocal(),
        );
      }
    }
    final balances = <String, List<AccountBalance>>{};
    for (final row in balanceRows! as List<Object?>) {
      if (row case {
        'account_id': final String id,
        'currency': final String currency,
        'balance_type': final String type,
        'amount_cents': final num cents,
      }) {
        (balances[id] ??= []).add(
          AccountBalance(
            currency: currency,
            type: type,
            cents: cents.toInt(),
            fetchedAt: _time(row['fetched_at'] as String?)?.toLocal(),
          ),
        );
      }
    }

    final runs = [
      for (final row in runRows! as List<Object?>)
        if (row case {
          'connection_id': final String connectionId,
          'status': final String status,
          'trigger': final String trigger,
          'started_at': final String startedAt,
        })
          SyncRunRow(
            connectionId: connectionId,
            accountId: row['account_id'] as String?,
            status: status,
            trigger: trigger,
            startedAt: DateTime.parse(startedAt),
            errorCode: row['error_code'] as String?,
            historyIncomplete: row['history_incomplete'] == true,
            historyFrom: switch (row['history_from']) {
              final String date => dateOnly(DateTime.parse(date)),
              _ => null,
            },
            rowsInvalid: (row['rows_invalid'] as num?)?.toInt() ?? 0,
            purchaseAlreadyClassified:
                (row['purchase_already_classified'] as num?)?.toInt() ?? 0,
          ),
    ];
    final rows = [
      for (final row in accountRows! as List<Object?>)
        if (row case {
          'id': final String id,
          'display_name': final String name,
          'kind': final String kind,
          'version': final num version,
        })
          (row: row, id: id, name: name, kind: kind, version: version.toInt()),
    ];
    final notes = syncNotes(
      rows: runs,
      memberStart: startDate,
      now: DateTime.now(),
      paypalAccounts: [
        for (final account in rows)
          if (account.row['connection_id'] case final String connectionId
              when account.kind == 'paypal')
            (
              id: account.id,
              connectionId: connectionId,
              email: account.row['identifier'] as String?,
            ),
      ],
      ownEmails: {
        for (final row in emailRows! as List<Object?>)
          if (row case {'email': final String email}) email.toLowerCase(),
      },
    );

    final accounts = [
      for (final account in rows)
        OwnAccount(
          id: account.id,
          kind: account.kind,
          name: account.name,
          version: account.version,
          connectionId: account.row['connection_id'] as String?,
          identifier: account.row['identifier'] as String?,
          cashAccountType: account.row['cash_account_type'] as String?,
          currency: account.row['currency'] as String? ?? 'EUR',
          preferredBalanceType:
              account.row['preferred_balance_type'] as String?,
          excludedFromTotal: account.row['excluded_from_total'] == true,
          openingBalanceCents: (account.row['opening_balance_cents'] as num?)
              ?.toInt(),
          archived: account.row['archived_at'] != null,
          archivedByServer: account.row['archived_by_server'] == true,
          balance: shown[account.id],
          balances: balances[account.id] ?? const [],
          lastRunOk: notes.lastOk[account.id],
          notes: notes.accounts[account.id] ?? const [],
        ),
    ];
    final linked = <String, List<LinkedAccount>>{};
    for (final account in accounts) {
      if (account.connectionId case final connectionId?
          when !account.archived) {
        (linked[connectionId] ??= []).add(
          LinkedAccount(id: account.id, name: account.name, kind: account.kind),
        );
      }
    }
    return AccountsOverview(
      memberStartDate: startDate,
      credentials: credentials as EbCredentials?,
      connections: [
        for (final row in connectionRows! as List<Object?>)
          ?_connection(row, linked),
      ],
      accounts: accounts,
      total: (total as num?)?.toInt() ?? 0,
      otherMembers: otherMembers,
      connectionNotes: notes.connections,
    );
  }

  @override
  Future<List<({String id, String bankName})>> readActiveConnections() async {
    final rows = await _client
        .from('bank_connections')
        .select('id, aspsp_name')
        .eq('status', 'active')
        .order('aspsp_name');
    return [
      for (final row in rows)
        if (row case {'id': final String id, 'aspsp_name': final String name})
          (id: id, bankName: name),
    ];
  }

  @override
  Future<SyncStart> startSync(String connectionId) async {
    final response = await _client.functions.invoke(
      'eb-sync',
      body: {'connection_id': connectionId, 'trigger': 'manual'},
    );
    return switch (response.data) {
      {'run_id': final String runId, 'status': final String status} => (
        runId: runId,
        skipped: status == 'skipped',
      ),
      _ => throw StateError('eb-sync answered without a run'),
    };
  }

  @override
  Future<SyncRunState> readSyncRun(String runId) async {
    final results = await Future.wait<List<Map<String, dynamic>>>([
      _client
          .from('sync_runs')
          .select('status, error_code')
          .eq('id', runId)
          .limit(1),
      _client
          .from('sync_runs')
          .select('status, transactions_created')
          .eq('run_id', runId),
    ]);
    final [run, accounts] = results;
    final row = run.firstOrNull;
    if (row case {'status': final String status}) {
      return SyncRunState(
        status: status,
        errorCode: row['error_code'] as String?,
        transactionsCreated: accounts.fold(
          0,
          (sum, account) =>
              sum + ((account['transactions_created'] as num?)?.toInt() ?? 0),
        ),
        accountsFailed: accounts
            .where((account) => account['status'] != 'ok')
            .length,
      );
    }
    throw StateError('no run');
  }

  @override
  Future<void> updateAccount(String id, AccountChange change) async {
    final values = <String, Object?>{
      'display_name': ?change.name,
      if (change.defaultBalanceType)
        'preferred_balance_type': null
      else
        'preferred_balance_type': ?change.preferredBalanceType,
      'excluded_from_total': ?change.excludedFromTotal,
      'opening_balance_cents': ?change.openingBalanceCents,
      if (change.archived case final archived?)
        'archived_at': archived
            ? DateTime.now().toUtc().toIso8601String()
            : null,
    };
    if (values.isEmpty) return;
    await _client.from('accounts').update(values).eq('id', id).select('id');
  }

  @override
  Future<String> createManualAccount({
    required String name,
    required ManualAccountType type,
    int? openingBalanceCents,
  }) async {
    final memberId = await _client.rpc<Object?>('current_member_id');
    final householdId = await _client.rpc<Object?>('current_household_id');
    if (memberId is! String || householdId is! String) {
      throw StateError('no member for the signed-in user');
    }
    // The id comes from the app: the select policy of the accounts does not
    // see the new row in the same statement, so `insert ... returning` is
    // refused by RLS.
    final id = const Uuid().v4();
    await _client.from('accounts').insert({
      'id': id,
      'household_id': householdId,
      'owner_member_id': memberId,
      'kind': 'manual',
      'currency': 'EUR',
      'display_name': name,
      'cash_account_type': type.code,
      'opening_balance_cents': ?openingBalanceCents,
    });
    return id;
  }

  @override
  Future<OpResult> deleteManualAccount(
    String id, {
    required int version,
  }) async => OpResult.fromJson(
    await _client.rpc<Map<String, Object?>>(
      'delete_manual_account',
      params: {'account_id': id, 'version': version},
    ),
  );

  @override
  Future<EbCredentials?> readCredentials() async {
    final rows = await _client.rpc<List<Object?>>('my_eb_credentials');
    for (final row in rows) {
      if (row case {
        'app_id': final String appId,
        'updated_at': final String updatedAt,
      }) {
        return EbCredentials(
          appId: appId,
          updatedAt: DateTime.parse(updatedAt).toLocal(),
        );
      }
    }
    return null;
  }

  @override
  Future<int> saveCredentials({
    required String appId,
    required String privateKey,
  }) async {
    final response = await _client.functions.invoke(
      'eb-credentials',
      body: {'app_id': appId, 'private_key': privateKey},
    );
    return switch (response.data) {
      {'connections_stopped': final int stopped} => stopped,
      _ => 0,
    };
  }

  @override
  Future<bool> deleteCredentials() async {
    final response = await _client.functions.invoke(
      'eb-credentials',
      method: HttpMethod.delete,
      body: const <String, Object?>{},
    );
    return switch (response.data) {
      {'deleted': final bool deleted} => deleted,
      _ => false,
    };
  }

  @override
  Future<List<LinkableBank>> listBanks() async {
    final response = await _client.functions.invoke(
      'eb-banks',
      body: const {'aspsp_country': 'IT'},
    );
    final banks = switch (response.data) {
      {'banks': final List<Object?> banks} => banks,
      _ => throw StateError('eb-banks answered without banks'),
    };
    return [
      for (final row in banks)
        if (row case {
          'name': final String name,
          'country': final String country,
          'maximum_consent_validity': final num validity,
        })
          LinkableBank(
            name: name,
            country: country,
            maximumConsentValidity: Duration(seconds: validity.toInt()),
            logo: _logo(row['logo']),
            beta: row['beta'] == true,
          ),
    ];
  }

  @override
  Future<Uri> startLink(LinkableBank bank) async {
    final response = await _client.functions.invoke(
      'eb-link-start',
      body: {'aspsp_name': bank.name, 'aspsp_country': bank.country},
    );
    final url = switch (response.data) {
      {'url': final String url} => Uri.tryParse(url),
      _ => null,
    };
    if (url == null || url.scheme != 'https') {
      throw StateError('eb-link-start answered without an address');
    }
    return url;
  }

  static Uri? _logo(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }

  static OwnConnection? _connection(
    Object? row,
    Map<String, List<LinkedAccount>> accounts,
  ) => switch (row) {
    {
      'id': final String id,
      'aspsp_name': final String name,
      'aspsp_country': final String country,
      'status': final String status,
      'valid_until': final String? validUntil,
      'last_sync_at': final String? lastSync,
      'last_success_at': final String? lastSuccess,
      'last_error': final String? lastError,
      'updated_at': final String updatedAt,
    } =>
      OwnConnection(
        id: id,
        bankName: name,
        country: country,
        status: status,
        updatedAt: DateTime.parse(updatedAt),
        validUntil: _time(validUntil),
        lastSyncAt: _time(lastSync),
        lastSuccessAt: _time(lastSuccess),
        lastError: lastError,
        accounts: accounts[id] ?? const [],
      ),
    _ => null,
  };

  static DateTime? _time(String? value) =>
      value == null ? null : DateTime.parse(value);
}
