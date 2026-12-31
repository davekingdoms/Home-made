import 'dart:async';
import 'dart:developer' as developer;

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/links/file_sharer.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/queued_movements.dart';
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
    this.ops = const [],
    this.reachable = true,
  });

  final FinanceFreshness freshness;

  /// Everything saved, with the operations waiting to be sent applied on
  /// top (`docs/spec/dettaglio.md`, section 1); null before the first
  /// update.
  final FinanceSnapshot? snapshot;

  /// Whether an update is running.
  final bool updating;

  /// The operations kept on the device, in the order they were made.
  final List<PendingOp> ops;

  /// Whether the last contact with Supabase got an answer: without one the
  /// actions that need the network are off ("Serve la connessione").
  final bool reachable;

  /// The number to classify: `unclassified_count()` at the last update,
  /// less the items the operations waiting classify. The badge, the cookie
  /// of the hub and the segment show this one.
  int? get unclassified => snapshot?.unclassified;

  /// The operation of [lineId] that is waiting or refused, if any.
  PendingOp? opOf(String lineId) {
    PendingOp? found;
    for (final op in ops) {
      if (op.lineId != lineId || op.op != OpKind.classifyLine) continue;
      if (op.status == OpStatus.sent && found != null) continue;
      found = op;
    }
    return found;
  }

  FinanceState copyWith({
    FinanceFreshness? freshness,
    FinanceSnapshot? Function()? snapshot,
    bool? updating,
    List<PendingOp>? ops,
    bool? reachable,
  }) => FinanceState(
    freshness: freshness ?? this.freshness,
    snapshot: snapshot == null ? this.snapshot : snapshot(),
    updating: updating ?? this.updating,
    ops: ops ?? this.ops,
    reachable: reachable ?? this.reachable,
  );
}

/// Whether an operation of [op] is still to go after a first try that got
/// no answer: "Da inviare".
bool notSentYet(PendingOp? op) =>
    op != null && op.status == OpStatus.pending && op.attempts > 0;

/// Whether Supabase refused [op]: "Non salvato".
bool refused(PendingOp? op) => op != null && op.status == OpStatus.rejected;

/// The labels of the queue on the rows of Transactions (D1.5): "Da
/// inviare" and "Non salvato", by line; for a new movement "Da inviare"
/// until it is sent and "Non inviato" when Supabase refused it, on each of
/// its sides (`docs/spec/inserimento.md`, "Movimenti non inviati").
Map<String, LineMark> lineMarks(List<PendingOp> ops) => {
  for (final op in ops)
    if (op.op == OpKind.insertMovement) ...{
      if (_movementMark(op) case final mark?)
        for (final id in ManualMovement.decode(op.state).transactionIds)
          id: mark,
    } else if (notSentYet(op))
      op.lineId: LineMark.unsent
    else if (refused(op))
      op.lineId: LineMark.refused,
};

LineMark? _movementMark(PendingOp op) => switch (op.status) {
  OpStatus.pending => LineMark.unsent,
  OpStatus.rejected => LineMark.notSent,
  _ => null,
};

/// How the saving of a new movement went (F2, H3).
enum MovementSaved {
  /// Supabase saved it.
  saved,

  /// It waits on the device: no answer, or held by a snackbar.
  queued,

  /// Supabase refused it, with the key in [MovementOutcome.error]; it is
  /// no longer in the queue.
  refused,
}

/// The outcome of [FinanceController.saveMovement].
@immutable
class MovementOutcome {
  const new(this.status, {this.error, this.enqueued});

  final MovementSaved status;
  final String? error;

  /// The operation made: "Annulla" takes it away.
  final Enqueued? enqueued;
}

/// How "Classifica N movimenti" went (`docs/spec/movimenti.md`, D1.8).
@immutable
class BulkOutcome {
  const new({
    required this.answered,
    this.saved = const {},
    this.refused = const {},
    this.gone = const {},
  });

  /// Whether Supabase answered this sending: without an answer the
  /// operations stay waiting ("Da inviare").
  final bool answered;

  /// The lines saved.
  final Set<String> saved;

  /// The lines not saved, with the key of the reason: their operations are
  /// already out of the queue.
  final Map<String, String> refused;

  /// The lines that can no longer be changed (`not_found`).
  final Set<String> gone;
}

/// What an action that needs the network gives back.
enum OnlineResult {
  /// Done.
  done,

  /// No answer: "Serve la connessione".
  offline,

  /// The name is already used.
  duplicate,

  /// Supabase answered with an error.
  failed,
}

/// How a direct action of E1, E6 or I13 went (A55-3): never in the queue.
enum DirectStatus {
  /// Saved (`ok` or `unchanged`); the cache is updated.
  done,

  /// Changes of the movement wait, sent and not yet in the cache, or
  /// refused: "Prima invia o scarta le modifiche di questo movimento".
  blocked,

  /// No answer: "Serve la connessione".
  offline,

  /// A conflict again after one more try with the new version: "Modificato
  /// altrove: riprova".
  conflict,

  /// Refused by Supabase, with the key in [Direct.error].
  refused,

