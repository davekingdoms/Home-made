import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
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

/// What H1 shows: the own banks and accounts, the own application and the
/// start date of the own member.
@immutable
class AccountsOverview {
  const new({
    required this.connections,
    required this.memberStartDate,
    this.credentials,
  });

  /// The own connections, by bank name.
  final List<OwnConnection> connections;

  /// Null without an own application.
  final EbCredentials? credentials;

  /// Start date of the own member, a local date at midnight.
  final DateTime memberStartDate;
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
}

@Riverpod(keepAlive: true)
BankLinkRepository bankLinkRepository(Ref ref) => throw StateError(
  'bankLinkRepositoryProvider must be overridden at startup',
);
