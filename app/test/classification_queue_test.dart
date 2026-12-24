import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';

import 'helpers/finance_fakes.dart';

/// The queue of the classifications (`docs/spec/dettaglio.md`, section 1),
/// on drift in memory. Invented movements only.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  var now = DateTime.utc(2031, 12, 6, 9, 40);
  late FakeFinanceRemote finance;
  late FakeClassificationRemote server;
  late FinanceCache cache;
  late ClassificationQueue queue;
  var ids = 0;

  final grocery = LineState(
    kind: 'expense',
    categoryId: groceryId,
    shares: const PayerOnlyShares(),
  );

  setUp(() async {
    now = DateTime.utc(2031, 12, 6, 9, 40);
    ids = 0;
    finance = FakeFinanceRemote(unclassified: 2)
      ..addMovement(
        transactionOf(
          't1',
          cents: -8240,
          date: '2031-12-05',
          counterparty: 'Alimentari Uno',
          minute: 2,
        ),
      )
      ..addMovement(
        transactionOf(
          't2',
          cents: -2399,
          date: '2031-12-04',
          counterparty: 'Spesa Esempio',
          minute: 1,
        ),
      );
    server = FakeClassificationRemote(finance);
    cache = FinanceCache(FinanceDatabase(NativeDatabase.memory()));
    queue = ClassificationQueue(
      cache: cache,
      now: () => now,
      newId: () => 'op-${++ids}',
    );
    await cache.update(finance, now);
  });

  tearDown(() => cache.close());

  Future<FinanceSnapshot> raw() async => (await cache.read())!;

  Future<CachedLine> line(String id) async =>
      (await raw()).lines.firstWhere((line) => line.id == id);

  Future<FinanceSnapshot> shown() async =>
      applyOps(await raw(), await cache.readOps());

  test('a new change of the same line takes the place of the pending one, '
      'with the version read first', () async {
    final first = await line('line-t1');
    await queue.enqueue(line: first, state: grocery);
    // Another update brought a newer version of the line.
    await queue.enqueue(
      line: first.copyWith(version: 7),
      state: grocery.copyWith(excludedFromBudget: true),
    );
    final ops = await cache.readOps();
    expect(ops, hasLength(1));
    expect(ops.single.readVersion, 1);
    expect(LineState.decode(ops.single.state).excludedFromBudget, isTrue);
  });

  test('the operations show on top of the cache, and the badge counts '
      'them', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    final snapshot = await shown();
    final changed = snapshot.lines.firstWhere((line) => line.id == 'line-t1');
    expect(changed.kind, 'expense');
    expect(changed.categoryId, groceryId);
    expect(snapshot.shares['line-t1']!.single.amountCents, -8240);
    expect(snapshot.unclassified, 1);
    expect(inboxItems(snapshot).map((item) => item.transactionId), ['t2']);

    // Never under zero.
    await queue.enqueue(line: await line('line-t2'), state: grocery);
    expect(
      applyOps(
        (await raw()).copyWith(unclassified: 1),
        await cache.readOps(),
      ).unclassified,
      0,
    );
  });

  test(
    '"Con tutti" shows the default shares at the date of the line',
    () async {
      await queue.enqueue(
        line: await line('line-t1'),
        state: grocery.copyWith(shares: const DefaultShares()),
      );
      final shares = (await shown()).shares['line-t1']!;
      expect(
        {for (final share in shares) share.memberId: share.amountCents},
        {annaId: -4120, brunoId: -4120},
      );
    },
  );

  test('a held operation waits; "Annulla" removes it and the line comes '
      'back', () async {
    final enqueued = await queue.enqueue(
      line: await line('line-t1'),
      state: grocery,
      hold: const Duration(seconds: 10),
    );
    expect((await queue.send(finance, server)).result, SendResult.nothing);
    expect(server.calls, isEmpty);
    expect((await shown()).unclassified, 1);

    await queue.undo(enqueued);
    expect(await cache.readOps(), isEmpty);
    expect((await shown()).unclassified, 2);
  });

  test('"Annulla" of a change merged with a pending one puts that one '
      'back', () async {
    final first = await queue.enqueue(
      line: await line('line-t1'),
      state: grocery,
    );
    final second = await queue.enqueue(
      line: await line('line-t1'),
      state: grocery.copyWith(excludedFromBudget: true),
      hold: const Duration(seconds: 10),
    );
    await queue.undo(second);
    expect(await cache.readOps(), [first.op]);
  });

  test('a held operation leaves after its time, or when released', () async {
    final enqueued = await queue.enqueue(
      line: await line('line-t1'),
      state: grocery,
      hold: const Duration(seconds: 10),
    );
    expect(await queue.nextRelease(), now.add(const Duration(seconds: 10)));
    now = now.add(const Duration(seconds: 11));
    expect((await queue.send(finance, server)).result, SendResult.answered);
    expect(server.calls, hasLength(1));

    final other = await queue.enqueue(
      line: await line('line-t2'),
      state: grocery,
      hold: const Duration(seconds: 10),
    );
    await queue.release(other.op.id);
    await queue.send(finance, server);
    expect(server.calls, hasLength(2));
    expect(enqueued.op.id, isNot(other.op.id));
  });

  test('ok: sent, and it stays until the cache has the version '
      'returned', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    final outcome = await queue.send(finance, server);
    expect(outcome.result, SendResult.answered);
    expect(server.calls.single.single, {
      'line_id': 'line-t1',
      'version': 1,
      'kind': 'expense',
      'category_id': groceryId,
      'shares': {'mode': 'payer_only'},
      'tag_ids': <String>[],
      'deductible_730': null,
      'excluded_from_budget': false,
    });
    var op = (await cache.readOps()).single;
    expect(op.status, OpStatus.sent);
    expect(op.returnedVersion, 2);

    // The cache still has version 1: the operation stays on top.
    await queue.settle(await raw());
    expect(await cache.readOps(), hasLength(1));
    expect((await shown()).unclassified, 1);

    finance.unclassified = 1;
    await cache.update(finance, now);
    await queue.settle(await raw());
    expect(await cache.readOps(), isEmpty);
    op = op.copyWith();
    expect((await raw()).lines.firstWhere((l) => l.id == 'line-t1').version, 2);
  });

  test('unchanged: sent as well', () async {
    server.scripted.add([const OpResult(status: 'unchanged', version: 1)]);
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    await queue.send(finance, server);
    final op = (await cache.readOps()).single;
    expect(op.status, OpStatus.sent);
    expect(op.returnedVersion, 1);
  });

  test('conflict from E1: read again and sent again with the new version, '
      'twice, then saved', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    // Another device classified the line meanwhile.
    finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
      version: 3,
      excludedFromBudget: true,
    );
    server.scripted.addAll([
      [const OpResult(status: 'conflict', version: 3)],
      [const OpResult(status: 'conflict', version: 4)],
    ]);
    final outcome = await queue.send(finance, server);
    expect(server.calls, hasLength(3));
    expect(server.calls[1].single['version'], 3);
    expect(server.calls[2].single['version'], 3);
    final op = (await cache.readOps()).single;
    expect(op.status, OpStatus.sent);
    expect(
      outcome.events.whereType<SavedOverConflict>().single.lineId,
      'line-t1',
    );
    // The line was to classify: nothing to put back.
    expect(
      outcome.events.whereType<SavedOverConflict>().single.previous,
      isNull,
    );
  });

  test('conflict still after two sendings again: refused', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    server.scripted.addAll([
      for (var i = 0; i < 3; i++) [const OpResult(status: 'conflict')],
    ]);
    final outcome = await queue.send(finance, server);
    expect(server.calls, hasLength(3));
    final op = (await cache.readOps()).single;
    expect(op.status, OpStatus.rejected);
    expect(op.errorKey, 'conflict');
    expect(outcome.events.whereType<LinesRejected>().single.lineIds, [
      'line-t1',
    ]);
  });

  test('conflict without sending again (Classifica N movimenti): refused '
      'with conflict', () async {
    await queue.enqueue(
      line: await line('line-t1'),
      state: grocery,
      reapplyOnConflict: false,
    );
    server.scripted.add([const OpResult(status: 'conflict', version: 2)]);
    await queue.send(finance, server);
    expect(server.calls, hasLength(1));
    final op = (await cache.readOps()).single;
    expect(op.status, OpStatus.rejected);
    expect(op.errorKey, 'conflict');
  });

  test('not_found: the operation goes and the line leaves the cache', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    finance.lines.remove('line-t1');
    final outcome = await queue.send(finance, server);
    expect(await cache.readOps(), isEmpty);
    expect((await raw()).lines.map((line) => line.id), ['line-t2']);
    expect(outcome.events.whereType<LineGone>().single.lineId, 'line-t1');
  });

  test('an error: refused, and the line shows as the server sees it', () async {
    server.scripted.add([
      const OpResult(status: 'error', error: 'category_archived', version: 1),
    ]);
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    final outcome = await queue.send(finance, server);
    final op = (await cache.readOps()).single;
    expect(op.status, OpStatus.rejected);
    expect(op.errorKey, 'category_archived');
    expect(outcome.events.whereType<LinesRejected>(), hasLength(1));
    final snapshot = await shown();
    expect(
      snapshot.lines.firstWhere((line) => line.id == 'line-t1').kind,
      isNull,
    );
    expect(snapshot.unclassified, 2);

    // "Correggi": a new operation takes its place.
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    final ops = await cache.readOps();
    expect(ops.single.status, OpStatus.pending);
  });

  test('invalid_ops: every operation of the call is refused', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    await queue.enqueue(line: await line('line-t2'), state: grocery);
    server.error = const InvalidOpsException();
    await queue.send(finance, server);
    expect(
      [for (final op in await cache.readOps()) op.errorKey],
      ['invalid_ops', 'invalid_ops'],
    );
  });

  test('no network: it stays pending, and the next try goes', () async {
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    server.error = const SocketException('offline');
    expect((await queue.send(finance, server)).result, SendResult.failed);
    var op = (await cache.readOps()).single;
    expect(op.status, OpStatus.pending);
    expect(op.attempts, 1);
    expect((await shown()).unclassified, 1);

    server.error = null;
    expect((await queue.send(finance, server)).result, SendResult.answered);
    op = (await cache.readOps()).single;
    expect(op.status, OpStatus.sent);
  });

  test('more operations go in one call, in the order they were made', () async {
    await queue.enqueue(line: await line('line-t2'), state: grocery);
    now = now.add(const Duration(seconds: 1));
    await queue.enqueue(line: await line('line-t1'), state: grocery);
    await queue.send(finance, server);
    expect(
      [for (final op in server.calls.single) op['line_id']],
      ['line-t2', 'line-t1'],
    );
  });

  group('versions of the cache', () {
    late Directory dir;
    late File file;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('finance_versions');
      file = File('${dir.path}/finance_test');
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('a cache of version 1 is made again', () async {
      final old = FinanceCache(
        FinanceDatabase.withVersion(NativeDatabase(file), 1),
      );
      await old.update(finance, now);
      await old.close();

      final current = FinanceCache(FinanceDatabase(NativeDatabase(file)));
      addTearDown(current.close);
      expect(await current.read(), isNull);
      expect(await current.readOps(), isEmpty);
      await current.update(finance, now);
      expect((await current.read())!.lines, hasLength(2));
    });

    test('from version 2 a change of version keeps the operations '
        'waiting', () async {
      final current = FinanceCache(FinanceDatabase(NativeDatabase(file)));
      await current.update(finance, now);
      final first = (await current.read())!.lines.first;
      await ClassificationQueue(
        cache: current,
        now: () => now,
        newId: () => 'op-kept',
      ).enqueue(line: first, state: grocery);
      await current.close();

      final next = FinanceCache(
        FinanceDatabase.withVersion(
          NativeDatabase(file),
          financeCacheVersion + 1,
        ),
      );
      addTearDown(next.close);
      expect(await next.read(), isNull);
      expect((await next.readOps()).single.id, 'op-kept');
    });

    test('a cache of version 2 becomes the current version and keeps the '
        'operations waiting', () async {
      expect(financeCacheVersion, 10);
      final old = FinanceCache(
        FinanceDatabase.withVersion(NativeDatabase(file), 2),
      );
      await old.update(finance, now);
      final first = (await old.read())!.lines.first;
      await ClassificationQueue(
        cache: old,
        now: () => now,
        newId: () => 'op-v2',
      ).enqueue(line: first, state: grocery);
      await old.close();

      final current = FinanceCache(FinanceDatabase(NativeDatabase(file)));
      addTearDown(current.close);
      expect(await current.read(), isNull);
      expect((await current.readOps()).single.id, 'op-v2');
      await current.update(finance, now);
      expect((await current.read())!.lines, hasLength(2));
    });

    test('"Esci" erases the operations too', () async {
      await queue.enqueue(line: await line('line-t1'), state: grocery);
      await cache.clear();
      expect(await cache.readOps(), isEmpty);
    });
  });
}
