import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'bank_link_repository.g.dart';

/// Codes of the errors of the Edge Functions of the banks
/// (`docs/spec/sincronizzazione.md`, sections 2 and 3), as the screens
/// tell them, plus the failures with no code.
enum BankLinkError {
  /// The person has no Enable Banking application, nor the global one.
  noCredentials('no_credentials'),

  /// Enable Banking refused the application or its key.
  invalidCredentials('invalid_credentials'),

  /// The bank is no longer in the list of Enable Banking.
  bankNotFound('bank_not_found'),

  /// The account cannot link banks (a demo account on a real household).
  memberNotEligible('member_not_eligible'),

  /// The request did not have the right shape.
  invalidRequest('invalid_request'),

  /// The connection to sync is not an own one any more.
  connectionNotFound('connection_not_found'),

  /// The connection to sync is not active (consent over, closed).
  connectionNotActive('connection_not_active'),

  /// No answer: no network, a timeout, a connection that dropped.
  connection('connection'),

  /// Any other answer: Enable Banking down (`502`), `internal`, a code the
  /// app does not know.
  server('server');

  new(this.code);

  /// The code in `{"error": code}`, or the name of the failure.
  final String code;

  /// The error behind [error], thrown by [BankLinkRepository].
  static BankLinkError of(Object error) {
    switch (error) {
      case FunctionsFetchException():
        return connection;
      case FunctionException(:final details):
        if (details case {'error': final String code}) {
          for (final value in values) {
            if (value.code == code && value != connection) return value;
          }
        }
        return server;
      case SocketException() || TimeoutException() || HttpException():
        return connection;
      // An answer the app cannot read: no missing network.
      case StateError() || TypeError():
        return server;
    }
    return switch (RemoteFailure.of(error)) {
      RemoteFailure.connection => connection,
      RemoteFailure.server => server,
    };
  }
}

/// Code of [error] for the logs: the code of the function, or the kind of
/// failure. Never the message, nor a value.
String bankLinkErrorCode(Object error) => switch (error) {
  FunctionException(:final status) =>
    'function $status ${BankLinkError.of(error).code}',
  _ => remoteErrorCode(error),
};

/// The Enable Banking application of the signed-in person, as
/// `my_eb_credentials()` gives it: never the key.
@immutable
class EbCredentials {
  const new({required this.appId, required this.updatedAt});

  /// The Application ID.
  final String appId;

  /// When it was set or replaced, local time.
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) =>
      other is EbCredentials &&
      other.appId == appId &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(appId, updatedAt);

  @override
  String toString() => 'EbCredentials()';
}

/// A bank that can be linked, from `eb-banks`.
@immutable
class LinkableBank {
  const new({
    required this.name,
    required this.country,
    required this.maximumConsentValidity,
    this.logo,
    this.beta = false,
  });

  /// The bank as Enable Banking names it.
  final String name;

  /// ISO 3166 code: `IT`.
  final String country;

  /// The longest consent the bank gives.
  final Duration maximumConsentValidity;

  /// An https address of the logo, or null.
  final Uri? logo;

  final bool beta;

  @override
  bool operator ==(Object other) =>
      other is LinkableBank &&
      other.name == name &&
      other.country == country &&
      other.maximumConsentValidity == maximumConsentValidity &&
      other.logo == logo &&
      other.beta == beta;

  @override
  int get hashCode =>
      Object.hash(name, country, maximumConsentValidity, logo, beta);
}

/// An account of a bank of the signed-in person, not archived.
@immutable
class LinkedAccount {
  const new({required this.id, required this.name, required this.kind});

  final String id;

  /// `display_name`.
  final String name;

  /// `bank`, `card` or `paypal`.
  final String kind;

  @override
  bool operator ==(Object other) =>
      other is LinkedAccount &&
      other.id == id &&
      other.name == name &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, name, kind);
}

/// A connection of the own member to a bank, with its accounts.
@immutable
class OwnConnection {
  const new({
    required this.id,
    required this.bankName,
    required this.country,
    required this.status,
    required this.updatedAt,
    this.validUntil,
    this.lastSyncAt,
    this.lastSuccessAt,
    this.lastError,
    this.accounts = const [],
  });

  final String id;

  /// The bank as Enable Banking names it.
  final String bankName;
  final String country;

  /// `pending`, `active`, `expired`, `revoked` or `error`.
  final String status;

  /// Last change of the row (the server's clock).
  final DateTime updatedAt;

  final DateTime? validUntil;
  final DateTime? lastSyncAt;
  final DateTime? lastSuccessAt;

  /// A code, such as `consent_revoked`.
  final String? lastError;

  /// Its accounts not archived, by name.
  final List<LinkedAccount> accounts;