  /// Supabase answered with an error that is not a key.
  failed,
}

/// The outcome of a direct action: its [status], the key of a refusal and
/// the answer of Supabase.
@immutable
class Direct<T> {
  const new(this.status, {this.error, this.value});

  final DirectStatus status;
  final String? error;
  final T? value;
}

/// Keeps the cache of the finances of the signed-in account
/// (`docs/spec/movimenti.md`, section 1) and the queue of its
/// classifications (`docs/spec/dettaglio.md`, section 1): it opens it,
/// updates it when Transactions or the hub open ([refresh]), when the app
/// comes back to the foreground and with "pull to refresh", sends the
/// operations waiting, and erases everything when the user leaves the
/// account ([erase]). One call to Supabase at a time; a failure leaves the
/// cache as it was.
@Riverpod(keepAlive: true)
class FinanceController extends _$FinanceController {
  /// Longest wait for an update.
  static const updateTimeout = Duration(seconds: 30);

  /// Waits before sending again after a sending without an answer, then
  /// [lastRetry] each time.
  static const retries = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];
  static const lastRetry = Duration(minutes: 5);

  /// How long a snackbar with "Annulla" holds its operation, at most.
  static const holdTime = Duration(seconds: 10);

  String? _userId;
  FinanceCache? _cache;
  ClassificationQueue? _queue;
  FinanceSnapshot? _raw;
  Future<void>? _running;

  /// The cache being opened, if any.
  Future<FinanceCache?>? _opening;
  Future<void> _calls = Future.value();
  Future<SendResult>? _sending;
  bool _foreground = true;
  int _failures = 0;
  Timer? _retry;
  Timer? _hold;

  /// The lines of "Classifica N movimenti" being sent: their refusals are
  /// told by the selection, not by "Non salvato".
  final _bulk = <String>{};

  /// The new movements F2 is waiting for: their refusals are told by F2.
  final _awaited = <String>{};
  final _events = StreamController<QueueEvent>.broadcast();

  /// What the sendings tell: conflicts won, lines gone, operations refused.
  Stream<QueueEvent> get events => _events.stream;

  @override
  FinanceState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) unawaited(_close());
    }

    auth.hasSession.addListener(onSession);
    final lifecycle = AppLifecycleListener(
      onShow: () {
        _foreground = true;
        unawaited(refresh());
      },
      onHide: () {
        _foreground = false;
        _retry?.cancel();
        unawaited(_releaseAllAndSend());
      },
    );
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      lifecycle.dispose();
      _retry?.cancel();
      _hold?.cancel();
      final cache = _cache;
      _cache = null;
      _queue = null;
      _raw = null;
      _userId = null;
      if (cache != null) unawaited(_closeQuietly(cache));
    });
    return const FinanceState();
  }

  /// Updates the cache, then sends what waits; while an update runs, it
  /// waits for that one.
  Future<void> refresh() =>
      _running ??= _exclusive(_refresh).whenComplete(() => _running = null);

  /// Runs [call] after the calls to Supabase already running.
  Future<T> _exclusive<T>(Future<T> Function() call) {
    final result = _calls.then((_) => call());
    _calls = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _refresh() async {
    final cache = await _open();
    if (cache == null) return;
    final userId = _userId;
    state = state.copyWith(updating: true);
    try {
      final now = ref.read(wallClockProvider);
      // The new movements already sent are in what this update reads.
      final sentBefore = {
        for (final op in movementOps(await cache.readOps()))
          if (op.status == OpStatus.sent) op.id,
      };
      await cache
          .update(ref.read(financeRemoteProvider), now())
          .timeout(updateTimeout);
      if (userId != _userId) return;
      await _publish(
        freshness: FinanceFreshness.fresh,
        reachable: true,
        readAfter: sentBefore,
      );
      _checkCount(_raw);
    } on Object catch (error) {
      developer.log(
        'update failed: ${remoteErrorCode(error)}',
        name: 'finance',
      );
      if (userId != _userId) return;
      final answered =
          error is Error || RemoteFailure.of(error) == RemoteFailure.server;
      state = state.copyWith(
        freshness: state.snapshot == null
            ? FinanceFreshness.failed
            : answered
            ? FinanceFreshness.notUpdated
            : FinanceFreshness.offline,
        updating: false,
        reachable: answered,
      );
      return;
    }
    // After an update that went well, what waits goes.
    unawaited(send());
  }

  /// Reads the cache and its operations again and shows them.
  Future<void> _publish({
    FinanceFreshness? freshness,
    bool? reachable,
    Set<String> readAfter = const {},
  }) async {
    final cache = _cache;
    final queue = _queue;
    if (cache == null || queue == null) return;
    final userId = _userId;
    var raw = await cache.read();
    if (raw != null) await queue.settle(raw, readAfter: readAfter);
    final ops = await cache.readOps();
    if (userId != _userId) return;
    _raw = raw;
    raw = raw == null ? null : applyOps(raw, ops);
    state = FinanceState(
      freshness: freshness ?? state.freshness,
      snapshot: raw,
      ops: ops,
      reachable: reachable ?? state.reachable,
    );
  }

  /// Saves [state] for the line [lineId]: an operation of the queue, on
  /// screen at once. [hold] keeps it on the device while a snackbar with
  /// "Annulla" shows ([holdTime] at most, or until [release]). Null when the
  /// line is not in the cache.
  Future<Enqueued?> classify(
    String lineId,
    LineState state, {
    bool hold = false,
    bool reapplyOnConflict = true,
  }) async {
    final queue = _queue;
    final raw = _raw;
    final line = raw?.lines.where((line) => line.id == lineId).firstOrNull;
    if (queue == null || line == null) return null;
    final enqueued = await queue.enqueue(
      line: line,
      state: state,
      reapplyOnConflict: reapplyOnConflict,
      hold: hold ? holdTime : null,
    );
    await _publish();
    if (hold) {
      _scheduleRelease();
    } else {
      unawaited(send());
    }
    return enqueued;
  }

  /// "Classifica N movimenti" (`docs/spec/movimenti.md`, D1.8): one
  /// operation for each line of [states], without "Annulla" and without
  /// sending again on a conflict, then a sending at once. What Supabase
  /// refuses in this sending leaves the queue: the lines stay chosen, with
  /// no "Non salvato". Without an answer the operations stay waiting; an
  /// answer that comes later follows the queue ("Non salvato").
  Future<BulkOutcome> classifyMany(Map<String, LineState> states) async {
    final queue = _queue;
    final raw = _raw;
    if (queue == null || raw == null) {
      return const BulkOutcome(answered: false);
    }
    final lines = {for (final line in raw.lines) line.id: line};
    final ids = <String>{};
    final gone = <String>{};
    for (final MapEntry(:key, :value) in states.entries) {
      final line = lines[key];
      if (line == null) {
        gone.add(key);
        continue;
      }
      await queue.enqueue(line: line, state: value, reapplyOnConflict: false);
      ids.add(key);
    }
    await _publish();
    if (ids.isEmpty) return BulkOutcome(answered: true, gone: gone);

    bool waiting() => state.ops.any(
      (op) => ids.contains(op.lineId) && op.status == OpStatus.pending,
    );
    _bulk.addAll(ids);
    var answered = true;
    try {
      // A sending already running may not carry these operations: after
      // it, one more.
      for (var round = 0; round < _bulkRounds && waiting(); round++) {
        for (var running = _sending; running != null; running = _sending) {
          await running;
        }
        if (await send() == SendResult.failed) {
          answered = false;
          break;
        }
      }
    } finally {
      _bulk.removeAll(ids);
    }
    if (!answered) return BulkOutcome(answered: false, gone: gone);

    final saved = <String>{};
    final refused = <String, String>{};
    final known = {
      for (final line in _raw?.lines ?? const <CachedLine>[]) line.id,
    };
    for (final id in ids) {
      final op = state.ops
          .where((op) => op.lineId == id && op.op == OpKind.classifyLine)
          .lastOrNull;
      switch (op?.status) {
        case OpStatus.sent:
          saved.add(id);
        case OpStatus.rejected:
          refused[id] = op!.errorKey ?? 'unexpected';
          await queue.discard(op.id);
        case OpStatus.pending:
          // Not sent in the rounds: it stays waiting.
          break;
        default:
          if (known.contains(id)) {
            saved.add(id);
          } else {
            gone.add(id);
          }
      }
    }
    if (refused.isNotEmpty) await _publish();
    developer.log(
      'bulk classify: ${ids.length} lines, ${saved.length} saved, '
      '${refused.length} refused, ${gone.length} not found',
      name: 'finance',
    );
    return BulkOutcome(
      answered: true,
      saved: saved,
      refused: refused,
      gone: gone,
    );
  }

  /// Sendings at most for "Classifica N movimenti".
  static const _bulkRounds = 3;

  /// "Annulla" of a snackbar: the operation goes, and the line is as it was.
  Future<void> undo(Enqueued enqueued) async {
    await _queue?.undo(enqueued);
    await _publish();
  }

  /// The snackbar of [id] closed: it can leave.
  Future<void> release(String id) async {
    await _queue?.release(id);
    unawaited(send());
  }

  /// "Scarta": the refused operation [id] goes.
  Future<void> discard(String id) async {
    await _queue?.discard(id);
    await _publish();
  }

  /// Sends the operations waiting, one sending at a time; while one runs,
  /// it waits for that one.
  Future<SendResult> send() =>
      _sending ??= _exclusive(_send).whenComplete(() => _sending = null);

  Future<SendResult> _send() async {
    final userId = _userId;
    var result = SendResult.nothing;
    // More than one call's worth, or operations made while one ran: at most
    // a few calls in a row.
    for (var call = 0; call < _callsInARow; call++) {
      final queue = _queue;
      if (queue == null || userId != _userId) break;
      if (!await queue.hasReady()) break;
      final outcome = await queue.send(
        ref.read(financeRemoteProvider),
        ref.read(classificationRemoteProvider),
      );
      if (userId != _userId) break;
      if (outcome.result != SendResult.nothing || call == 0) {
        result = outcome.result;
      }
      if (outcome.result == SendResult.failed) {
        _failures++;
        await _publish(reachable: false);
        _tell(outcome.events);
        _scheduleRetry();
        break;
      }
      if (outcome.result == SendResult.nothing) break;
      _failures = 0;
      _retry?.cancel();
      await _publish(reachable: true);
      _tell(outcome.events);
    }
    _scheduleRelease();
    return result;
  }

  /// Tells the screens the [events] of a sending, less the refusals that
  /// "Classifica N movimenti" and F2 tell on their own.
  void _tell(List<QueueEvent> events) {
    for (final event in events) {
      switch (event) {
        case MovementsRejected(:final ids):
          final told = [
            for (final id in ids)
              if (!_awaited.contains(id)) id,
          ];
          if (told.isNotEmpty) _events.add(MovementsRejected(told));
        case LinesRejected(:final lineIds):
          final told = [
            for (final id in lineIds)
              if (!_bulk.contains(id)) id,
          ];
          if (told.isNotEmpty) _events.add(LinesRejected(told));
        default:
          _events.add(event);
      }
    }
  }

  /// Saves the new [movement] (F2, H3) through the queue
  /// (`docs/spec/inserimento.md`, "Movimenti non inviati"): on screen at
  /// once. With [hold] it stays on the device while a snackbar with
  /// "Annulla" shows ([holdTime] at most, or until [release]): `queued`.
  /// Otherwise, with the network, it waits for the answer of Supabase: a
  /// refusal leaves the queue, so F2 keeps its data and says why. Without
  /// the network, or without an answer, it waits on the device: `queued`.
  Future<MovementOutcome> saveMovement(
    ManualMovement movement, {
    bool hold = false,
  }) async {
    final queue = _queue;
    if (queue == null) {
      return const MovementOutcome(MovementSaved.refused, error: 'unexpected');
    }
    final enqueued = await queue.enqueueMovement(
      movement,
      hold: hold ? holdTime : null,
    );
    await _publish();
    if (hold) {
      _scheduleRelease();
      return MovementOutcome(MovementSaved.queued, enqueued: enqueued);
    }
    if (!state.reachable) {
      unawaited(send());
      return MovementOutcome(MovementSaved.queued, enqueued: enqueued);
    }
    _awaited.add(movement.id);
    try {
      // A sending already running may not carry it: after it, one more.
      for (var running = _sending; running != null; running = _sending) {
        await running;
      }
      await send();
    } finally {
      _awaited.remove(movement.id);
    }
    final op = movementOps(state.ops)
        .where((op) => op.lineId == movement.id)
        .firstOrNull;
    switch (op?.status) {
      case OpStatus.pending:
        return MovementOutcome(MovementSaved.queued, enqueued: enqueued);
      case OpStatus.rejected:
        await queue.removeMovement(movement.id);
        await _publish();
        return MovementOutcome(MovementSaved.refused, error: op!.errorKey);
      default:
        unawaited(refresh());
        return MovementOutcome(MovementSaved.saved, enqueued: enqueued);
    }
  }

  /// "Elimina" of a new movement still on the device (E1): it leaves the
  /// queue unsent. False when it was sent meanwhile.
  Future<bool> removeQueuedMovement(String id) async {
    final removed = await _queue?.removeMovement(id) ?? false;
    await _publish();
    return removed;
  }

  /// `delete_manual_movement` (E1.10): a direct action, never in the queue.
  Future<Direct<OpResult>> deleteManualMovement(String transactionId) =>
      direct<OpResult>(
        lineIds: {
          for (final line in _raw?.lines ?? const <CachedLine>[])
            if (line.transactionId == transactionId) line.id,
        },
        call: (saved) => ref
            .read(classificationRemoteProvider)
            .deleteManualMovement(
              transactionId: transactionId,
              version: saved.transactions[transactionId]?.version ?? 0,
            ),
        outcome: (answer) => answer,
        stillValid: (saved) => saved.transactions.containsKey(transactionId),
      );

  /// A direct action on the transaction [transactionId] with its version
  /// as Supabase saved it: "Sposta sui miei Contanti", its "Annulla" and
  /// "Non è la stessa spesa" (`docs/spec/inserimento.md`).
  Future<Direct<OpResult>> transactionAction(
    String transactionId,
    Future<OpResult> Function(
      ClassificationRemote remote,
      String transactionId,
      int version,
    )
    call,
  ) => direct<OpResult>(
    lineIds: {
      for (final line in _raw?.lines ?? const <CachedLine>[])
        if (line.transactionId == transactionId) line.id,
    },
    call: (saved) => call(
      ref.read(classificationRemoteProvider),
      transactionId,
      saved.transactions[transactionId]?.version ?? 0,
    ),
    outcome: (answer) => answer,
    stillValid: (saved) => saved.transactions.containsKey(transactionId),
  );

  /// Calls of `classify_lines` one after the other in one sending.
  static const _callsInARow = 5;

  /// Before leaving the account: one sending, then how many operations are
  /// still waiting (the refused ones do not count).
  Future<int> flush() async {
    await _queue?.releaseAll();
    await send();
    return state.ops.where((op) => op.status == OpStatus.pending).length;
  }

  Future<void> _releaseAllAndSend() async {
    await _queue?.releaseAll();
    await send();
  }

  /// The next sending after one without an answer: 5 s, 15 s, 30 s, 60 s,
  /// then every 5 minutes, only in the foreground.
  void _scheduleRetry() {
    _retry?.cancel();
    if (!_foreground) return;
    final wait = _failures <= retries.length
        ? retries[_failures - 1]
        : lastRetry;
    _retry = Timer(wait, () => unawaited(send()));
  }

  /// A timer for the next held operation.
  void _scheduleRelease() {
    _hold?.cancel();
    final queue = _queue;
    if (queue == null) return;
    unawaited(
      queue.nextRelease().then((next) {
        if (next == null) return;
        final wait = next.difference(ref.read(wallClockProvider)());
        _hold?.cancel();
        _hold = Timer(
          wait.isNegative ? Duration.zero : wait + const Duration(seconds: 1),
          () => unawaited(send()),
        );
      }),
    );
  }

  /// A transfer by hand (`set_manual_transfer`, E5.3): never in the queue.
  /// A conflict reads the line again and tries once more; then the cache is
  /// updated. Null without an answer.
  Future<OpResult?> setManualTransfer({
    required String lineId,
    required String otherAccountId,
    String? otherTransactionId,
    String? fundedTransactionId,
  }) => _online(() async {
    final writes = ref.read(classificationRemoteProvider);
    final reads = ref.read(financeRemoteProvider);
    var version = _raw?.lines
        .where((line) => line.id == lineId)
        .firstOrNull
        ?.version;
    if (version == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    var result = const OpResult(status: 'conflict');
    for (var attempt = 0; attempt < 2; attempt++) {
      result = await writes
          .setManualTransfer(
            lineId: lineId,
            version: version!,
            otherAccountId: otherAccountId,
            otherTransactionId: otherTransactionId,
            fundedTransactionId: fundedTransactionId,
          )
          .timeout(ClassificationQueue.timeout);
      if (result.status != 'conflict') break;
      final lines = await reads.readLinesById([lineId]);
      version = lines.firstOrNull?.version;
      if (version == null) {
        return const OpResult(status: 'error', error: 'not_found');
      }
    }
    return result;
  });

  /// "Trasforma in giroconto" and "Trasforma N addebiti"
  /// (`convert_paypal_charges`): never in the queue, tried once; then the
  /// cache is updated. Null without an answer.
  Future<PaypalConversion?> convertPaypalCharges(
    List<Map<String, Object?>> charges,
  ) => _online(
    () => ref
        .read(classificationRemoteProvider)
        .convertPaypalCharges(charges)
        .timeout(ClassificationQueue.timeout),
  );

  /// A settlement by hand (`set_manual_settlement`, E5.3): never in the
  /// queue. A conflict reads the line again and tries once more; then the
  /// cache is updated. Null without an answer.
  Future<OpResult?> setManualSettlement({
    required String lineId,
    required String otherMemberId,
    String? settlementId,
  }) => _online(() async {
    final writes = ref.read(classificationRemoteProvider);
    final reads = ref.read(financeRemoteProvider);
    var version = _raw?.lines
        .where((line) => line.id == lineId)
        .firstOrNull
        ?.version;
    if (version == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    var result = const OpResult(status: 'conflict');
    for (var attempt = 0; attempt < 2; attempt++) {
      result = await writes
          .setManualSettlement(
            lineId: lineId,
            version: version!,
            otherMemberId: otherMemberId,
            settlementId: settlementId,
          )
          .timeout(ClassificationQueue.timeout);
      if (result.status != 'conflict') break;
      final lines = await reads.readLinesById([lineId]);
      version = lines.firstOrNull?.version;
      if (version == null) {
        return const OpResult(status: 'error', error: 'not_found');
      }
    }
    return result;
  });

  /// The settlements a movement of [cents] can be linked to by hand with
  /// [otherMemberId] (E5.3); null without an answer.
  Future<List<OpenSettlement>?> openSettlements({
    required String otherMemberId,
    required bool outgoing,
    required int cents,
  }) => _online(
    () => ref
        .read(financeRemoteProvider)
        .readOpenSettlements(
          otherMemberId: otherMemberId,
          outgoing: outgoing,
          cents: cents,
        )
        .timeout(ClassificationQueue.timeout),
    refreshAfter: false,
  );

  /// A direct action (A55-3): only with the network, never in the queue.
  /// First the queue is sent; if operations on [lineIds] still wait, sent
  /// and not yet in the cache, or refused, nothing starts (`blocked`). Then
  /// [call] runs with the cache as Supabase saved it (the versions to send);
  /// a conflict updates the cache and runs [call] once more, if [stillValid]
  /// says the action still makes sense with the new cache. After an action
  /// saved the cache is updated before the answer. [outcome] reads the
  /// common outcome from the answer.
  Future<Direct<T>> direct<T>({
    required Set<String> lineIds,
    required Future<T> Function(FinanceSnapshot saved) call,
    required OpResult Function(T answer) outcome,
    bool Function(FinanceSnapshot saved)? stillValid,
  }) async {
    if (_raw == null) return const Direct(DirectStatus.failed);
    await send();
    if (_waiting(lineIds)) {
      await refresh();
      if (_waiting(lineIds)) return const Direct(DirectStatus.blocked);
    }
    T? answer;
    for (var attempt = 0; attempt < 2; attempt++) {
      final saved = _raw;
      if (saved == null) return const Direct(DirectStatus.failed);
      if (attempt > 0 && !(stillValid?.call(saved) ?? true)) {
        return const Direct(DirectStatus.conflict);
      }
      try {
        answer = await _online(
          () => call(saved).timeout(ClassificationQueue.timeout),
          refreshAfter: false,
        );
      } on Object {
        return const Direct(DirectStatus.failed);
      }
      if (answer == null) return const Direct(DirectStatus.offline);
      final result = outcome(answer);
      if (result.status != 'conflict') {
        await refresh();
        return result.saved
            ? Direct(DirectStatus.done, value: answer)
            : Direct(DirectStatus.refused, error: result.error, value: answer);
      }
      await refresh();
    }
    return Direct(DirectStatus.conflict, value: answer);
  }

  /// Whether an operation on [lineIds] is kept on the device: waiting,
  /// sent and not yet in the cache, or refused.
  bool _waiting(Set<String> lineIds) =>
      state.ops.any((op) => lineIds.contains(op.lineId));

  /// A new category, with an id made on the device (E2): an income
  /// without [parentId], on one level; with [newMacro] the macro is made
  /// first, shared, with [parentId] as its id.
  Future<OnlineResult> createCategory({
    required String id,
    required String? parentId,
    required String name,
    required String kind,
    required bool personal,
    String? newMacro,
  }) => _write((householdId, memberId) async {
    final remote = ref.read(classificationRemoteProvider);
    if (newMacro != null && parentId != null) {
      await remote.insertCategory(
        id: parentId,
        householdId: householdId,
        name: newMacro,
        kind: kind,
        scope: 'shared',
      );
    }
    await remote.insertCategory(
      id: id,
      householdId: householdId,
      parentId: parentId,
      name: name,
      kind: kind,
      scope: personal ? 'personal' : 'shared',
      ownerMemberId: personal ? memberId : null,
    );
  });

  /// A personal category made shared (E2).
  Future<OnlineResult> shareCategory(String id) => _write(
    (_, _) => ref.read(classificationRemoteProvider).shareCategory(id),
  );

  /// A new person of the own address book, with an id made on the device
  /// (E4).
  Future<OnlineResult> createContact({
    required String id,
    required String name,
  }) => _write(
    (householdId, memberId) => ref
        .read(classificationRemoteProvider)
        .insertContact(
          id: id,
          householdId: householdId,
          ownerMemberId: memberId,
          name: name,
        ),
  );

  /// A new name of a person of the own address book (I8), also on the
  /// advances, where the other members read it.
  Future<OnlineResult> renameContact(String id, String name) =>
      _write((_, _) async {
        final remote = ref.read(classificationRemoteProvider);
        await remote.updateContact(id, name: name);
        await remote.moveAdvances(from: id, to: id);
      });

  /// Archives a person of the own address book, or brings it back (I8).
  Future<OnlineResult> archiveContact(String id, {required bool archived}) =>
      _write(
        (_, _) => ref
            .read(classificationRemoteProvider)
            .updateContact(id, archived: archived),
      );

  /// The note of the line [lineId] (E1.4), or none with null: the last one
  /// wins.
  Future<OnlineResult> setLineNote(String lineId, String? note) => _write(
    (_, _) => ref.read(classificationRemoteProvider).setLineNote(lineId, note),
  );

  /// "Unisci doppioni" (I8): the advances and the debts of [from] go to [to],
  /// then [from] is archived.
  Future<OnlineResult> mergeContacts({
    required String from,
    required String to,
  }) => _write((_, _) async {
    final remote = ref.read(classificationRemoteProvider);
    await remote.moveAdvances(from: from, to: to);
    await remote.moveDebts(from: from, to: to);
    await remote.updateContact(from, archived: true);
  });

  /// A direct action on an advance, with its own version as Supabase saved
  /// it (C3): "Ricevuto in contanti", "Trasforma in spesa".
  Future<Direct<OpResult>> advanceAction(
    CachedAdvance advance,
    Future<OpResult> Function(ClassificationRemote remote, int version) call,
  ) => direct<OpResult>(
    lineIds: {advance.lineId},
    call: (saved) => call(
      ref.read(classificationRemoteProvider),
      saved.advances[advance.lineId]?.version ?? 0,
    ),
    outcome: (answer) => answer,
    stillValid: (saved) =>
        saved.advances[advance.lineId]?.id == advance.id &&
        !saved.advances[advance.lineId]!.writtenOff,
  );

  /// A direct action on a debt, with its own version as Supabase saved it:
  /// "Pagato in contanti", "Non devo più restituirli", another person.
  Future<Direct<OpResult>> debtAction(
    CachedDebt debt,
    Future<OpResult> Function(ClassificationRemote remote, int version) call,
  ) => direct<OpResult>(
    lineIds: {
      for (final line in _raw?.lines ?? const <CachedLine>[])
        if (line.transactionId == debt.transactionId) line.id,
    },
    call: (saved) => call(
      ref.read(classificationRemoteProvider),
      saved.debts[debt.transactionId]?.version ?? 0,
    ),
    outcome: (answer) => answer,
    stillValid: (saved) => saved.debts[debt.transactionId]?.id == debt.id,
  );

  /// "Pareggia" with a person: [settlement] is the argument of
  /// `settle_person`, less the version of the line [lineId] that paid the
  /// difference.
  Future<Direct<OpResult>> settlePerson(
    Map<String, Object?> settlement, {
    String? lineId,
  }) => lineId == null
      ? direct<OpResult>(
          lineIds: const {},
          call: (_) =>
              ref.read(classificationRemoteProvider).settlePerson(settlement),
          outcome: (answer) => answer,
        )
      : lineAction(
          lineId,
          (remote, version) => remote.settlePerson({
            ...settlement,
            'line_id': lineId,
            'version': version,
          }),
        );

  /// "Annulla il pareggio" of the settlement [id].
  Future<Direct<OpResult>> cancelPersonSettlement(String id) =>
      direct<OpResult>(
        lineIds: {
          for (final MapEntry(:key, :value)
              in (_raw?.settlementOfLine ?? const <String, String>{}).entries)
            if (value == id) key,
        },
        call: (_) =>
            ref.read(classificationRemoteProvider).cancelPersonSettlement(id),
        outcome: (answer) => answer,
      );

  /// A direct action on the line [lineId], with its version as Supabase
  /// saved it: the advances and the refunds (E4, E5.3, E1.11).
  Future<Direct<OpResult>> lineAction(
    String lineId,
    Future<OpResult> Function(ClassificationRemote remote, int version) call,
  ) {
    CachedLine? find(FinanceSnapshot? saved) =>
        saved?.lines.where((line) => line.id == lineId).firstOrNull;
    final transactionId = find(_raw)?.transactionId;
    return direct<OpResult>(
      lineIds: {
        for (final line in _raw?.lines ?? const <CachedLine>[])
          if (line.transactionId == transactionId) line.id,
      },
      call: (saved) => call(
        ref.read(classificationRemoteProvider),
        find(saved)?.version ?? 0,
      ),
      outcome: (answer) => answer,
      stillValid: (saved) => find(saved) != null,
    );
  }

  /// A new tag, with an id made on the device.
  Future<OnlineResult> createTag({
    required String id,
    required String name,
    required bool personal,
  }) => _write(
    (householdId, memberId) => ref
        .read(classificationRemoteProvider)
        .insertTag(
          id: id,
          householdId: householdId,
          name: name,
          scope: personal ? 'personal' : 'shared',
          ownerMemberId: personal ? memberId : null,
        ),
  );

  /// Changes a category (I6): its name, its macro, the 730 of the new
  /// classifications, or personal to shared.
  Future<OnlineResult> updateCategory(
    String id, {
    String? name,
    String? parentId,
    bool? deductible,
    bool share = false,
  }) => _write(
    (_, _) => ref
        .read(classificationRemoteProvider)
        .updateCategory(
          id,
          name: name,
          parentId: parentId,
          deductible: deductible,
          share: share,
        ),
  );

  /// Archives a category with its subcategories, or brings it back (I6).
  Future<OnlineResult> archiveCategory(String id, {required bool archived}) =>
      _write(
        (_, _) => ref
            .read(classificationRemoteProvider)
            .archiveCategory(id, archived: archived),
      );

  /// "Unisci in…" (I6): the lines of [from] go to [into].
  Future<OnlineResult> mergeCategories({
    required String from,
    required String into,
  }) => _write(
    (_, _) => ref
        .read(classificationRemoteProvider)
        .mergeCategories(from: from, into: into),
  );

  /// Changes a tag (I7): its name, archived or not, or personal to shared.
  Future<OnlineResult> updateTag(
    String id, {
    String? name,
    bool? archived,
    bool share = false,
  }) => _write(
    (_, _) => ref
        .read(classificationRemoteProvider)
        .updateTag(id, name: name, archived: archived, share: share),
  );

  /// "Unisci in…" (I7): the lines of [from] take [into].
  Future<OnlineResult> mergeTags({
    required String from,
    required String into,
  }) => _write(
    (_, _) => ref
        .read(classificationRemoteProvider)
        .mergeTags(from: from, into: into),
  );

  Future<OnlineResult> _write(
    Future<void> Function(String householdId, String memberId) write,
  ) async {
    final raw = _raw;
    if (raw == null) return OnlineResult.failed;
    try {
      final done = await _online(() async {
        await write(
          raw.householdId,
          raw.memberId,
        ).timeout(ClassificationQueue.timeout);
        return true;
      });
      if (done == null) return OnlineResult.offline;
      // The new category or tag is in the cache before the sheet uses it.
      await refresh();
      return OnlineResult.done;
    } on DuplicateNameException {
      return OnlineResult.duplicate;
    } on Object {
      return OnlineResult.failed;
    }
  }

  /// Runs [call], which needs the network, among the calls to Supabase;
  /// null without an answer. The cache is updated afterwards. An error of
  /// Supabase is thrown.
  Future<T?> _online<T>(
    Future<T> Function() call, {
    bool refreshAfter = true,
  }) async {
    try {
      final result = await _exclusive(call);
      state = state.copyWith(reachable: true);
      if (refreshAfter) unawaited(refresh());
      return result;
    } on DuplicateNameException {
      state = state.copyWith(reachable: true);
      rethrow;
    } on Object catch (error) {
      developer.log(
        'online action failed: ${remoteErrorCode(error)}',
        name: 'finance',
      );
      if (RemoteFailure.of(error) == RemoteFailure.connection &&
          error is! Error) {
        state = state.copyWith(reachable: false);
        return null;
      }
      state = state.copyWith(reachable: true);
      rethrow;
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
    if (_raw != null && _raw!.unclassified != unclassified) await _publish();
  }

  /// The snapshot of the Summary saved in the cache; null without one.
  Future<String?> readSummary() async {
    final cache = await _open();
    return cache == null ? null : await cache.readSummary();
  }

  /// Keeps the snapshot of the investments in the cache of the account.
  Future<void> saveInvestments(String json) async =>
      await (await _open())?.saveInvestments(json);

  /// The snapshot of the investments, or null.
  Future<String?> readInvestments() async {
    final cache = await _open();
    return cache == null ? null : await cache.readInvestments();
  }

  /// Keeps the snapshot of the Analysis in the cache of the account.
  Future<void> saveAnalysis(String json) async =>
      await _cache?.saveAnalysis(json);

  /// The snapshot of the Analysis, or null.
  Future<String?> readAnalysis() async {
    final cache = await _open();
    return cache == null ? null : await cache.readAnalysis();
  }

  /// Keeps the snapshot of the reports in the cache of the account.
  Future<void> saveReports(String json) async =>
      await _cache?.saveReports(json);

  /// The snapshot of the reports, or null.
  Future<String?> readReports() async {
    final cache = await _open();
    return cache == null ? null : await cache.readReports();
  }

  /// Keeps the snapshot of the piggy banks in the cache of the account.
  Future<void> savePiggyBanks(String json) async =>
      await _cache?.savePiggyBanks(json);

  /// The snapshot of the piggy banks, or null.
  Future<String?> readPiggyBanks() async {
    final cache = await _open();
    return cache == null ? null : await cache.readPiggyBanks();
  }

  /// Saves the snapshot of the Summary, and its number to classify.
  Future<void> saveSummary(String json, {required int unclassified}) async {
    final cache = await _open();
    if (cache == null) return;
    await cache.saveSummary(json);
    await cache.saveUnclassified(unclassified);
    if (_raw != null && _raw!.unclassified != unclassified) await _publish();
  }

  /// Erases the cache of [userId], the operations waiting included: "Esci"
  /// and the deletion of the account. It never throws.
  Future<void> erase(String userId) async {
    try {
      FinanceCache cache;
      if (userId == _userId && _cache != null) {
        cache = _cache!;
        _cache = null;
        _queue = null;
        _raw = null;
        _userId = null;
      } else {
        cache = FinanceCache(ref.read(financeDatabaseOpenerProvider)(userId));
      }
      _retry?.cancel();
      _hold?.cancel();
      await _running?.catchError((_) {});
      await _sending?.catchError((_) => SendResult.nothing);
      await cache.clear();
      await cache.close();
    } on Object catch (error) {
      developer.log('erase failed: ${error.runtimeType}', name: 'finance');
    }
    state = const FinanceState();
    // The exports hold the same movements.
    await ref.read(fileSharerProvider).clear();
  }

  /// The cache of the signed-in account, opened and read if it was not;
  /// null without a session.
  Future<FinanceCache?> _open() async {
    // One opening at a time: two screens that ask together would open two
    // databases, and the second one would hide what the first one reads.
    while (_opening != null) {
      await _opening;
    }
    final opening = _openCache();
    _opening = opening;
    try {
      return await opening;
    } finally {
      _opening = null;
    }
  }

  Future<FinanceCache?> _openCache() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return null;
    if (userId == _userId && _cache != null) return _cache;
    await _close();
    final cache = FinanceCache(ref.read(financeDatabaseOpenerProvider)(userId));
    _userId = userId;
    _cache = cache;
    _queue = ClassificationQueue(
      cache: cache,
      now: ref.read(wallClockProvider),
    );
    final raw = await cache.read();
    if (userId == _userId) {
      // The saved data shows at once; the chip waits for the update.
      await _publish(
        freshness: raw == null
            ? FinanceFreshness.loading
            : FinanceFreshness.fresh,
      );
    }
    return cache;
  }

  /// Closes the cache in memory: the session ended, or another one began.
  Future<void> _close() async {
    final cache = _cache;
    _cache = null;
    _queue = null;
    _raw = null;
    _userId = null;
    _retry?.cancel();
    _hold?.cancel();
    _failures = 0;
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
