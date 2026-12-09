import 'dart:async';
import 'dart:developer' as developer;

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'finance_controller.g.dart';

/// Opens the cache database of the account [userId]: a file of its own,
/// named after the id, never after the email. Tests open one in memory.
typedef FinanceDatabaseOpener = FinanceDatabase Function(String userId);

@Riverpod(keepAlive: true)
FinanceDatabaseOpener financeDatabaseOpener(Ref ref) =>
    (userId) => FinanceDatabase(driftDatabase(name: 'finance_$userId'));

/// How fresh the finances on screen are.
enum FinanceFreshness {
  /// The cache is empty and the first update has not ended yet.
  loading,

  /// The last update went well.
  fresh,

  /// No network: the data saved at the last update.
  offline,

  /// Supabase answered with an error: the data saved at the last update.
  notUpdated,

  /// The update failed and nothing is saved.
  failed,
}

/// The cache of the finances as the screens see it.
@immutable
class FinanceState {
  const new({
    this.freshness = FinanceFreshness.loading,
    this.snapshot,
    this.updating = false,
  });

  final FinanceFreshness freshness;

  /// Everything saved; null before the first update.
  final FinanceSnapshot? snapshot;

  /// Whether an update is running.
  final bool updating;

  /// The number to classify, as `unclassified_count()` gave it at the last
  /// update: the badge, the cookie of the hub and the segment show this one.
  int? get unclassified => snapshot?.unclassified;
}

/// Keeps the cache of the finances of the signed-in account
/// (`docs/spec/movimenti.md`, section 1): it opens it, updates it when
/// Transactions or the hub open ([refresh]), when the app comes back to the
/// foreground and with "pull to refresh", and erases it when the user leaves
/// the account ([erase]). One update at a time; a failure leaves the cache
/// as it was.
@Riverpod(keepAlive: true)
class FinanceController extends _$FinanceController {
  /// Longest wait for an update.
  static const updateTimeout = Duration(seconds: 30);

  String? _userId;
  FinanceCache? _cache;
  Future<void>? _running;

  @override
  FinanceState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) unawaited(_close());
    }

    auth.hasSession.addListener(onSession);
    final lifecycle = AppLifecycleListener(onShow: () => unawaited(refresh()));
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      lifecycle.dispose();
      final cache = _cache;
      _cache = null;
      _userId = null;
      if (cache != null) unawaited(_closeQuietly(cache));
    });
    return const FinanceState();
  }

  /// Updates the cache; while an update runs, it waits for that one.
  Future<void> refresh() =>
      _running ??= _refresh().whenComplete(() => _running = null);

  Future<void> _refresh() async {
    final cache = await _open();
    if (cache == null) return;
    final userId = _userId;
    state = FinanceState(
      freshness: state.freshness,
      snapshot: state.snapshot,
      updating: true,
    );
    try {
      final now = ref.read(wallClockProvider);
      await cache
          .update(ref.read(financeRemoteProvider), now())
          .timeout(updateTimeout);
      final snapshot = await cache.read();
      if (userId != _userId) return;
      _checkCount(snapshot);
      state = FinanceState(
        freshness: FinanceFreshness.fresh,
        snapshot: snapshot,
      );
    } on Object catch (error) {
      developer.log(
        'update failed: ${remoteErrorCode(error)}',
        name: 'finance',
      );
      if (userId != _userId) return;
      final snapshot = state.snapshot;
      final answered =
          error is Error || RemoteFailure.of(error) == RemoteFailure.server;
      state = FinanceState(
        freshness: snapshot == null
            ? FinanceFreshness.failed
            : answered
            ? FinanceFreshness.notUpdated
            : FinanceFreshness.offline,
        snapshot: snapshot,
      );
    }
  }

  /// The snapshot of the hub saved in the cache; null without one.
  Future<String?> readHub() async {
    final cache = await _open();
    return cache == null ? null : await cache.readHub();
  }

  /// Saves the snapshot of the hub, and its number to classify.
  Future<void> saveHub(String json, {required int unclassified}) async {
    final cache = await _open();
    if (cache == null) return;
    await cache.saveHub(json);
    await cache.saveUnclassified(unclassified);
    final snapshot = state.snapshot;
    if (snapshot != null && snapshot.unclassified != unclassified) {
      state = FinanceState(
        freshness: state.freshness,
        snapshot: await cache.read(),
        updating: state.updating,
      );
    }
  }

  /// Erases the cache of [userId]: "Esci" and the deletion of the account.
  /// It never throws.
  Future<void> erase(String userId) async {
    try {
      FinanceCache cache;
      if (userId == _userId && _cache != null) {
        cache = _cache!;
        _cache = null;
        _userId = null;
      } else {
        cache = FinanceCache(ref.read(financeDatabaseOpenerProvider)(userId));
      }
      await _running?.catchError((_) {});
      await cache.clear();
      await cache.close();
    } on Object catch (error) {
      developer.log('erase failed: ${error.runtimeType}', name: 'finance');
    }
    state = const FinanceState();
  }

  /// The cache of the signed-in account, opened and read if it was not;
  /// null without a session.
  Future<FinanceCache?> _open() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return null;
    if (userId == _userId && _cache != null) return _cache;
    await _close();
    final cache = FinanceCache(ref.read(financeDatabaseOpenerProvider)(userId));
    _userId = userId;
    _cache = cache;
    final snapshot = await cache.read();
    if (userId == _userId) {
      state = FinanceState(
        // The saved data shows at once; the chip waits for the update.
        freshness: snapshot == null
            ? FinanceFreshness.loading
            : FinanceFreshness.fresh,
        snapshot: snapshot,
      );
    }
    return cache;
  }

  /// Closes the cache in memory: the session ended, or another one began.
  Future<void> _close() async {
    final cache = _cache;
    _cache = null;
    _userId = null;
    state = const FinanceState();
    if (cache != null) await _closeQuietly(cache);
  }

  static Future<void> _closeQuietly(FinanceCache cache) async {
    try {
      await cache.close();
    } on Object catch (error) {
      developer.log('close failed: ${error.runtimeType}', name: 'finance');
    }
  }

  /// In the dev builds, a debug line when the list to classify built on the
  /// cache does not count as `unclassified_count()`: only the two numbers.
  void _checkCount(FinanceSnapshot? snapshot) {
    if (snapshot == null || AppFlavor.current != AppFlavor.dev) return;
    final listed = inboxCount(snapshot);
    if (listed != snapshot.unclassified) {
      developer.log(
        'unclassified mismatch: list $listed, server ${snapshot.unclassified}',
        name: 'finance',
      );
    }
  }
}
