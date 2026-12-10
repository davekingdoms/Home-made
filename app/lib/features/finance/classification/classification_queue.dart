import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:uuid/uuid.dart';

/// The kinds of operation of [PendingOps].
abstract final class OpKind {
  /// The whole state of one line, sent with `classify_lines`.
  static const classifyLine = 'classify_line';

  /// New movements: iteration 7, not handled yet.
  static const insertMovement = 'insert_movement';
}

/// The states of an operation of [PendingOps].
abstract final class OpStatus {
  /// Waiting to be sent, or held by a snackbar.
  static const pending = 'pending';

  /// Saved by Supabase, until the cache has the version it returned.
  static const sent = 'sent';

  /// Refused by Supabase: "Non salvato".
  static const rejected = 'rejected';
}

/// The classification operations of [ops] that change what the screens
/// show: the pending and the sent ones, in the order they were made.
Iterable<PendingOp> shownOps(List<PendingOp> ops) => ops.where(
  (op) => op.op == OpKind.classifyLine && op.status != OpStatus.rejected,
);

/// [raw] with the operations [ops] applied on top
/// (`docs/spec/dettaglio.md`, section 1): kind, category, flags, tags and
/// the preview of the shares of every line they touch, and the number to
/// classify less the items of "Da classificare" they classify, never under
/// zero. The refused operations are not applied: their lines stay as the
/// server sees them.
FinanceSnapshot applyOps(FinanceSnapshot raw, List<PendingOp> ops) {
  final shown = shownOps(ops).toList();
  if (shown.isEmpty) return raw;
  final lines = {for (final line in raw.lines) line.id: line};
  final shares = {...raw.shares};
  final tags = {...raw.lineTags};
  for (final op in shown) {
    final line = lines[op.lineId];
    if (line == null) continue;
    final state = LineState.decode(op.state);
    final category = raw.categories[state.categoryId];
    final changed = line.copyWith(
      kind: Value(state.kind),
      categoryId: Value(state.categoryId),
      deductible730:
          state.deductible730 ?? category?.deductible730Default ?? false,
      excludedFromBudget: state.excludedFromBudget,
    );
    lines[line.id] = changed;
    final weights = weightsOf(state.shares, changed, raw);
    if (weights.isNotEmpty) {
      shares[line.id] = previewShares(changed, weights, raw);
    }
    tags[line.id] = state.tagIds;
  }
  final overlaid = raw.copyWith(
    lines: lines.values.toList(),
    shares: shares,
    lineTags: tags,
  );
  final before = {for (final item in inboxItems(raw)) item.key};
  final after = {for (final item in inboxItems(overlaid)) item.key};
  final classified = before.difference(after).length;
  return overlaid.copyWith(
    unclassified: math.max(0, raw.unclassified - classified),
  );
}

/// What the queue tells the screens after a sending.
@immutable
sealed class QueueEvent {
  const new();
}

/// A line changed elsewhere was saved with the own state ("vince
/// l'ultima", E1.9); [previous] is the state read again, to undo, or null
/// when the line was to classify.
class SavedOverConflict extends QueueEvent {
  const new(this.lineId, this.previous);

  final String lineId;
  final LineState? previous;
}

/// The line can no longer be changed: it was deleted, or the own member is
/// no longer involved (`not_found`).
class LineGone extends QueueEvent {
  const new(this.lineId);

  final String lineId;
}

/// Supabase refused the operations of [lineIds].
class LinesRejected extends QueueEvent {
  const new(this.lineIds);

  final List<String> lineIds;
}

/// How a sending went.
enum SendResult {
  /// Nothing was ready to send.
  nothing,

  /// Supabase answered.
  answered,

  /// No answer, or an error of Supabase: the operations stay pending.
  failed,
}

/// The outcome of [ClassificationQueue.send].
@immutable
class SendOutcome {
  const new(this.result, [this.events = const []]);

  final SendResult result;
  final List<QueueEvent> events;
}

/// An operation just made, with the one it replaced: "Annulla" puts that
/// one back.
typedef Enqueued = ({PendingOp op, PendingOp? replaced});

/// The queue of the classifications (`docs/spec/dettaglio.md`, section 1):
/// the operations stay on the device until Supabase saved them and the
/// cache has the version it returned. One operation for each line: a new
/// change of the same line takes the place of the pending one and keeps
/// the version read first.
///
/// The logs say only counts, keys and outcomes: never lines, amounts,
/// counterparties, categories or tags.
class ClassificationQueue {
  new({required this.cache, required this.now, String Function()? newId})
    : _newId = newId ?? const Uuid().v4;

  final FinanceCache cache;

  /// The time of the device.
  final DateTime Function() now;

  final String Function() _newId;

  /// Operations in one call of `classify_lines`.
  static const maxOps = 500;

  /// Longest wait for an answer.
  static const timeout = Duration(seconds: 30);