  @override
  bool operator ==(Object other) =>
      other is OwnConnection &&
      other.id == id &&
      other.bankName == bankName &&
      other.country == country &&
      other.status == status &&
      other.updatedAt == updatedAt &&
      other.validUntil == validUntil &&
      other.lastSyncAt == lastSyncAt &&
      other.lastSuccessAt == lastSuccessAt &&
      other.lastError == lastError &&
      listEquals(other.accounts, accounts);

  @override
  int get hashCode => Object.hash(
    id,
    bankName,
    country,
    status,
    updatedAt,
    validUntil,
    lastSyncAt,
    lastSuccessAt,
    lastError,
    Object.hashAll(accounts),
  );
}

/// A balance of an account read from the bank (`account_balances`).
@immutable
class AccountBalance {
  const new({
    required this.currency,
    required this.type,
    required this.cents,
    this.fetchedAt,
  });

  /// ISO 4217.
  final String currency;

  /// `ITAV`, `CLAV`, `XPCD`, `ITBD`, `CLBD`, `OTHR`…
  final String type;
  final int cents;
  final DateTime? fetchedAt;

  @override
  bool operator ==(Object other) =>
      other is AccountBalance &&
      other.currency == currency &&
      other.type == type &&
      other.cents == cents &&
      other.fetchedAt == fetchedAt;

  @override
  int get hashCode => Object.hash(currency, type, cents, fetchedAt);
}

/// An account of the own member, of any kind, archived ones too
/// (`docs/spec/conti.md`, section 0).
@immutable
class OwnAccount {
  const new({
    required this.id,
    required this.kind,
    required this.name,
    required this.version,
    this.connectionId,
    this.identifier,
    this.cashAccountType,
    this.currency = 'EUR',
    this.preferredBalanceType,
    this.excludedFromTotal = false,
    this.openingBalanceCents,
    this.archived = false,
    this.archivedByServer = false,
    this.balance,
    this.balances = const [],
    this.lastRunOk,
    this.notes = const [],
  });

  final String id;

  /// `bank`, `card`, `paypal`, `cash` or `manual`.
  final String kind;

  /// `display_name`.
  final String name;

  /// The `version` of the row.
  final int version;

  /// The connection of a bank, card or PayPal account.
  final String? connectionId;

  /// IBAN, masked card or PayPal email; only the owner reads it.
  final String? identifier;

  /// `CACC`, `CARD`, `OTHR`…
  final String? cashAccountType;

  /// ISO 4217, or `XXX` for an account in several currencies (PayPal).
  final String currency;

  final String? preferredBalanceType;
  final bool excludedFromTotal;

  /// Cash and manual accounts: the balance at the start date; null = not
  /// given.
  final int? openingBalanceCents;

  final bool archived;

  /// Archived by a renewal that no longer returned it: "Non più
  /// autorizzato".
  final bool archivedByServer;

  /// The balance shown, from `my_accounts()`; null without a balance in
  /// EUR.
  final AccountBalance? balance;

  /// Every balance read from the bank, any currency and type.
  final List<AccountBalance> balances;

  /// Whether the last sync of the account went well; null when unknown.
  final bool? lastRunOk;

  /// The notes of `sync_runs` for H2 (H1.4), in Italian.
  final List<String> notes;

  /// A bank, card or PayPal account.
  bool get fromBank => connectionId != null;

  @override
  bool operator ==(Object other) =>
      other is OwnAccount &&
      other.id == id &&
      other.kind == kind &&
      other.name == name &&
      other.version == version &&
      other.connectionId == connectionId &&
      other.identifier == identifier &&
      other.cashAccountType == cashAccountType &&
      other.currency == currency &&
      other.preferredBalanceType == preferredBalanceType &&
      other.excludedFromTotal == excludedFromTotal &&
      other.openingBalanceCents == openingBalanceCents &&
      other.archived == archived &&
      other.archivedByServer == archivedByServer &&
      other.balance == balance &&
      listEquals(other.balances, balances) &&
      other.lastRunOk == lastRunOk &&
      listEquals(other.notes, notes);

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    name,
    version,
    connectionId,
    identifier,
    cashAccountType,
    currency,
    preferredBalanceType,
    excludedFromTotal,
    openingBalanceCents,
    archived,
    archivedByServer,
    balance,
    Object.hashAll(balances),
    lastRunOk,
    Object.hashAll(notes),
  );
}

/// What H1 and H2 show: the own banks and accounts, the total, the own
/// application and the start date of the own member.
@immutable
class AccountsOverview {
  const new({
    required this.connections,
    required this.memberStartDate,
    this.credentials,
    this.accounts = const [],
    this.total = 0,
    this.otherMembers = false,
    this.connectionNotes = const {},
  });

