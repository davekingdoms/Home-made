import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/household/household_dates.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';

/// The time of the device of the updates.
final _now = DateTime(2031, 12, 6, 9, 40);

/// The cache of the next version of its shape.
class _NextVersion extends FinanceDatabase {
  new(super.e);

  @override
  int get schemaVersion => financeCacheVersion + 1;
}

void main() {
  // The controller follows the app to the foreground.
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late FakeFinanceRemote remote;
  late FinanceDatabase db;
  late FinanceCache cache;

  setUp(() {
    remote = FakeFinanceRemote();
    db = FinanceDatabase(NativeDatabase.memory());
    cache = FinanceCache(db);
  });

  tearDown(() => cache.close());

  Future<FinanceSnapshot> update() async {
    await cache.update(remote, _now);
    return (await cache.read())!;
  }

  test('is empty before the first update', () async {
    expect(await cache.read(), isNull);
    expect(await cache.unclassified(), isNull);
  });

  test('keeps the names, the times and the notes', () async {
    remote
      ..addMovement(
        transactionOf(
          't1',
          cents: -100,
          date: '2031-12-05',
          time: '14:05',
          customName: 'Colazione',
        ),
        lineId: 'l1',
      )
      ..lineNotes['l1'] = 'Con gli amici'
      ..lineNotes['hidden'] = 'Di una riga che non si vede';
    final first = await update();
    expect(first.transactions['t1']!.movementTime, '14:05');
    expect(first.lines.single.shownName, 'Colazione');
    expect(first.lineNotes, {'l1': 'Con gli amici'});

    remote.lineNotes.clear();
    expect((await update()).lineNotes, isEmpty);
  });

  test(
    'keeps the people, the advances and their refunds, read whole',
    () async {
      remote
        ..contacts.add(
          const CachedContact(id: 'marta', name: 'Marta', archived: false),
        )
        ..advances.add(
          const CachedAdvance(
            id: 'a1',
            lineId: 'l1',
            contactId: 'marta',
            contactName: 'Marta',
            expectedCents: 8000,
            writtenOff: false,
            version: 2,
          ),
        )
        ..repayments.add(
          const CachedRepayment(
            advanceId: 'a1',
            lineId: 'l2',
            amountCents: 500,
          ),
        );
      final first = await update();
      expect(first.contacts['marta']!.name, 'Marta');
      expect(first.advances['l1']!.expectedCents, 8000);
      expect(first.repayments.single.amountCents, 500);

      // A refund undone and an advance taken away leave at the next update.
      remote
        ..advances.clear()
        ..repayments.clear();
      final next = await update();
      expect(next.advances, isEmpty);
      expect(next.repayments, isEmpty);
    },
  );

  test('a movement deleted leaves with its lines', () async {
    remote
      ..addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'))
      ..addMovement(transactionOf('t2', cents: -2000, date: '2031-12-02'));
    final before = (await update()).lines;
    final gone = before.first;
    final transaction = remote.transactions[gone.transactionId]!;
    remote.transactions[transaction.id] = transaction.copyWith(
      deletedAt: Value(serverTime(90)),
      updatedAt: serverTime(90),
    );
    final after = await update();
    expect(after.transactions.containsKey(transaction.id), isFalse);
    expect([for (final line in after.lines) line.id], isNot(contains(gone.id)));
    expect(after.lines, hasLength(before.length - 1));
  });

  test('keeps the debts to the people, what was given back and the '
      'settlements, read whole', () async {
    remote
      ..debts.add(
        const CachedDebt(
          id: 'd1',
          transactionId: 't1',
          contactId: 'marta',
          version: 2,
        ),
      )
      ..debtRepayments.add(
        const CachedDebtRepayment(debtId: 'd1', lineId: 'l2', amountCents: 500),
      )
      ..personSettlements.add(
        CachedPersonSettlement(
          id: 's1',
          contactId: 'marta',
          createdAt: serverTime(0),
        ),
      )
      ..personSettlementLines.add(
        const CachedPersonSettlementLine(lineId: 'l3', settlementId: 's1'),
      )
      ..offsets.add(
        const CachedOffset(
          refundTransactionId: 't3',
          repaymentTransactionId: 't4',
          settlementId: 's1',
        ),
      );
    final first = await update();
    expect(first.debts['t1']!.contactId, 'marta');
    expect(first.debtRepayments.single.amountCents, 500);
    expect(first.personSettlements['s1']!.contactId, 'marta');
    expect(first.settlementOfLine, {'l3': 's1'});
    expect(first.offsets.single.settlementId, 's1');

    // Undone, they leave at the next update.
    remote
      ..debts.clear()
      ..debtRepayments.clear()
      ..personSettlements.clear()
      ..personSettlementLines.clear()
      ..offsets.clear();
    final next = await update();
    expect(next.debts, isEmpty);
    expect(next.debtRepayments, isEmpty);
    expect(next.personSettlements, isEmpty);
    expect(next.settlementOfLine, isEmpty);
    expect(next.offsets, isEmpty);
  });

  test('keeps the versions, the weights of the plans, the funding account '
      'and the email of the PayPal accounts', () async {
    remote
      ..accounts = [
        ...ownAccounts().where((account) => account.kind != 'paypal'),
        const CachedAccount(
          id: paypalId,
          kind: 'paypal',
          displayName: 'PayPal',
          archived: false,
          fundingAccountId: bankId,
          identifier: 'anna@example.com',
        ),
      ]
      ..plans = [
        planOf(
          'plan-1',
          merchant: 'Abbigliamento Esempio',
          totalCents: 9999,
          count: 3,
          purchaseDate: '2031-03-10',
          version: 4,
        ),
      ]
      ..planShares = [
        const CachedPlanShare(planId: 'plan-1', memberId: annaId, weight: '1'),
        const CachedPlanShare(planId: 'plan-1', memberId: brunoId, weight: '2'),
      ]
      ..transfers['tr-1'] = transferOf(
        'tr-1',
        from: bankId,
        to: paypalId,
        version: 3,
      )
      ..addMovement(
        transactionOf('t1', cents: -1000, date: '2031-12-01', version: 2),
      );
    final snapshot = await update();
    expect(snapshot.transactions['t1']!.version, 2);
    expect(snapshot.transfers['tr-1']!.version, 3);
    expect(snapshot.plans['plan-1']!.version, 4);
    expect(snapshot.planShares['plan-1'], {annaId: '1', brunoId: '2'});
    expect(snapshot.accounts[paypalId]!.fundingAccountId, bankId);
    expect(snapshot.accounts[paypalId]!.identifier, 'anna@example.com');
    expect(snapshot.accounts[bankId]!.identifier, isNull);
  });

  test('reads everything the first time, then only the changes', () async {
    remote.addMovement(
      transactionOf(
        't1',
        cents: -8240,
        date: '2031-12-05',
        counterparty: 'Alimentari Uno',
        minute: 10,
      ),
    );
    var snapshot = await update();
    expect(remote.lineReads, [null]);
    expect(snapshot.lines.map((line) => line.id), ['line-t1']);
    expect(snapshot.memberId, annaId);
    expect(snapshot.memberStartDate, startDate);
    expect(snapshot.unclassified, 8);
    expect(snapshot.refreshedAt, _now);

    // Changes from the last time seen, minus the margin.
    remote.addMovement(
      transactionOf('t2', cents: -2399, date: '2031-12-06', minute: 30),
    );
    snapshot = await update();
    expect(
      remote.lineReads.last,
      DateTime.parse(serverTime(10))
          .subtract(FinanceCache.changeMargin)
          .toIso8601String(),
    );
    expect(snapshot.lines.map((line) => line.id).toSet(), {
      'line-t1',
      'line-t2',
    });
    expect(snapshot.transactions.keys.toSet(), {'t1', 't2'});
  });

  test('a line no longer visible leaves, with its shares', () async {
    remote
      ..addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'))
      ..addMovement(transactionOf('t2', cents: -2000, date: '2031-12-02'));
    await update();

    // Its share taken away by another member: it does not come back with
    // the changes, it is only missing from the visible ids.
    remote.lines.remove('line-t2');
    remote.shares.removeWhere((share) => share.lineId == 'line-t2');
    final snapshot = await update();
    expect(snapshot.lines.map((line) => line.id), ['line-t1']);
    expect(snapshot.shares.keys, ['line-t1']);
    expect(snapshot.transactions.keys, ['t1']);
  });

  test('a deleted line leaves', () async {
    remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
    await update();

    remote.lines['line-t1'] = lineOf(
      'line-t1',
      transactionId: 't1',
      cents: -1000,
      date: '2031-12-01',
      minute: 50,
      deletedAt: serverTime(50),
    );
    final snapshot = await update();
    expect(snapshot.lines, isEmpty);
  });

  test('a line that becomes visible without changing is read by id', () async {
    remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
    await update();

    // A line of Bruno, older than the last change seen, now with a share of
    // Anna: the share does not touch the line.
    remote.lines['line-b'] = lineOf(
      'line-b',
      transactionId: 'tb',
      cents: -9600,
      date: '2031-12-01',
      paidBy: brunoId,
      kind: 'expense',
      categoryId: groceryId,
      minute: -60,
    );
    remote.shares.addAll([
      shareOf('line-b', brunoId, -4800),
      shareOf('line-b', annaId, -4800),
    ]);
    final snapshot = await update();
    expect(remote.idReads, ['line-b']);
    expect(snapshot.lines.map((line) => line.id).toSet(), {
      'line-t1',
      'line-b',
    });
    expect(snapshot.shares['line-b'], hasLength(2));
  });

  test('the shares are read whole: they change without the line', () async {
    remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
    await update();

    remote.shares
      ..clear()
      ..addAll([
        shareOf('line-t1', annaId, -500),
        shareOf('line-t1', brunoId, -500),
      ]);
    final snapshot = await update();
    expect(snapshot.shares['line-t1']!.map((share) => share.amountCents), [
      -500,
      -500,
    ]);
  });

  test(
    'the plans, accounts and members are replaced at every update',
    () async {
      remote.plans = [
        planOf(
          'p1',
          merchant: 'Abbigliamento Esempio',
          totalCents: 9999,
          count: 3,
          purchaseDate: '2031-10-18',
        ),
      ];
      expect((await update()).plans.keys, ['p1']);

      // Deleted on the server: the policies no longer give it.
      remote.plans = [];
      expect((await update()).plans, isEmpty);
    },
  );

  test(
    'another member, or another start date, reads everything again',
    () async {
      remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
      await update();

      remote.members = [
        member(annaId, 'Anna', start: '2031-12-01'),
        member(brunoId, 'Bruno'),
      ];
      await update();
      expect(remote.lineReads.last, isNull);
    },
  );

  test('a failed update leaves the cache as it was', () async {
    remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
    await update();

    remote
      ..addMovement(transactionOf('t2', cents: -2000, date: '2031-12-02'))
      ..error = offline;
    await expectLater(cache.update(remote, _now), throwsA(offline));
    expect((await cache.read())!.lines.map((line) => line.id), ['line-t1']);
  });

  test('keeps the snapshot of the hub and the number to classify', () async {
    await cache.saveHub('{"x":1}');
    await cache.saveUnclassified(3);
    expect(await cache.readHub(), '{"x":1}');
    expect(await cache.unclassified(), 3);

    // The first update keeps the snapshot.
    await update();
    expect(await cache.readHub(), '{"x":1}');
    expect(await cache.unclassified(), 8);
  });

  test('another version of the shape makes the cache again', () async {
    final dir = Directory.systemTemp.createTempSync('finance_cache');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/finance.sqlite');

    final old = FinanceCache(FinanceDatabase(NativeDatabase(file)));
    remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
    await old.update(remote, _now);
    await old.saveHub('{}');
    await old.close();

    final next = FinanceCache(_NextVersion(NativeDatabase(file)));
    addTearDown(next.close);
    expect(await next.read(), isNull);
    expect(await next.readHub(), isNull);
    await next.update(remote, _now);
    expect((await next.read())!.lines, hasLength(1));
  });

  test('a line back to classify loses its kind and category', () async {
    remote.addMovement(
      transactionOf('t1', cents: -8240, date: '2031-12-05', minute: 10),
      kind: 'transfer',
      categoryId: groceryId,
    );
    await update();
    remote.lines['line-t1'] = remote.lines['line-t1']!.copyWith(
      kind: const Value(null),
      categoryId: const Value(null),
      updatedAt: serverTime(40),
    );
    final line = (await update()).lines.single;
    expect(line.kind, isNull);
    expect(line.categoryId, isNull);
  });

  group('controller', () {
    late Directory dir;
    late FakeAuthRepository auth;
    late ProviderContainer container;
    final opened = <FinanceDatabase>[];

    FinanceDatabase open(String userId) {
      final db = FinanceDatabase(
        NativeDatabase(File('${dir.path}/finance_$userId')),
      );
      opened.add(db);
      return db;
    }

    setUp(() {
      dir = Directory.systemTemp.createTempSync('finance_controller');
      auth = FakeAuthRepository();
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          financeRemoteProvider.overrideWithValue(remote),
          classificationRemoteProvider.overrideWithValue(
            FakeClassificationRemote(remote),
          ),
          financeDatabaseOpenerProvider.overrideWithValue(open),
          wallClockProvider.overrideWithValue(() => _now),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      // The files go once every database is closed.
      for (final db in opened) {
        await db.close();
      }
      opened.clear();
      dir.deleteSync(recursive: true);
    });

    test('updates one at a time and says how fresh the data is', () async {
      remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
      final controller = container.read(financeControllerProvider.notifier);
      expect(
        container.read(financeControllerProvider).freshness,
        FinanceFreshness.loading,
      );

      await Future.wait([controller.refresh(), controller.refresh()]);
      expect(remote.updates, 1);
      final state = container.read(financeControllerProvider);
      expect(state.freshness, FinanceFreshness.fresh);
      expect(state.unclassified, 8);
      expect(state.snapshot!.lines, hasLength(1));

      remote.error = offline;
      await controller.refresh();
      expect(
        container.read(financeControllerProvider).freshness,
        FinanceFreshness.offline,
      );
      expect(container.read(financeControllerProvider).snapshot, isNotNull);

      remote.error = serverError;
      await controller.refresh();
      expect(
        container.read(financeControllerProvider).freshness,
        FinanceFreshness.notUpdated,
      );
    });

    test('without data, a failure is an error', () async {
      remote.error = offline;
      await container.read(financeControllerProvider.notifier).refresh();
      final state = container.read(financeControllerProvider);
      expect(state.freshness, FinanceFreshness.failed);
      expect(state.snapshot, isNull);
    });

    test('erases the cache of the account', () async {
      remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
      final controller = container.read(financeControllerProvider.notifier);
      await controller.refresh();
      await controller.saveHub('{}', unclassified: 8);

      await controller.erase(anna.id);
      expect(container.read(financeControllerProvider).snapshot, isNull);
      final reopened = FinanceCache(open(anna.id));
      expect(await reopened.read(), isNull);
      expect(await reopened.readHub(), isNull);
    });

    test('opens the cache of each account by its id', () async {
      remote.addMovement(transactionOf('t1', cents: -1000, date: '2031-12-01'));
      await container.read(financeControllerProvider.notifier).refresh();
      expect(File('${dir.path}/finance_${anna.id}').existsSync(), isTrue);
    });
  });
}