  /// Sendings again after a conflict, from E1.
  static const reapplies = 2;

  /// Makes the operation that brings [line] to [state]. [hold] keeps it on
  /// the device that long, or until [release]: the time of a snackbar with
  /// "Annulla".
  Future<Enqueued> enqueue({
    required CachedLine line,
    required LineState state,
    bool reapplyOnConflict = true,
    Duration? hold,
  }) async {
    final ops = await cache.readOps();
    final mine = [
      for (final op in ops)
        if (op.lineId == line.id && op.op == OpKind.classifyLine) op,
    ];
    // A refused operation is replaced by the new one ("Correggi").
    for (final op in mine) {
      if (op.status == OpStatus.rejected) await cache.deleteOp(op.id);
    }
    final pending = mine
        .where((op) => op.status == OpStatus.pending)
        .firstOrNull;
    final sent = mine.where((op) => op.status == OpStatus.sent).lastOrNull;
    final holdUntil = hold == null
        ? null
        : now().add(hold).toUtc().toIso8601String();
    final PendingOp op;
    if (pending != null) {
      op = pending.copyWith(
        state: state.encode(),
        reapplyOnConflict: reapplyOnConflict,
        holdUntil: Value(holdUntil),
      );
    } else {
      op = PendingOp(
        id: _newId(),
        op: OpKind.classifyLine,
        lineId: line.id,
        state: state.encode(),
        readVersion: sent?.returnedVersion ?? line.version,
        reapplyOnConflict: reapplyOnConflict,
        createdAt: now().toUtc().toIso8601String(),
        holdUntil: holdUntil,
        attempts: 0,
        status: OpStatus.pending,
      );
    }
    await cache.putOp(op);
    return (op: op, replaced: pending);
  }

  /// "Annulla": [enqueued] goes, and the operation it replaced comes back.
  Future<void> undo(Enqueued enqueued) async {
    final replaced = enqueued.replaced;
    if (replaced != null) {
      await cache.putOp(replaced);
    } else {
      await cache.deleteOp(enqueued.op.id);
    }
  }

  /// The operation [id] can leave now.
  Future<void> release(String id) async {
    for (final op in await cache.readOps()) {
      if (op.id == id && op.holdUntil != null) {
        await cache.putOp(op.copyWith(holdUntil: const Value(null)));
      }
    }
  }

  /// Every operation can leave now: the app goes to the background.
  Future<void> releaseAll() async {
    for (final op in await cache.readOps()) {
      if (op.holdUntil != null) {
        await cache.putOp(op.copyWith(holdUntil: const Value(null)));
      }
    }
  }

  /// "Scarta": the operation [id] goes.
  Future<void> discard(String id) => cache.deleteOp(id);

  /// When the next held operation can leave; null without one.
  Future<DateTime?> nextRelease() async {
    DateTime? next;
    for (final op in await cache.readOps()) {
      final hold = op.holdUntil;
      if (op.status != OpStatus.pending || hold == null) continue;
      final time = DateTime.parse(hold);
      if (next == null || time.isBefore(next)) next = time;
    }
    return next;
  }

  /// Removes the sent operations that [raw] already shows: the cache has
  /// their line with the version returned, or no longer has the line.
  Future<void> settle(FinanceSnapshot raw) async {
    final lines = {for (final line in raw.lines) line.id: line};
    for (final op in await cache.readOps()) {
      if (op.status != OpStatus.sent) continue;
      final line = lines[op.lineId];
      if (line == null || line.version >= (op.returnedVersion ?? 0)) {
        await cache.deleteOp(op.id);
      }
    }
  }

  /// Whether an operation is ready to leave.
  Future<bool> hasReady() async => (await _ready()).isNotEmpty;

  Future<List<PendingOp>> _ready() async {
    final time = now();
    return [
      for (final op in await cache.readOps())
        if (op.op == OpKind.classifyLine &&
            op.status == OpStatus.pending &&
            (op.holdUntil == null ||
                !DateTime.parse(op.holdUntil!).isAfter(time)))
          op,
    ].take(maxOps).toList();
  }

