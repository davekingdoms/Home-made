import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/cash_count_sheet.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';

import 'helpers/finance_fakes.dart';

/// Invented cash and manual accounts of Anna.
const cashId = 'account-cash';
const savingsBoxId = 'account-box';

List<CachedAccount> accountsWithCash() => [
  ...ownAccounts(),
  const CachedAccount(
    id: cashId,
    kind: 'cash',
    displayName: 'Contanti',
    archived: false,
  ),
  const CachedAccount(
    id: savingsBoxId,
    kind: 'manual',
    displayName: 'Salvadanaio',
    archived: false,
  ),
];

/// An invented expense of 12,50 € on the cash.
ManualMovement expense({
  String id = 'mov-1',
  String? paidBy,
  String? accountId = cashId,
  ShareChoice shares = const PayerOnlyShares(),
}) => ManualMovement(
  id: id,
  kind: MovementKind.expense,
  cents: 1250,
  date: '2031-12-05',
  accountId: accountId,
  paidBy: paidBy,
  categoryId: groceryId,
  shares: shares,
  counterparty: 'Bar Esempio',
);

/// The queue of the new movements (`docs/spec/inserimento.md`, "Movimenti
/// non inviati"), on drift in memory. Invented movements only.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final now = DateTime.utc(2031, 12, 6, 9, 40);
  late FakeFinanceRemote finance;
  late FakeClassificationRemote server;
  late FinanceCache cache;
  late ClassificationQueue queue;
  var ids = 0;

  setUp(() async {
    ids = 0;
    finance = FakeFinanceRemote(unclassified: 0, accounts: accountsWithCash());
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

  Future<FinanceSnapshot> shown() async =>
      applyOps(await raw(), await cache.readOps());

  group('ManualMovement', () {
    test('an expense carries its line, a transfer only its accounts', () {
      final json = expense().toJson();
      expect(json['kind'], 'expense');
      expect(json['amount_cents'], 1250);
      expect(json['shares'], {'mode': 'payer_only'});
      expect(json['tag_ids'], isEmpty);
      expect(ManualMovement.fromJson(json), expense());

      final transfer = ManualMovement(
        id: 'mov-2',
        kind: MovementKind.transfer,
        cents: 5000,
        date: '2031-12-05',
        accountId: bankId,
        toAccountId: cashId,
        pairId: 'mov-3',
      ).toJson();
      expect(transfer.keys, {
        'id',
        'kind',
        'amount_cents',
        'movement_date',
        'account_id',
        'to_account_id',
        'pair_id',
      });
    });

    test('an unknown kind of the route is an expense', () {
      expect(MovementKind.of('cash-expense'), MovementKind.expense);
      expect(MovementKind.of('income'), MovementKind.income);
    });
  });

  group('on screen before the sending', () {
    test('an expense shows in Tutti with "Da inviare", out of Da '
        'classificare and of the total', () async {
      await queue.enqueueMovement(expense());
      final snapshot = await shown();
      expect(snapshot.queued, {'mov-1'});
      expect(snapshot.transactions['mov-1']!.accountId, cashId);
      final marks = lineMarks(await cache.readOps());
      final row = allItems(
        snapshot,
        marks: marks,
      ).singleWhere((item) => item.transactionId == 'mov-1');
      expect(row.amount, const Money(-1250).format());
      expect(row.tags.map((tag) => tag.label), contains(unsentLabel));
      expect(inboxItems(snapshot), isEmpty);
      expect(snapshot.unclassified, 0);
    });

    test('paid by another member: no account, and shown to who entered '
        'it', () async {
      await queue.enqueueMovement(expense(paidBy: brunoId, accountId: null));
      final snapshot = await shown();
      final transaction = snapshot.transactions['mov-1']!;
      expect(transaction.accountId, isNull);
      expect(transaction.paidByMemberId, brunoId);
      expect(transaction.enteredByMemberId, annaId);
      // "Mia" of Bruno: only Bruno has a share, Anna sees it anyway.
      expect(snapshot.shares['mov-1']!.single.memberId, brunoId);
      final row = allItems(snapshot)
          .singleWhere((item) => item.transactionId == 'mov-1');
      expect(row.subtitle, 'Alimentari · Pagata da Bruno');
    });

    test('a transfer between the cash and a manual account has two sides, '
        'a withdrawal from the bank only the side of the cash', () async {
      await queue.enqueueMovement(
        ManualMovement(
          id: 'mov-1',
          kind: MovementKind.transfer,
          cents: 5000,
          date: '2031-12-05',
          accountId: cashId,
          toAccountId: savingsBoxId,
          pairId: 'mov-2',
        ),
      );
      await queue.enqueueMovement(
        ManualMovement(
          id: 'mov-3',
          kind: MovementKind.transfer,
          cents: 2000,
          date: '2031-12-05',
          accountId: bankId,
          toAccountId: cashId,
          pairId: 'mov-4',
        ),
      );
      final snapshot = await shown();
      expect(snapshot.transactions['mov-1']!.amountCents, -5000);
      expect(snapshot.transactions['mov-2']!.amountCents, 5000);
      expect(snapshot.transactions['mov-2']!.accountId, savingsBoxId);
      // The bank side arrives from the bank.
      expect(snapshot.transactions['mov-3']!.accountId, cashId);
      expect(snapshot.transactions['mov-3']!.amountCents, 2000);
      expect(snapshot.transactions.containsKey('mov-4'), isFalse);
    });
  });

  group('sending', () {
    test('saved: sent with its id, then gone when the cache has it', () async {
      await queue.enqueueMovement(expense());
      final outcome = await queue.send(finance, server);
      expect(outcome.result, SendResult.answered);
      expect(server.movementCalls.single['id'], 'mov-1');
      expect((await cache.readOps()).single.status, OpStatus.sent);

      await cache.update(finance, now);
      await queue.settle(await raw());
      expect(await cache.readOps(), isEmpty);
      final snapshot = await shown();
      expect(snapshot.queued, isEmpty);
      expect(snapshot.transactions['mov-1']!.source, 'manual');
    });

    test('a sent movement the update does not bring goes too', () async {
      await queue.enqueueMovement(expense());
      server.movementAnswers.add(const OpResult(status: 'ok', version: 1));
      await queue.send(finance, server);
      final op = (await cache.readOps()).single;
      await queue.settle(await raw());
      expect(await cache.readOps(), hasLength(1));
      await queue.settle(await raw(), readAfter: {op.id});
      expect(await cache.readOps(), isEmpty);
    });

    test('refused: "Non inviato" with the reason, and an event', () async {
      await queue.enqueueMovement(expense());
      server.movementAnswers.add(
        const OpResult(status: 'error', error: 'movement_before_start_date'),
      );
      final outcome = await queue.send(finance, server);
      expect(
        outcome.events.single,
        isA<MovementsRejected>().having((e) => e.ids, 'ids', ['mov-1']),
      );
      final op = (await cache.readOps()).single;
      expect(op.status, OpStatus.rejected);
      expect(lineMarks([op]), {'mov-1': LineMark.notSent});
      expect(
        notSentText(op.errorKey),
        'Non inviato: la data è prima del tuo inizio.',
      );
      // Still shown, with its label.
      expect((await shown()).queued, {'mov-1'});

      // "Correggi": the same movement again, from scratch.
      await queue.enqueueMovement(expense());
      final again = (await cache.readOps()).single;
      expect(again.id, op.id);
      expect(again.status, OpStatus.pending);
      expect(again.errorKey, isNull);
    });

    test('without the network it stays pending, and nothing after it '
        'leaves', () async {
      await queue.enqueueMovement(expense());
      await queue.enqueueMovement(expense(id: 'mov-2'));
      server.error = const SocketException('offline');
      final outcome = await queue.send(finance, server);
      expect(outcome.result, SendResult.failed);
      expect(server.movementCalls, hasLength(1));
      final ops = await cache.readOps();
      expect(ops.map((op) => op.status), everyElement(OpStatus.pending));
      expect(ops.first.attempts, 1);

      server.error = null;
      await queue.send(finance, server);
      expect(server.movementCalls, hasLength(3));
    });

    test('"Elimina" takes a movement not sent out of the queue', () async {
      await queue.enqueueMovement(expense());
      expect(await queue.removeMovement('mov-1'), isTrue);
      expect(await cache.readOps(), isEmpty);
      expect((await shown()).queued, isEmpty);
    });

    test('a held movement waits for its release', () async {
      await queue.enqueueMovement(expense(), hold: const Duration(seconds: 10));
      expect(await queue.hasReady(), isFalse);
      await queue.release((await cache.readOps()).single.id);
      expect(await queue.hasReady(), isTrue);
    });
  });

  group('H3', () {
    test('the first count sets the opening balance', () {
      final count = firstCount(counted: 5000, movements: -2000);
      expect(count.opening, 7000);
      expect(count.rest, 0);
    });

    test('a negative opening balance is 0 and the rest a difference', () {
      final count = firstCount(counted: 3000, movements: 5000);
      expect(count.opening, 0);
      expect(count.rest, -2000);
      expect(
        restNote(count.rest),
        'Il resto diventa una differenza di cassa di '
        '${const Money(-2000).format()}.',
      );
    });
  });
}
