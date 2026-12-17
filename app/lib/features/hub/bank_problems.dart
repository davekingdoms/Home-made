import 'package:flutter/foundation.dart';
import 'package:homemade/features/household/household_dates.dart';

/// How close the end of a consent is before the hub says so, in days of the
/// local calendar: provvisoria, chat 10.
const consentExpiringDays = 7;

/// What is wrong with a connection to a bank. A connection has at most one
/// problem, the first that applies in this order.
enum BankProblemKind {
  /// The consent is over: the bank has to be linked again.
  consentExpired,

  /// The last sync that ended did not go well.
  syncFailed,

  /// The consent ends within [consentExpiringDays].
  consentExpiring,
}

/// A connection of the own member to a bank, as `bank_connections` has it.
@immutable
class BankConnection {
  const new({
    required this.bankName,
    required this.status,
    this.id,
    this.validUntil,
    this.lastSyncAt,
    this.lastSuccessAt,
    this.lastError,
  });

  /// The id of the connection.
  final String? id;

  /// The bank as Enable Banking names it.
  final String bankName;

  /// `pending`, `active`, `expired`, `revoked` or `error`.
  final String status;

  final DateTime? validUntil;
  final DateTime? lastSyncAt;
  final DateTime? lastSuccessAt;

  /// A code, such as `consent_revoked`.
  final String? lastError;
}

/// A connection with a problem, for the notices of the hub.
@immutable
class BankProblem {
  const new({
    required this.kind,
    required this.bankName,
    this.daysLeft,
    this.connectionId,
  });

  /// The problem of [json], written by [toJson]; null when it is not one.
  static BankProblem? fromJson(Object? json) => switch (json) {
    {
      'kind': final String kind,
      'bank_name': final String bankName,
      'days_left': final int? daysLeft,
    } =>
      BankProblem(
        kind: BankProblemKind.values.byName(kind),
        bankName: bankName,
        daysLeft: daysLeft,
        connectionId: json['connection_id'] as String?,
      ),
    _ => null,
  };

  final BankProblemKind kind;
  final String bankName;

  /// The connection, for "Riprova" and "Rinnova"; null in a snapshot saved
  /// before iteration 7.3.
  final String? connectionId;

  /// Days to the end of the consent, in the local calendar; only with
  /// [BankProblemKind.consentExpiring].
  final int? daysLeft;

  @override
  bool operator ==(Object other) =>
      other is BankProblem &&
      other.kind == kind &&
      other.bankName == bankName &&
      other.daysLeft == daysLeft &&
      other.connectionId == connectionId;

  @override
  int get hashCode => Object.hash(kind, bankName, daysLeft, connectionId);

  /// The problem as the snapshots in the cache of the finances keep it.
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'bank_name': bankName,
    'days_left': daysLeft,
    'connection_id': connectionId,
  };

  @override
  String toString() => 'BankProblem(${kind.name}, $daysLeft)';
}

/// The problem of [connection] at [now], the time of the device; null when
/// there is none (`docs/spec/hub.md`).
BankProblem? bankProblemOf(BankConnection connection, DateTime now) {
  BankProblem problem(BankProblemKind kind, {int? daysLeft}) => BankProblem(
    kind: kind,
    bankName: connection.bankName,
    daysLeft: daysLeft,
    connectionId: connection.id,
  );

  final active = connection.status == 'active';
  final validUntil = connection.validUntil;
  // The job that marks it may not have run yet.
  final over = validUntil != null && !validUntil.isAfter(now);
  switch (connection.status) {
    case 'expired':
    case 'revoked' when connection.lastError == 'consent_revoked':
    case 'active' when over:
      return problem(BankProblemKind.consentExpired);
    case 'error':
      return problem(BankProblemKind.syncFailed);
  }
  if (!active) return null;

  // finish_sync_run moves last_sync_at at every end, last_success_at only
  // when all went well.
  final lastSync = connection.lastSyncAt;
  final lastSuccess = connection.lastSuccessAt;
  if (lastSync != null &&
      (lastSuccess == null || lastSuccess.isBefore(lastSync))) {
    return problem(BankProblemKind.syncFailed);
  }

  if (validUntil != null) {
    final daysLeft = _calendarDays(now, validUntil.toLocal());
    if (daysLeft <= consentExpiringDays) {
      return problem(BankProblemKind.consentExpiring, daysLeft: daysLeft);
    }
  }
  return null;
}

/// Days from the date of [from] to the one of [to], whatever the time and
/// the daylight saving.
int _calendarDays(DateTime from, DateTime to) {
  DateTime utc(DateTime time) {
    final day = dateOnly(time);
    return DateTime.utc(day.year, day.month, day.day);
  }

  return utc(to).difference(utc(from)).inDays;
}