  /// The own connections, by bank name.
  final List<OwnConnection> connections;

  /// Null without an own application.
  final EbCredentials? credentials;

  /// Start date of the own member, a local date at midnight.
  final DateTime memberStartDate;

  /// Every own account, archived ones too.
  final List<OwnAccount> accounts;

  /// `my_accounts_total()`, in cents of EUR.
  final int total;

  /// Whether the household has other active members ("Gli altri membri
  /// vedono i loro conti.").
  final bool otherMembers;

  /// The notes of `sync_runs` of each connection (H1.4), by its id.
  final Map<String, List<String>> connectionNotes;

  /// The own account [id], or null.
  OwnAccount? account(String id) {
    for (final account in accounts) {
      if (account.id == id) return account;
    }
    return null;
  }

  /// The own connection [id], or null.
  OwnConnection? connection(String? id) {
    for (final connection in connections) {
      if (connection.id == id) return connection;
    }
    return null;
  }
}

/// A change of an own account: only what is not null changes.
@immutable
class AccountChange {
  const new({
    this.name,
    this.preferredBalanceType,
    this.defaultBalanceType = false,
    this.excludedFromTotal,
    this.openingBalanceCents,
    this.archived,
  });

  /// The new `display_name`.
  final String? name;

  /// The type of balance chosen; with [defaultBalanceType] back to null.
  final String? preferredBalanceType;
  final bool defaultBalanceType;

  final bool? excludedFromTotal;
  final int? openingBalanceCents;
  final bool? archived;
}

/// The type of a manual account (H5), in `cash_account_type`.
enum ManualAccountType {
  account('CACC', 'Conto'),
  card('CARD', 'Carta di credito'),
  other('OTHR', 'Altro');

  new(this.code, this.label);

  final String code;
  final String label;

  static ManualAccountType? of(String? code) {
    for (final type in values) {
      if (type.code == code) return type;
    }
    return null;
  }
}

/// A sync asked by hand: the run of `eb-sync`, or `skipped` when one was
/// already running.
typedef SyncStart = ({String runId, bool skipped});

/// The state of a run of `sync_runs` read back.
@immutable
class SyncRunState {
  const new({
    required this.status,
    this.errorCode,
    this.transactionsCreated = 0,
    this.accountsFailed = 0,
  });

  /// `running`, `ok`, `partial`, `error` or `skipped`.
  final String status;
  final String? errorCode;

  /// New movements of the accounts of the run.
  final int transactionsCreated;

  /// Accounts of the run not imported.
  final int accountsFailed;

  bool get running => status == 'running';
}

/// The banks of the signed-in person, through the Edge Functions of Enable
/// Banking (`eb-credentials`, `eb-banks`, `eb-link-start`) and the tables
/// she reads under their policies.
///
/// Every method throws when the request fails: [BankLinkError.of] tells
/// why.
abstract interface class BankLinkRepository {
  /// The own connections with their accounts, the own application and the
  /// start date of the own member.
  Future<AccountsOverview> readOverview();

  /// The own Enable Banking application, or null without one.
  Future<EbCredentials?> readCredentials();

  /// Sends [appId] and [privateKey] to `eb-credentials`, which proves them
  /// and saves them. Returns how many connections it stopped (another
  /// application). The key is not kept anywhere.
  Future<int> saveCredentials({
    required String appId,
    required String privateKey,
  });

  /// Deletes the own application; false if there was none.
  Future<bool> deleteCredentials();

  /// The banks of Italy that can be linked, by name.
  Future<List<LinkableBank>> listBanks();

  /// Starts the link of [bank] and returns the address of the bank.
  Future<Uri> startLink(LinkableBank bank);

  /// The own connections that sync: `active`, with their bank name.
  Future<List<({String id, String bankName})>> readActiveConnections();

  /// Starts a sync of the own connection [connectionId] by hand
  /// (`eb-sync` with the JWT of the user).
  Future<SyncStart> startSync(String connectionId);

  /// The run [runId] of `sync_runs`.
  Future<SyncRunState> readSyncRun(String runId);

  /// Changes the own account [id].
  Future<void> updateAccount(String id, AccountChange change);

  /// Creates a manual account and returns its id.
  Future<String> createManualAccount({
    required String name,
    required ManualAccountType type,
    int? openingBalanceCents,
  });

  /// Deletes the own manual account [id] with its movements
  /// (`delete_manual_account`), if it is still at [version].
  Future<OpResult> deleteManualAccount(String id, {required int version});
}

@Riverpod(keepAlive: true)
BankLinkRepository bankLinkRepository(Ref ref) => throw StateError(
  'bankLinkRepositoryProvider must be overridden at startup',
);