  /// Sends the pending operations that are not held, in the order they
  /// were made, at most [maxOps]; the answers become the states of the
  /// operations, and the [QueueEvent]s of the outcome.
  Future<SendOutcome> send(
    FinanceRemote reads,
    ClassificationRemote writes,
  ) async {
    final ready = await _ready();
    if (ready.isEmpty) return const SendOutcome(SendResult.nothing);

    final List<OpResult> results;
    try {
      results = await writes
          .classifyLines([
            for (final op in ready)
              LineState.decode(op.state).toOp(op.lineId, op.readVersion),
          ])
          .timeout(timeout);
      if (results.length != ready.length) {
        throw StateError('classify_lines answered a different count');
      }
    } on InvalidOpsException {
      developer.log(
        'classify refused: invalid_ops, ${ready.length} operations',
        name: 'finance',
      );
      for (final op in ready) {
        await cache.putOp(
          op.copyWith(
            status: OpStatus.rejected,
            errorKey: const Value('invalid_ops'),
          ),
        );
      }
      return SendOutcome(SendResult.answered, [
        LinesRejected([for (final op in ready) op.lineId]),
      ]);
    } on Object catch (error) {
      developer.log(
        'classify failed: ${remoteErrorCode(error)}, '
        '${ready.length} operations',
        name: 'finance',
      );
      for (final op in ready) {
        await cache.putOp(op.copyWith(attempts: op.attempts + 1));
      }
      return const SendOutcome(SendResult.failed);
    }

    final events = <QueueEvent>[];
    final rejected = <String>[];
    final gone = <String>[];
    var conflicts = <PendingOp>[];
    var saved = 0;
    Future<void> answer(PendingOp op, OpResult result) async {
      switch (result) {
        case OpResult(saved: true):
          saved++;
          await cache.putOp(
            op.copyWith(
              status: OpStatus.sent,
              returnedVersion: Value(result.version),
              holdUntil: const Value(null),
            ),
          );
        case OpResult(status: 'conflict') when op.reapplyOnConflict:
          conflicts.add(op);
        case OpResult(status: 'conflict'):
          rejected.add(op.lineId);
          await cache.putOp(
            op.copyWith(
              status: OpStatus.rejected,
              errorKey: const Value('conflict'),
            ),
          );
        case OpResult(error: 'not_found'):
          gone.add(op.lineId);
          await cache.deleteOp(op.id);
        case OpResult(:final error):
          rejected.add(op.lineId);
          await cache.putOp(
            op.copyWith(
              status: OpStatus.rejected,
              errorKey: Value(error ?? 'unexpected'),
            ),
          );
      }
    }

    for (final (index, op) in ready.indexed) {
      await answer(op, results[index]);
    }

    // The last one wins: the lines are read again and the same states go
    // with the new versions, at most [reapplies] times.
    final previous = <String, LineState?>{};
    for (var round = 0; round < reapplies && conflicts.isNotEmpty; round++) {
      final batch = conflicts;
      conflicts = [];
      final ids = [for (final op in batch) op.lineId];
      final List<OpResult> again;
      final retried = <PendingOp>[];
      try {
        final lines = await reads.readLinesById(ids).timeout(timeout);
        final shares = await reads.readSharesOf(ids).timeout(timeout);
        final tags = await reads.readLineTagsOf(ids).timeout(timeout);
        await cache.putLines(lines, asked: ids);
        await cache.putLineDetails(ids, shares, tags);
        final byId = {
          for (final line in lines)
            if (line.deletedAt == null) line.id: line,
        };
        for (final op in batch) {
          final line = byId[op.lineId];
          if (line == null) {
            gone.add(op.lineId);
            await cache.deleteOp(op.id);
            continue;
          }
          previous.putIfAbsent(
            op.lineId,
            () => stateFrom(
              line,
              [
                for (final share in shares)
                  if (share.lineId == line.id) share,
              ],
              [
                for (final tag in tags)
                  if (tag.lineId == line.id) tag.tagId,
              ],
            ),
          );
          final moved = op.copyWith(readVersion: line.version);
          await cache.putOp(moved);
          retried.add(moved);
        }
        if (retried.isEmpty) break;
        again = await writes
            .classifyLines([
              for (final op in retried)
                LineState.decode(op.state).toOp(op.lineId, op.readVersion),
            ])
            .timeout(timeout);
      } on Object catch (error) {
        // They stay pending, with the version read last: the next sending
        // tries again.
        developer.log(
          'reapply failed: ${remoteErrorCode(error)}',
          name: 'finance',
        );
        break;
      }
      for (final (index, op) in retried.indexed) {
        final result = again[index];
        await answer(op, result);
        if (result.saved) {
          events.add(SavedOverConflict(op.lineId, previous[op.lineId]));
        }
      }
    }
    for (final op in conflicts) {
      rejected.add(op.lineId);
      await cache.putOp(
        op.copyWith(
          status: OpStatus.rejected,
          errorKey: const Value('conflict'),
        ),
      );
    }

    if (gone.isNotEmpty) {
      try {
        await cache.putLines(
          await reads.readLinesById(gone).timeout(timeout),
          asked: gone,
        );
      } on Object catch (error) {
        await cache.removeLines(gone);
        developer.log(
          'read after not_found failed: ${remoteErrorCode(error)}',
          name: 'finance',
        );
      }
      events.addAll([for (final id in gone) LineGone(id)]);
    }
    if (rejected.isNotEmpty) events.add(LinesRejected(rejected));
    developer.log(
      'classify answered: ${ready.length} sent, $saved saved, '
      '${rejected.length} refused, ${gone.length} not found',
      name: 'finance',
    );
    return SendOutcome(SendResult.answered, events);
  }
}
