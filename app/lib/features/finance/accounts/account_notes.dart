import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart'
    show formatShortDate;
import 'package:homemade/features/household/household_dates.dart';

/// How long the notes of `rows_invalid` and `purchase_already_classified`
/// stay (`docs/spec/conti.md`, H1.4).
const noteDays = 7;

/// A row of `sync_runs` of an own connection, as the notes read it.
@immutable
class SyncRunRow {
  const new({
    required this.connectionId,
    required this.status,
    required this.trigger,
    required this.startedAt,
    this.accountId,
    this.errorCode,
    this.historyIncomplete = false,
    this.historyFrom,
    this.rowsInvalid = 0,
    this.purchaseAlreadyClassified = 0,
  });

  final String connectionId;

  /// Null on the row of the connection.
  final String? accountId;

  /// `running`, `ok`, `partial`, `error` or `skipped`.
  final String status;

  /// `link`, `schedule`, `manual` or `admin`.
  final String trigger;
  final DateTime startedAt;
  final String? errorCode;
  final bool historyIncomplete;

  /// The first day the bank gave, a local date.
  final DateTime? historyFrom;
  final int rowsInvalid;
  final int purchaseAlreadyClassified;
}

/// Texts of the notes (H1.4).
String historyNote(DateTime from) =>
    'Movimenti dal ${formatShortDate(from)}: la banca non ha dato quelli '
    'precedenti. Aggiungi a mano quelli che mancano.';

String rowsInvalidNote(int count) => count == 1
    ? '1 movimento della banca non si legge e non è stato importato.'
    : '$count movimenti della banca non si leggono e non sono stati '
          'importati.';

String purchaseNote(int count) => count == 1
    ? '1 acquisto a rate era già classificato come spesa: ora conta il '
          'piano. Elimina la spesa da Movimenti.'
    : '$count acquisti a rate erano già classificati come spese: ora conta '
          'il piano. Elimina le spese da Movimenti.';

const paypalEmailTakenNote =
    'Questa email PayPal è già di un altro account: i conguagli con questo '
    'PayPal non si riconoscono da soli.';

/// The notes of [rows], the runs of the own connections: for each account
/// (`accounts`) and for each connection (`connections`), plus whether the
/// last sync of each account went well (`lastOk`). [memberStart] is the
/// start date of the own member; [paypalAccounts] the own PayPal accounts
/// with their email and connection; [ownEmails] the own PayPal emails, in
/// lower case; [now] the time of the device.
({
  Map<String, List<String>> accounts,
  Map<String, List<String>> connections,
  Map<String, bool> lastOk,
})
syncNotes({
  required List<SyncRunRow> rows,
  required DateTime memberStart,
  required DateTime now,
  List<({String id, String connectionId, String? email})> paypalAccounts =
      const [],
  Set<String> ownEmails = const {},
}) {
  final accounts = <String, List<String>>{};
  final connections = <String, List<String>>{};
  final lastOk = <String, bool>{};
  final since = now.subtract(const Duration(days: noteDays));
  final newestFirst = [...rows]
    ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  final history = <String, DateTime>{};
  final invalid = <String, int>{};
  final purchases = <String, int>{};
  final lastLink = <String, SyncRunRow>{};
  for (final row in newestFirst) {
    final account = row.accountId;
    if (account == null) {
      if (row.trigger == 'link') {
        lastLink.putIfAbsent(row.connectionId, () => row);
      }
      if (row.purchaseAlreadyClassified > 0 && !row.startedAt.isBefore(since)) {
        purchases.putIfAbsent(
          row.connectionId,
          () => row.purchaseAlreadyClassified,
        );
      }
      continue;
    }
    if (row.status != 'running') {
      lastOk.putIfAbsent(account, () => row.status == 'ok');
    }
    final from = row.historyFrom;
    if (row.historyIncomplete &&
        from != null &&
        dateOnly(from).isAfter(memberStart)) {
      // The oldest one: the first sync.
      history[account] = dateOnly(from);
    }
    if (row.rowsInvalid > 0 && !row.startedAt.isBefore(since)) {
      invalid.putIfAbsent(account, () => row.rowsInvalid);
    }
  }

  for (final MapEntry(:key, :value) in history.entries) {
    (accounts[key] ??= []).add(historyNote(value));
  }
  for (final MapEntry(:key, :value) in invalid.entries) {
    (accounts[key] ??= []).add(rowsInvalidNote(value));
  }
  for (final MapEntry(:key, :value) in purchases.entries) {
    (connections[key] ??= []).add(purchaseNote(value));
  }
  for (final paypal in paypalAccounts) {
    final link = lastLink[paypal.connectionId];
    final email = paypal.email?.toLowerCase();
    if (link?.errorCode == 'paypal_email_taken' &&
        (email == null || !ownEmails.contains(email))) {
      (accounts[paypal.id] ??= []).add(paypalEmailTakenNote);
    }
  }
  return (accounts: accounts, connections: connections, lastOk: lastOk);
}

/// The name of a type of balance (section 0): Disponibile, Atteso,
/// Contabile, Altro. On a credit [card], `OTHR` is what is left of the
/// credit limit: "Disponibilità residua".
String balanceTypeName(String type, {bool card = false}) => switch (type) {
  'ITAV' || 'CLAV' => 'Disponibile',
  'XPCD' => 'Atteso',
  'ITBD' || 'CLBD' => 'Contabile',
  'OTHR' when card => 'Disponibilità residua',
  _ => 'Altro',
};

/// The type of balance the default rule picks among [types], in EUR: the
/// first of ITAV, CLAV, XPCD, ITBD, CLBD, else the first in alphabetical
/// order; null without one. The same rule as `my_accounts()`.
String? defaultBalanceType(Iterable<String> types) {
  const order = ['ITAV', 'CLAV', 'XPCD', 'ITBD', 'CLBD'];
  for (final type in order) {
    if (types.contains(type)) return type;
  }
  final rest = types.toList()..sort();
  return rest.firstOrNull;
}

/// The identifier masked, for the owner: "IT…1234"; an email stays.
String maskedIdentifier(String identifier) {
  final value = identifier.replaceAll(' ', '');
  if (value.contains('@') || value.length <= 6) return identifier;
  final head = RegExp('^[A-Za-z]{2}').firstMatch(value)?.group(0) ?? '';
  return '$head…${value.substring(value.length - 4)}';
}
