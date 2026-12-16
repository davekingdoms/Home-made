import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'manual_sync.g.dart';

/// How often a run is read back, and for how long
/// (`docs/spec/conti.md`, "Sincronizzazione manuale").
const syncPollInterval = Duration(seconds: 2);
const syncPollLimit = Duration(minutes: 2);

/// Texts of the outcomes.
const syncDoneText = 'Conti aggiornati';
const syncAlreadyRunningText = 'Aggiornamento già in corso';
const syncSlowText = "L'aggiornamento continua: i dati arrivano tra poco";
const syncOfflineText = 'Serve la connessione';
const syncRenewLabel = 'Rinnova';
const syncRetryLabel = 'Riprova';
const syncSeeLabel = 'Vedi';

/// What the button of the snackbar of an outcome does.
enum SyncAction {
  /// H4 for the bank of [SyncOutcome.connectionId].
  renew,

  /// A new sync of [SyncOutcome.connectionId].
  retry,

  /// H1.
  see,
}

/// The outcome of a sync by hand, as the snackbar says it.
@immutable
class SyncOutcome {
  const new(this.text, {this.action, this.connectionId});

  final String text;
  final SyncAction? action;

  /// The bank of the action.
  final String? connectionId;

  String? get actionLabel => switch (action) {
    SyncAction.renew => syncRenewLabel,
    SyncAction.retry => syncRetryLabel,
    SyncAction.see => syncSeeLabel,
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is SyncOutcome &&
      other.text == text &&
      other.action == action &&
      other.connectionId == connectionId;

  @override
  int get hashCode => Object.hash(text, action, connectionId);

  @override
  String toString() => 'SyncOutcome($text, $action)';
}

/// How a run of one bank ended.
@immutable
class BankSyncResult {
  const new({
    required this.connectionId,
    required this.bankName,
    required this.status,
    this.errorCode,
    this.transactionsCreated = 0,
    this.accountsFailed = 0,
  });

  final String connectionId;
  final String bankName;

  /// `ok`, `partial`, `error`, `skipped`; `slow` past [syncPollLimit];
  /// `failed` when the start was refused.
  final String status;
  final String? errorCode;
  final int transactionsCreated;
  final int accountsFailed;
}

/// The snackbar of [results], the banks synced together.
SyncOutcome syncOutcome(List<BankSyncResult> results) {
  final problems = [
    for (final result in results)
      if (!const {'ok', 'skipped', 'slow'}.contains(result.status)) result,
  ];
  if (problems.length > 1) {
    return SyncOutcome(
      '${problems.length} banche non aggiornate',
      action: SyncAction.see,
    );
  }
  if (problems.singleOrNull case final problem?) {
    final bank = problem.bankName;
    final id = problem.connectionId;
    if (problem.status == 'partial' && problem.errorCode != 'rate_limited') {
      final count = problem.accountsFailed < 1 ? 1 : problem.accountsFailed;
      final accounts = count == 1
          ? 'conto non aggiornato'
          : 'conti non aggiornati';
      return SyncOutcome('$bank: $count $accounts');
    }
    return switch (problem.errorCode) {
      'consent_expired' || 'consent_revoked' => SyncOutcome(
        'Consenso di $bank scaduto',
        action: SyncAction.renew,
        connectionId: id,
      ),
      'rate_limited' => SyncOutcome(
        '$bank non accetta altri aggiornamenti per ora: riprova più tardi',
      ),
      _ => SyncOutcome(
        'Aggiornamento di $bank non riuscito',
        action: SyncAction.retry,
        connectionId: id,
      ),
    };
  }
  if (results.any((result) => result.status == 'slow')) {
    return const SyncOutcome(syncSlowText);
  }
  if (results.isNotEmpty &&
      results.every((result) => result.status == 'skipped')) {
    return const SyncOutcome(syncAlreadyRunningText);
  }
  final created = results.fold(
    0,
    (sum, result) => sum + result.transactionsCreated,
  );
  return SyncOutcome(switch (created) {
    0 => syncDoneText,
    1 => '$syncDoneText · 1 movimento nuovo',
    _ => '$syncDoneText · $created movimenti nuovi',
  });
}

/// The state of the syncs by hand: the banks being synced, and a count
/// that grows at the end of each sync, so the screens read again.
@immutable
class ManualSyncState {
  const new({this.running = const {}, this.finished = 0});

