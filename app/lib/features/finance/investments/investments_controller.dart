import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investments_repository.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'investments_controller.g.dart';

/// The investments read last, and whether the last try failed.
@immutable
class InvestmentsState {
  const new({this.data, this.failed = false, this.offline = false});

  /// Null until they are read, or when they never were.
  final InvestmentsData? data;

  /// The last read did not work: [data], if any, is older.
  final bool failed;

  /// It failed without an answer: the changes need the network.
  final bool offline;
}

/// Why a change was not saved; null when it was.
enum SaveFailure { connection, conflict, notSaved }

/// The outcome of a change: saved, refused with a key, or a failure.
typedef SaveOutcome = ({bool saved, String? key, SaveFailure? failure});

/// Reads the investments when a screen that shows them opens or comes back
/// ([refresh]), and after every change ([save]). The last ones read are a
/// snapshot in the cache of the finances, for when there is no network.
@Riverpod(keepAlive: true)
class InvestmentsController extends _$InvestmentsController {
  /// Longest wait for the numbers, as for the hub.
  static const Duration readTimeout = HubController.readTimeout;

  String? _userId;
  int _read = 0;

  @override
  InvestmentsState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) _forget();
    }

    auth.hasSession.addListener(onSession);
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      _read++;
    });
    return const InvestmentsState();
  }

  void _forget() {
    _read++;
    _userId = null;
    state = const InvestmentsState();
  }

  Future<void> refresh() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (userId != _userId) _forget();
    _userId = userId;
    final read = ++_read;
    final today = dateOnly(ref.read(wallClockProvider)());
    try {
      final data = await ref
          .read(investmentsRepositoryProvider)
          .read(today)
          .timeout(readTimeout);
      if (read != _read) return;
      state = InvestmentsState(data: data);
      unawaited(_saveSnapshot(data));
    } on Object catch (error) {
      developer.log(
        'read failed: ${remoteErrorCode(error)}',
        name: 'investments',
      );
      if (read != _read) return;
      final data = state.data ?? await _readSnapshot();
      if (read != _read) return;
      state = InvestmentsState(
        data: data,
        failed: true,
        // A wrong answer is an answer: only a missing one is "offline".
        offline:
            error is! Error &&
            RemoteFailure.of(error) == RemoteFailure.connection,
      );
    }
  }

  /// Sends [change] and, whatever the answer, reads the investments again.
  Future<SaveOutcome> save(
    Future<OpResult> Function(InvestmentsRepository repository) change,
  ) async {
    try {
      final result = await change(ref.read(investmentsRepositoryProvider))
          .timeout(ClassificationQueue.timeout);
      await refresh();
      return (
        saved: result.saved,
        key: result.error,
        failure: result.status == 'conflict' ? SaveFailure.conflict : null,
      );
    } on Object catch (error) {
      developer.log(
        'save failed: ${remoteErrorCode(error)}',
        name: 'investments',
      );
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

  /// Saves [operation], new or changed, with the [price] of its day.
  Future<SaveOutcome> saveOperation(
    InvestmentOperation operation, {
    required bool isNew,
    MicroNumber? price,
  }) => save((repository) async {
    final result = await repository.saveOperation(
      operation,
      isNew: isNew,
      price: price,
    );
    final version = result.version;
    if (!isNew || result.status != 'unchanged' || version == null) {
      return result;
    }
    // An earlier try had arrived without its answer: what is typed now can
    // be different, and it is what stays.
    return await repository.saveOperation(
      operation.at(version),
      isNew: false,
      price: price,
    );
  });

  Future<void> _saveSnapshot(InvestmentsData data) async {
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .saveInvestments(jsonEncode(data.toJson()));
    } on Object catch (error) {
      developer.log('snapshot: ${error.runtimeType}', name: 'investments');
    }
  }

  Future<InvestmentsData?> _readSnapshot() async {
    try {
      final json = await ref
          .read(financeControllerProvider.notifier)
          .readInvestments();
      if (json == null) return null;
      return InvestmentsData(jsonDecode(json) as Map<String, Object?>);
    } on Object catch (error) {
      developer.log('snapshot: ${error.runtimeType}', name: 'investments');
      return null;
    }
  }
}
