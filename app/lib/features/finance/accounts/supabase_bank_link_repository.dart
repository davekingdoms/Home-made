import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [BankLinkRepository] on the Edge Functions of Enable Banking, with the
/// JWT of the signed-in user, and on `bank_connections`, `accounts`,
/// `members` and `my_eb_credentials()` under their policies.
class SupabaseBankLinkRepository implements BankLinkRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// Kinds of the accounts that come from a bank.
  static const _bankKinds = ['bank', 'card', 'paypal'];

  @override
  Future<AccountsOverview> readOverview() async {
    final memberId = await _client.rpc<Object?>('current_member_id');
    if (memberId is! String) {
      throw StateError('no member for the signed-in user');
    }
    final results = await Future.wait<Object?>([
      _client
          .from('members')
          .select('start_date')
          .eq('id', memberId)
          .maybeSingle(),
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
          .select('id, display_name, kind, connection_id')
          .eq('owner_member_id', memberId)
          .inFilter('kind', _bankKinds)
          .isFilter('archived_at', null)
          .order('display_name'),
      readCredentials(),
    ]);
    final [member, connectionRows, accountRows, credentials] = results;
    final startDate = switch (member) {
      {'start_date': final String date} => dateOnly(DateTime.parse(date)),
      _ => throw StateError('no member for the signed-in user'),
    };
    final accounts = <String, List<LinkedAccount>>{};
    for (final row in accountRows! as List<Object?>) {
      if (row case {
        'id': final String id,
        'display_name': final String name,
        'kind': final String kind,
        'connection_id': final String connectionId,
      }) {
        (accounts[connectionId] ??= []).add(
          LinkedAccount(id: id, name: name, kind: kind),
        );
      }
    }
    return AccountsOverview(
      memberStartDate: startDate,
      credentials: credentials as EbCredentials?,
      connections: [
        for (final row in connectionRows! as List<Object?>)
          ?_connection(row, accounts),
      ],
    );
  }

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
