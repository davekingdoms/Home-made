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

  /// Sends [change] and, whatever the answer, reads the investments again;
  /// with [movements] it can change the lines of the movements, that are
  /// read again too.
  Future<SaveOutcome> save(
    Future<OpResult> Function(InvestmentsRepository repository) change, {
    bool movements = false,
  }) async {
    try {
      final result = await change(ref.read(investmentsRepositoryProvider))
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

  /// Saves [operation], new or changed, with the [price] of its day; a new
  /// one with its movement, or [linkDismissed] when there is none.
  Future<SaveOutcome> saveOperation(
    InvestmentOperation operation, {
    required bool isNew,
    MicroNumber? price,
    bool linkDismissed = false,
  }) => save(movements: isNew && operation.lineId != null, (repository) async {
    final result = await repository.saveOperation(
      operation,
      isNew: isNew,
      price: price,
      linkDismissed: linkDismissed,
    );
    final version = result.version;
    if (!isNew || result.status != 'unchanged' || version == null) {
      return result;
    }
    // An earlier try had arrived without its answer: what is typed now can
    // be different, and it is what stays, the movement too.
    final today = dateOnly(ref.read(wallClockProvider)());
    final stored = (await repository.read(today)).operations
        .where((one) => one.id == operation.id)
        .firstOrNull;
    var current = version;
    final otherLine = stored != null && stored.lineId != operation.lineId;
    if (otherLine && stored.lineId != null || linkDismissed) {
      final unlinked = await repository.unlinkOperation(
        id: operation.id,
        version: current,
      );
      if (!unlinked.saved) return unlinked;
      current = unlinked.version ?? current;
    }
    final saved = await repository.saveOperation(
      operation.at(current),
      isNew: false,
      price: price,
    );
    final lineId = operation.lineId;
    if (!saved.saved || !otherLine || lineId == null) return saved;
    return await repository.linkOperation(
      id: operation.id,
      version: saved.version ?? current,
      lineId: lineId,
    );
  });

  /// Saves [plan], new or changed.
  Future<SaveOutcome> savePlan(
    InvestmentPlan plan, {
    required bool isNew,
    String? successorId,
  }) => save((repository) async {
    final result = await repository.savePlan(
      plan,
      isNew: isNew,
      successorId: successorId,
    );
    final version = result.version;
    if (!isNew || result.status != 'unchanged' || version == null) {
      return result;
    }
    // As for an operation: the last data typed stay.
    return await repository.savePlan(plan.at(version), isNew: false);
  });

  /// The movements that can be the one of an operation; none without the
  /// network: then the app proposes them later.
  Future<List<MovementCandidate>> candidates({
    required OperationKind kind,
    required int amountCents,
    required DateTime date,
  }) async {
    try {
      return await ref
          .read(investmentsRepositoryProvider)
          .lineCandidates(kind: kind, amountCents: amountCents, date: date)
          .timeout(readTimeout);
    } on Object catch (error) {
      developer.log(
        'candidates failed: ${remoteErrorCode(error)}',
        name: 'investments',
      );
      return const [];
    }
  }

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

Duration? _noRetry(int count, Object error) => null;

/// The history of the prices of the investment [id], while its sheet is
/// open; it is read again with the investments, so after every change.
@Riverpod(retry: _noRetry)
Future<List<PriceDay>> priceHistory(Ref ref, String id) {
  ref.watch(investmentsControllerProvider);
  return ref
      .watch(investmentsRepositoryProvider)
      .readPriceHistory(id)
      .timeout(InvestmentsController.readTimeout);
}
