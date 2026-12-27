import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart'
    show SaveFailure, SaveOutcome;
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_banks_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'piggy_banks_controller.g.dart';

/// The piggy banks read last, and whether the last try failed.
@immutable
class PiggyBanksState {
  const new({this.data, this.failed = false, this.offline = false});

  /// Null until they are read, or when they never were.
  final PiggyBanksData? data;

  /// The last read did not work: [data], if any, is older.
  final bool failed;

  /// It failed without an answer: the changes need the network.
  final bool offline;
}

/// Reads the piggy banks when a screen that shows them opens or comes back
/// ([refresh]), and after every change ([save]). The last ones read are a
/// snapshot in the cache of the finances, for when there is no network.
@Riverpod(keepAlive: true)
class PiggyBanksController extends _$PiggyBanksController {
  /// Longest wait for the numbers, as for the hub.
  static const Duration readTimeout = HubController.readTimeout;

  String? _userId;
  int _read = 0;

  @override
  PiggyBanksState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) _forget();
    }

    auth.hasSession.addListener(onSession);
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      _read++;
    });
    return const PiggyBanksState();
  }

  void _forget() {
    _read++;
    _userId = null;
    state = const PiggyBanksState();
  }

  Future<void> refresh() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (_userId != null && userId != _userId) _forget();
    _userId = userId;
    final read = ++_read;
    final today = dateOnly(ref.read(wallClockProvider)());
    try {
      final data = await ref
          .read(piggyBanksRepositoryProvider)
          .read(today)
          .timeout(readTimeout);
      if (read != _read) return;
      state = PiggyBanksState(data: data);
      unawaited(_saveSnapshot(data));
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'savings');
      if (read != _read) return;
      final data = state.data ?? await _readSnapshot();
      if (read != _read) return;
      state = PiggyBanksState(
        data: data,
        failed: true,
        // A wrong answer is an answer: only a missing one is "offline".
        offline:
            error is! Error &&
            RemoteFailure.of(error) == RemoteFailure.connection,
      );
    }
  }

  /// Sends [change] and, whatever the answer, reads the piggy banks again;
  /// with [movements] it can classify a movement, and they are read again
  /// too.
  Future<SaveOutcome> save(
    Future<OpResult> Function(PiggyBanksRepository repository) change, {
    bool movements = false,
  }) async {
    try {
      final result = await change(ref.read(piggyBanksRepositoryProvider))
          .timeout(ClassificationQueue.timeout);
      if (movements) {
        unawaited(ref.read(financeControllerProvider.notifier).refresh());
      }
      await refresh();
      return (
        saved: result.saved,
        key: result.error,
        failure: result.status == 'conflict' ? SaveFailure.conflict : null,
      );
    } on Object catch (error) {
      developer.log('save failed: ${remoteErrorCode(error)}', name: 'savings');
      return (
        saved: false,
        key: null,
        failure:
            error is! Error &&
                RemoteFailure.of(error) == RemoteFailure.connection
            ? SaveFailure.connection
            : SaveFailure.notSaved,
      );
    }
  }

  Future<void> _saveSnapshot(PiggyBanksData data) async {
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .savePiggyBanks(jsonEncode(data.rows));
    } on Object catch (error) {
      developer.log('snapshot: ${error.runtimeType}', name: 'savings');
    }
  }

  Future<PiggyBanksData?> _readSnapshot() async {
    try {
      final json = await ref
          .read(financeControllerProvider.notifier)
          .readPiggyBanks();
      return json == null
          ? null
          : PiggyBanksData(jsonDecode(json) as List<Object?>);
    } on Object catch (error) {
      developer.log('snapshot: ${error.runtimeType}', name: 'savings');
      return null;
    }
  }
}
