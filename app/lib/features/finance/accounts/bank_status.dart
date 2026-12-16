import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart'
    show formatShortDate;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/bank_problems.dart'
    show consentExpiringDays;

/// Codes of `last_error` that only new credentials fix.
const _credentialCodes = {'no_credentials', 'invalid_credentials'};

/// How the status line of a bank looks.
enum BankStatusTone {
  /// `onSurfaceVariant`, no icon.
  neutral,

  /// `AppColors.avviso` with `schedule`.
  warning,

  /// `error`, with the icon of the [BankStatusKind].
  error,
}

/// What is going on with a bank (`docs/spec/conti.md`, H1.3).
enum BankStatusKind {
  /// Active and up to date.
  ok,

  /// The consent ends within [consentExpiringDays]: Rinnova.
  consentExpiring,

  /// The consent is over, revoked by the bank, or the connection stopped
  /// with the change of application: Rinnova.
  consentOver,

  /// The last sync failed: Riprova, from iteration 7.3.
  syncFailed,

  /// The Enable Banking application is missing or refused: the line opens
  /// the application (H6).
  credentials;

  /// Whether the bank shows the pill "Rinnova".
  bool get renews => this == consentExpiring || this == consentOver;
}

/// The status line of a bank of H1.
@immutable
class BankStatus {
  const new(this.kind, this.text);

  final BankStatusKind kind;

  /// The text of the line, in Italian.
  final String text;

  BankStatusTone get tone => switch (kind) {
    BankStatusKind.ok => BankStatusTone.neutral,
    BankStatusKind.consentExpiring => BankStatusTone.warning,
    _ => BankStatusTone.error,
  };

  @override
  bool operator ==(Object other) =>
      other is BankStatus && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => 'BankStatus(${kind.name}, $text)';
}

/// Texts of H1.3.
const credentialsStatusText = 'Credenziali Enable Banking da reimpostare';
const consentRevokedText = 'Consenso revocato dalla banca';
const linkClosedText = 'Collegamento chiuso: rinnova per riprendere';
const rateLimitedText = 'Limite di aggiornamenti della banca raggiunto';
const bankUnavailableText = 'La banca non risponde';
const partialText = 'Aggiornamento non riuscito · 1 conto non aggiornato';
const syncFailedText = 'Aggiornamento non riuscito';
const waitingFirstSyncText = 'In attesa del primo aggiornamento';

/// The status of [connection] at [now], the time of the device, with
/// [hasCredentials] whether the person has her own application; null when
/// the bank does not appear in H1 (`pending`, `revoked` without a code).
BankStatus? bankStatusOf(
  OwnConnection connection,
  DateTime now, {
  required bool hasCredentials,
}) {
  final status = connection.status;
  final error = connection.lastError;
  final validUntil = connection.validUntil?.toLocal();
  final over = validUntil != null && !validUntil.isAfter(now);

  if (status == 'pending') return null;
  if (status == 'revoked' && error == null) return null;

  if (_credentialCodes.contains(error) ||
      (error == 'credentials_deleted' && !hasCredentials)) {
    return const BankStatus(BankStatusKind.credentials, credentialsStatusText);
  }
  if (status == 'revoked') {
    return switch (error) {
      'consent_revoked' => const BankStatus(
        BankStatusKind.consentOver,
        consentRevokedText,
      ),
      _ => const BankStatus(BankStatusKind.consentOver, linkClosedText),
    };
  }
  if (status == 'expired' || (status == 'active' && over)) {
    final text = validUntil == null
        ? 'Consenso scaduto'
        : 'Consenso scaduto il ${formatShortDate(validUntil)}';
    return BankStatus(BankStatusKind.consentOver, text);
  }

  final lastSync = connection.lastSyncAt;
  final lastSuccess = connection.lastSuccessAt;
  final failed =
      status == 'error' ||
      (lastSync != null &&
          (lastSuccess == null || lastSuccess.isBefore(lastSync)));
  if (failed) {
    final text = switch (error) {
      'rate_limited' => rateLimitedText,
      'bank_unavailable' => bankUnavailableText,
      'partial' => partialText,
      _ => syncFailedText,
    };
    return BankStatus(BankStatusKind.syncFailed, text);
  }

  if (validUntil != null) {
    final daysLeft = _calendarDays(now, validUntil);
    if (daysLeft <= consentExpiringDays) {
      return BankStatus(BankStatusKind.consentExpiring, switch (daysLeft) {
        0 => 'Consenso in scadenza oggi',
        1 => 'Consenso in scadenza domani',
        _ => 'Consenso in scadenza tra $daysLeft giorni',
      });
    }
  }

  final parts = [
    if (lastSuccess != null)
      'Aggiornata ${updatedText(lastSuccess.toLocal(), now)}',
    if (validUntil != null)
      'consenso fino al ${formatShortDate(validUntil)} ${validUntil.year}',
  ];
  final text = parts.isEmpty ? waitingFirstSyncText : parts.join(' · ');
  return BankStatus(BankStatusKind.ok, _capitalized(text));
}

/// "alle 13:10" today, "ieri alle 20:10", "il 3 dic" before.
String updatedText(DateTime time, DateTime now) {
  final days = _calendarDays(time, now);
  final clock =
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
  return switch (days) {
    <= 0 => 'alle $clock',
    1 => 'ieri alle $clock',
    _ => 'il ${formatShortDate(time)}',
  };
}

String _capitalized(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Days from the date of [from] to the one of [to], whatever the time and
/// the daylight saving.
int _calendarDays(DateTime from, DateTime to) {
  DateTime utc(DateTime time) {
    final day = dateOnly(time);
    return DateTime.utc(day.year, day.month, day.day);
  }

  return utc(to).difference(utc(from)).inDays;
}