  /// The ids of the connections being synced.
  final Set<String> running;
  final int finished;
}

/// Syncs the own banks by hand (H-9): `eb-sync` with the JWT of the user
/// for each bank, then `sync_runs` read every [syncPollInterval] up to
/// [syncPollLimit]; at the end the cache of the finances is updated.
@Riverpod(keepAlive: true)
class ManualSync extends _$ManualSync {
  @override
  ManualSyncState build() => const ManualSyncState();

  BankLinkRepository get _banks => ref.read(bankLinkRepositoryProvider);

  /// Every own active bank; null when there is none (only the cache is
  /// updated then).
  Future<SyncOutcome?> syncAll() => syncSome(null);

  /// The own active banks among [connectionIds], every one with null;
  /// null when there is none.
  Future<SyncOutcome?> syncSome(Iterable<String>? connectionIds) async {
    final List<({String id, String bankName})> banks;
    try {
      banks = await _banks.readActiveConnections();
    } on Object catch (error) {
      developer.log(
        'read banks failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      unawaited(_refreshCache());
      return BankLinkError.of(error) == BankLinkError.connection
          ? const SyncOutcome(syncOfflineText)
          : null;
    }
    final chosen = connectionIds == null
        ? banks
        : [
            for (final bank in banks)
              if (connectionIds.contains(bank.id)) bank,
          ];
    if (chosen.isEmpty) {
      await _refreshCache();
      return null;
    }
    return await sync(chosen);
  }

  /// The banks of [banks], together.
  Future<SyncOutcome> sync(List<({String id, String bankName})> banks) async {
    final ids = {for (final bank in banks) bank.id};
    state = ManualSyncState(
      running: {...state.running, ...ids},
      finished: state.finished,
    );
    try {
      final results = await Future.wait([for (final bank in banks) _one(bank)]);
      if (results.contains(null)) return const SyncOutcome(syncOfflineText);
      return syncOutcome(results.nonNulls.toList());
    } finally {
      await _refreshCache();
      state = ManualSyncState(
        running: state.running.difference(ids),
        finished: state.finished + 1,
      );
    }
  }

  Future<void> _refreshCache() async {
    try {
      await ref.read(financeControllerProvider.notifier).refresh();
    } on Object {
      // The cache says it was not updated on its own.
    }
  }

  /// One bank; null without the network.
  Future<BankSyncResult?> _one(({String id, String bankName}) bank) async {
    BankSyncResult result(String status, {String? code, SyncRunState? run}) =>
        BankSyncResult(
          connectionId: bank.id,
          bankName: bank.bankName,
          status: status,
          errorCode: code,
          transactionsCreated: run?.transactionsCreated ?? 0,
          accountsFailed: run?.accountsFailed ?? 0,
        );

    final SyncStart start;
    try {
      start = await _banks.startSync(bank.id);
    } on Object catch (error) {
      developer.log(
        'manual sync failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (BankLinkError.of(error) == BankLinkError.connection) return null;
      return result('failed', code: BankLinkError.of(error).code);
    }
    if (start.skipped) return result('skipped');

    // Counted in reads, not by the clock: the same in the tests.
    final reads =
        syncPollLimit.inMilliseconds ~/ syncPollInterval.inMilliseconds;
    for (var i = 0; i < reads; i++) {
      await Future<void>.delayed(syncPollInterval);
      try {
        final run = await _banks.readSyncRun(start.runId);
        if (!run.running) {
          return result(run.status, code: run.errorCode, run: run);
        }
      } on Object catch (error) {
        developer.log(
          'read run failed: ${bankLinkErrorCode(error)}',
          name: 'banks',
        );
      }
    }
    return result('slow');
  }
}
