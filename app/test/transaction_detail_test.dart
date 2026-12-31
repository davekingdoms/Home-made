import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/amount_input.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The time of the device: the movements are of the days before.
final _now = DateTime(2031, 12, 6, 9, 40);

/// Two movements to classify of Anna and one classified, all invented.
FakeFinanceRemote _finances() => FakeFinanceRemote(unclassified: 2)
  ..addMovement(
    transactionOf(
      't1',
      cents: -8240,
      date: '2031-12-05',
      counterparty: 'Alimentari Uno',
      description: 'PAGAMENTO POS ALIMENTARI UNO',
      minute: 3,
    ),
  )
  ..addMovement(
    transactionOf(
      't2',
      cents: -2399,
      date: '2031-12-04',
      counterparty: 'Spesa Esempio',
      minute: 2,
    ),
  )
  ..addMovement(
    transactionOf(
      't3',
      cents: -1450,
      date: '2031-12-03',
      counterparty: 'Farmacia Comunale',
      minute: 1,
    ),
    kind: 'expense',
    categoryId: groceryId,
  );

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

/// Chooses Cibo › Alimentari in E2.
Future<void> _chooseGrocery(WidgetTester tester) async {
  await _tap(tester, 'Categoria');
  await _tap(tester, 'Cibo');
  await _tap(tester, 'Alimentari');
}

/// The snackbar goes after its time: its operation leaves.
Future<void> _snackbarGoes(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 11));
  await tester.pumpAndSettle();
}

void main() {
  usePhoneWindow();

  testWidgets('from Da classificare: the counter, "Classifica" after the '
      'category, the next one, and the sending after the snackbar', (
    tester,
  ) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    final router = await pumpApp(
      tester,
      location: transactionsPath,
      now: _now,
      finance: finance,
      classification: server,
    );
    await _tap(tester, 'Alimentari Uno');
    expect(router.location, '$transactionsPath/t1');
    expect(find.text('1 di 2'), findsOneWidget);
    expect(find.text('Da classificare'), findsOneWidget);
    final classify = find.widgetWithText(FilledButton, 'Classifica');
    expect(tester.widget<FilledButton>(classify).onPressed, isNull);

    await _chooseGrocery(tester);
    expect(find.text('Cibo › Alimentari'), findsOneWidget);
    expect(tester.widget<FilledButton>(classify).onPressed, isNotNull);
    await tester.tap(classify);
    await tester.pumpAndSettle();

    // The next one, and the snackbar: nothing leaves while it shows.
    expect(router.location, '$transactionsPath/t2');
    expect(find.text('1 di 1'), findsOneWidget);
    expect(find.text('Classificato'), findsOneWidget);
    expect(server.calls, isEmpty);

    await _snackbarGoes(tester);
    expect(find.text('Classificato'), findsNothing);
    expect(server.calls, hasLength(1));
    expect(server.calls.single.single['line_id'], 'line-t1');
    expect(server.calls.single.single['category_id'], groceryId);
  });

  testWidgets('"Annulla" puts the movement back to classify, and nothing '
      'leaves', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    final router = await pumpApp(
      tester,
      location: transactionsPath,
      now: _now,
      finance: finance,
      classification: server,
    );
    await _tap(tester, 'Alimentari Uno');
    await _chooseGrocery(tester);
    await _tap(tester, 'Classifica');
    await _tap(tester, 'Annulla');
    await _snackbarGoes(tester);
    expect(server.calls, isEmpty);
    // E1 stays where it is.
    expect(router.location, '$transactionsPath/t2');
    router.go(transactionsPath);
    await tester.pumpAndSettle();
    expect(find.text('Alimentari Uno'), findsOneWidget);
  });

  testWidgets('a movement classified: a switch saves at once', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: '$transactionsPath/t3',
      now: _now,
      finance: finance,
      classification: server,
    );
    expect(find.widgetWithText(FilledButton, 'Classifica'), findsNothing);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(server.calls, hasLength(1));
    expect(server.calls.single.single['deductible_730'], isTrue);
    expect(finance.lines['line-t3']!.deductible730, isTrue);
  });

  group('a classified movement whose new kind needs a category', () {
    // A refund without an advance ("Spesa prima dell'inizio").
    FakeFinanceRemote refund() {
      final finance = _finances()
        ..addMovement(
          transactionOf(
            't4',
            cents: 1500,
            date: '2031-12-02',
            counterparty: 'Negozio di prova',
          ),
          kind: 'refund',
        );
      finance.lines['line-t4'] = finance.lines['line-t4']!.copyWith(
        excludedFromBudget: true,
      );
      return finance;
    }

    Future<FakeClassificationRemote> open(
      WidgetTester tester,
      FakeFinanceRemote finance, {
      String id = 't4',
    }) async {
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '$transactionsPath/$id',
        now: _now,
        finance: finance,
        classification: server,
      );
      return server;
    }

    testWidgets('E2 opens after E5 and the two are saved together', (
      tester,
    ) async {
      final finance = refund();
      final server = await open(tester, finance);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Reso di un negozio');
      expect(server.calls, isEmpty);

      await _tap(tester, 'Cibo');
      await _tap(tester, 'Alimentari');
      final op = server.calls.single.single;
      expect(op['kind'], 'expense');
      expect(op['category_id'], groceryId);
      expect(op['excluded_from_budget'], isFalse);
      expect(find.textContaining('Non salvato'), findsNothing);
      expect(find.text('Spesa (reso o storno)'), findsOneWidget);
      expect(find.text('Cibo › Alimentari'), findsOneWidget);
    });

    testWidgets('an income takes a category of the incomes', (tester) async {
      final server = await open(tester, refund());
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Entrata');
      expect(find.text('Cibo'), findsNothing);
      await _tap(tester, 'Stipendio');
      final op = server.calls.single.single;
      expect((op['kind'], op['category_id']), ('income', salaryId));
    });

    testWidgets('"Mi hanno rimborsato": an income of Rimborsi, at once', (
      tester,
    ) async {
      final finance = refund();
      finance.categories = [
        ...finance.categories,
        categoryOf('refunds', 'Rimborsi', kind: 'income'),
      ];
      final server = await open(tester, finance);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Mi hanno rimborsato');
      final op = server.calls.single.single;
      expect((op['kind'], op['category_id']), ('income', 'refunds'));
      expect(op['excluded_from_budget'], isFalse);
      expect(find.text('Entrata'), findsOneWidget);
      expect(find.text('Rimborsi'), findsOneWidget);
    });

    testWidgets('"Reso di un negozio" puts back in the budget a return left '
        'out by hand', (tester) async {
      final finance = refund();
      finance.lines['line-t4'] = finance.lines['line-t4']!.copyWith(
        kind: const Value('expense'),
        categoryId: const Value(groceryId),
      );
      final server = await open(tester, finance);
      Future<void> choose() async {
        await _tap(tester, 'Tipo');
        await _tap(tester, 'Rimborso');
        await _tap(tester, 'Reso di un negozio');
      }

      await choose();
      final op = server.calls.single.single;
      expect((op['kind'], op['category_id']), ('expense', groceryId));
      expect(op['excluded_from_budget'], isFalse);

      // Again: nothing to save.
      await choose();
      expect(server.calls, hasLength(1));
    });

    testWidgets('"Mi hanno rimborsato" without Rimborsi: E2 asks', (
      tester,
    ) async {
      final server = await open(tester, refund());
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Mi hanno rimborsato');
      expect(server.calls, isEmpty);
      await _tap(tester, 'Stipendio');
      final op = server.calls.single.single;
      expect((op['kind'], op['category_id']), ('income', salaryId));
    });

    testWidgets('E2 closed without a choice: nothing changes', (tester) async {
      final server = await open(tester, refund());
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Reso di un negozio');
      await systemBack(tester);
      expect(server.calls, isEmpty);
      expect(find.text('Rimborso'), findsOneWidget);
      expect(find.text('Categoria'), findsNothing);
      expect(find.textContaining('Non salvato'), findsNothing);
    });

    testWidgets('a kind without a category is saved at once', (tester) async {
      final server = await open(tester, refund());
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Risparmio');
      expect(server.calls.single.single['kind'], 'saving');
    });

    testWidgets('"Correggi" of one refused without a category: the category '
        'shows, and choosing it saves', (tester) async {
      final finance = refund();
      final server = await open(tester, finance);
      // As a version of the app before this one left it.
      server.scripted.add([
        const OpResult(status: 'error', error: 'category_required', version: 1),
      ]);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TransactionDetailScreen)),
      );
      await container
          .read(financeControllerProvider.notifier)
          .classify(
            'line-t4',
            LineState(kind: 'expense', shares: const PayerOnlyShares()),
          );
      await tester.pumpAndSettle();
      expect(find.text('Non salvato: «manca la categoria»'), findsOneWidget);
      expect(find.text('Categoria'), findsNothing);

      await _tap(tester, 'Correggi');
      expect(find.text('Da scegliere'), findsOneWidget);
      // Another choice waits for the category.
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(server.calls, hasLength(1));

      await _chooseGrocery(tester);
      expect(server.calls, hasLength(2));
      final op = server.calls.last.single;
      expect((op['kind'], op['category_id']), ('expense', groceryId));
      expect(op['deductible_730'], isNull);
      expect(find.textContaining('Non salvato'), findsNothing);
    });
  });

  testWidgets('who is only involved sees the own line, paid by Bruno, and '
      'the kinds of the payer off', (tester) async {
    final finance = _finances();
    finance.lines['lb'] = lineOf(
      'lb',
      transactionId: 'tb',
      cents: -4800,
      date: '2031-12-02',
      kind: 'expense',
      categoryId: groceryId,
      counterparty: 'Mercato del Borgo',
      paidBy: brunoId,
    );
    finance.shares.addAll([
      shareOf('lb', brunoId, -2400),
      shareOf('lb', annaId, -2400),
    ]);
    await pumpApp(
      tester,
      location: '$transactionsPath/tb',
      now: _now,
      finance: finance,
    );
    expect(find.text('La tua riga'), findsOneWidget);
    expect(find.text('Pagata da Bruno'), findsOneWidget);
    expect(find.text('Descrizione della banca'), findsNothing);
    expect(
      find.text(const Money(-4800).format(sign: MoneySign.always)),
      findsOneWidget,
    );

    await _tap(tester, 'Tipo');
    expect(find.text('Solo chi ha pagato'), findsNWidgets(4));
    expect(find.text('Non ancora disponibile'), findsNothing);
    expect(
      find.text('Pagato per una persona esterna, che ti rimborserà'),
      findsOneWidget,
    );
  });

  testWidgets('a change refused: "Non salvato", then "Scarta"', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance)
      ..scripted.add([
        const OpResult(status: 'error', error: 'category_archived', version: 1),
      ]);
    await pumpApp(
      tester,
      location: '$transactionsPath/t3',
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(
      find.text('Non salvato: «la categoria è stata archiviata»'),
      findsOneWidget,
    );
    // The line shows as the server sees it.
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);

    await _tap(tester, 'Scarta');
    expect(find.textContaining('Non salvato'), findsNothing);
  });

  testWidgets('without network: "Da inviare", then it leaves when the '
      'network is back', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance)
      ..error = const SocketException('offline');
    final router = await pumpApp(
      tester,
      location: '$transactionsPath/t3',
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text('Da inviare'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    router.go(transactionsPath);
    await tester.pumpAndSettle();
    await _tap(tester, 'Tutti');
    expect(find.text('Da inviare'), findsOneWidget);

    server.error = null;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Da inviare'), findsNothing);
    expect(server.calls.length, greaterThanOrEqualTo(2));
  });

  testWidgets('who is only involved takes away the own share: the red '
      'confirmation, then back to the list', (tester) async {
    final finance = _finances();
    finance.lines['lb'] = lineOf(
      'lb',
      transactionId: 'tb',
      cents: -4800,
      date: '2031-12-02',
      kind: 'expense',
      categoryId: groceryId,
      counterparty: 'Mercato del Borgo',
      paidBy: brunoId,
    );
    finance.shares.addAll([
      shareOf('lb', brunoId, -2400),
      shareOf('lb', annaId, -2400),
    ]);
    final server = FakeClassificationRemote(finance);
    final router = await pumpApp(
      tester,
      location: '$transactionsPath/tb',
      now: _now,
      finance: finance,
      classification: server,
    );
    await _tap(tester, 'Ripartizione');
    // No "Mia" for who did not pay.
    expect(find.text('Mia'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Includi te nella ripartizione'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Conferma');
    expect(find.byType(DangerDialog), findsOneWidget);
    expect(find.text('Non vedrai più questa spesa'), findsOneWidget);
    await _tap(tester, 'Togli la mia quota');
    expect(router.location, transactionsPath);
    expect(server.calls.single.single['shares'], {
      'mode': 'custom',
      'weights': [
        {'member_id': brunoId, 'weight': 4800},
      ],
    });
  });

  testWidgets('a movement no longer there: "Movimento eliminato" and back', (
    tester,
  ) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    final router = await pumpApp(
      tester,
      location: '$transactionsPath/t3',
      now: _now,
      finance: finance,
      classification: server,
    );
    finance.lines.remove('line-t3');
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text('Movimento eliminato'), findsOneWidget);
    expect(router.location, transactionsPath);
  });

  testWidgets('Giroconto: the other account, the movement to link, '
      '"Crea giroconto"', (tester) async {
    final finance = _finances()
      ..addMovement(
        transactionOf(
          't4',
          cents: 8240,
          date: '2031-12-04',
          counterparty: 'Ricarica di prova',
          accountId: cardId,
          minute: 4,
        ),
      );
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: '$transactionsPath/t1',
      now: _now,
      finance: finance,
      classification: server,
    );
    await _tap(tester, 'Tipo');
    await _tap(tester, 'Giroconto');
    expect(find.text('Verso'), findsOneWidget);
    expect(find.text('Contanti'), findsNothing);
    await _tap(tester, 'Carta Uno');
    expect(find.text('Collega il movimento'), findsOneWidget);
    final amount = const Money(8240).format(sign: MoneySign.always);
    await _tap(tester, '4 dic · Ricarica di prova · $amount');
    await _tap(tester, 'Crea giroconto');
    expect(server.transferCalls.single, {
      'line_id': 'line-t1',
      'version': 1,
      'other_account_id': cardId,
      'other_transaction_id': 't4',
      'funded_transaction_id': null,
    });
    expect(find.text('Giroconto'), findsWidgets);
  });

  testWidgets('Giroconto to PayPal: a payment in another currency can be '
      'the funded one, once converted no more', (tester) async {
    CachedTransaction payment(String id, int cents) => transactionOf(
      id,
      cents: cents,
      date: '2031-12-04',
      counterparty: 'Negozio $id',
      accountId: paypalId,
      minute: 4,
    );
    final finance = _finances()
      ..addMovement(payment('p1', -9000).copyWith(currency: 'USD'))
      ..addMovement(
        payment('p2', -9000).copyWith(
          currency: 'USD',
          originalCurrency: const Value('GBP'),
          originalAmountCents: const Value(-7000),
        ),
      )
      ..addMovement(payment('p3', -9000));
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: '$transactionsPath/t1',
      now: _now,
      finance: finance,
      classification: server,
    );
    await _tap(tester, 'Tipo');
    await _tap(tester, 'Giroconto');
    await _tap(tester, 'PayPal');
    expect(find.text('Collega il pagamento finanziato'), findsOneWidget);
    expect(find.textContaining('Negozio p2'), findsNothing);
    expect(find.textContaining('Negozio p3'), findsNothing);
    final amount = const Money(-9000, currency: 'USD').format();
    await _tap(tester, '4 dic · Negozio p1 · $amount');
    await _tap(tester, 'Crea giroconto');
    expect(server.transferCalls.single['funded_transaction_id'], 'p1');
  });

  testWidgets('"Esci" with a change waiting: the red confirmation', (
    tester,
  ) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance)
      ..error = const SocketException('offline');
    final router = await pumpApp(
      tester,
      location: '$transactionsPath/t3',
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    router.go(screenByCode('I2').location!);
    await tester.pumpAndSettle();
    await _tap(tester, 'Esci');
    expect(find.text('Uscire senza inviare le modifiche?'), findsOneWidget);
    expect(
      find.text('1 modifica non è ancora stata inviata e andrà persa.'),
      findsOneWidget,
    );
    await _tap(tester, 'Annulla');
    expect(router.location, screenByCode('I2').location);
  });

  group('E3, the shares', () {
    SplitDraft draft({
      Set<String> included = const {annaId, brunoId},
      Map<String, int> fixed = const {},
      Map<String, String> weights = const {annaId: '1', brunoId: '1'},
    }) => SplitDraft(
      total: 6240,
      payer: annaId,
      included: included,
      fixed: fixed,
      weights: weights,
      joinedAt: {
        annaId: DateTime.utc(2031),
        brunoId: DateTime.utc(2031, 2),
        carlaId: DateTime.utc(2031, 3),
      },
    );

    test('a share by hand stays; the rest goes to the others', () {
      final shares = draft(fixed: {annaId: 4000}).shares;
      expect(shares, {annaId: 4000, brunoId: 2240});
      expect(percentOf(4000, 6240), '64,1%');
    });

    test('all by hand and not adding up: "Mancano"', () {
      final split = draft(
        included: {annaId, brunoId, carlaId},
        fixed: {annaId: 2000, brunoId: 2000, carlaId: 1920},
      );
      expect(split.warning, 'Mancano ${const Money(320).format()}');
      expect(split.valid, isFalse);
    });

    test('too much by hand: "Troppo"', () {
      expect(
        draft(fixed: {annaId: 7000}).warning,
        'Troppo ${const Money(760).format()}',
      );
    });

    testWidgets('a share beyond the amount of the line becomes the amount '
        'of the line', (tester) async {
      int? popped;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => popped = await showDialog<int>(
                context: context,
                builder: (context) => const AmountDialog(
                  title: 'Quota di Anna',
                  initial: 0,
                  max: 2121,
                ),
              ),
              child: const Text('Apri'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Apri'));
      await tester.pumpAndSettle();
      await typeAmount(tester, '55');
      expect(amountTyped(tester), '21,21');
      await tester.tap(find.text('Fatto'));
      await tester.pumpAndSettle();
      expect(popped, 2121);
    });

    test('two members: a share by hand leaves the other the rest, even '
        'when the other was by hand', () {
      final first = draft().withShare(annaId, 4000);
      expect(first.shares, {annaId: 4000, brunoId: 2240});
      final second = first.withShare(brunoId, 1000);
      expect(second.maxFor(brunoId), 6240);
      expect(second.shares, {annaId: 5240, brunoId: 1000});
      expect(second.warning, isNull);
    });

    test('a share by hand is at most the amount less the others by hand; '
        'who is left at zero loses the tick', () {
      final split = draft(
        included: {annaId, brunoId, carlaId},
        weights: {annaId: '1', brunoId: '1', carlaId: '1'},
      ).withShare(annaId, 4000);
      expect(split.maxFor(brunoId), 2240);
      final full = split.withShare(brunoId, 9000);
      expect(full.included, {annaId, brunoId});
      expect(full.shares, {annaId: 4000, brunoId: 2240});
      expect(full.valid, isTrue);
    });

    test('the whole amount to one member: only that member', () {
      final mine = draft().withShare(brunoId, 6240);
      expect(mine.included, {brunoId});
      expect(mine.fixed, isEmpty);
    });

    test('unticking leaves only shares by hand: they go back to automatic', () {
      final split = draft(
        included: {annaId, brunoId},
        fixed: {annaId: 1000},
      ).copyWith(included: {annaId}).balanced();
      expect(split.fixed, isEmpty);
      expect(split.shares, {annaId: 6240});
    });

    test('nobody ticked: not valid', () {
      expect(draft(included: const {}).valid, isFalse);
    });

    test('a member who comes in takes the average weight', () {
      expect(withAverage({annaId: '3120'}, [brunoId]), {
        annaId: '3120',
        brunoId: '3120',
      });
      expect(withAverage(const {}, [brunoId]), {brunoId: '1'});
    });

    /// The shares of [weights] on 62,40 €, with [draft].
    Map<String, int> sharesOf(Map<String, String> weights) =>
        draft(included: weights.keys.toSet(), weights: weights).shares;

    test('ticked from "Mia", a member weighs as the default shares: the '
        'same as "Con tutti"', () {
      final weights = weightsWith({annaId: '1'}, [annaId], brunoId, {
        annaId: '3',
        brunoId: '2',
      });
      expect(sharesOf(weights), sharesOf(const {annaId: '3', brunoId: '2'}));
      expect(sharesOf(weights), {annaId: 3744, brunoId: 2496});
    });

    test('with Anna and Bruno at 50/50 and defaults 1/1/1, Carla ticked '
        'takes a third', () {
      final weights = weightsWith(
        {annaId: '3120', brunoId: '3120'},
        [annaId, brunoId],
        carlaId,
        {annaId: '1', brunoId: '1', carlaId: '1'},
      );
      expect(sharesOf(weights), {annaId: 2080, brunoId: 2080, carlaId: 2080});
    });

    test('without a default weight for the newcomer, the average', () {
      expect(
        weightsWith(
          {annaId: '3120', brunoId: '3120'},
          [annaId, brunoId],
          carlaId,
          {annaId: '1', brunoId: '1'},
        )[carlaId],
        '3120',
      );
      expect(
        weightsWith({annaId: '2'}, [annaId], brunoId, const {})[brunoId],
        '2',
      );
    });

    test('the conflict says "modificato altrove"', () {
      expect(refusalText('conflict'), 'modificato altrove');
    });
  });

  testWidgets('back closes a sheet of E1, not E1 under it', (tester) async {
    await pumpApp(
      tester,
      location: '$transactionsPath/t1',
      now: _now,
      finance: _finances(),
    );
    await _tap(tester, 'Categoria');
    expect(find.text('Cibo'), findsOneWidget);

    await systemBackGesture(tester);
    expect(find.text('Cibo'), findsNothing);
    expect(find.byType(TransactionDetailScreen), findsOneWidget);

    await systemBackGesture(tester);
    expect(find.byType(TransactionDetailScreen), findsNothing);
  });

  testWidgets('a detail opened from elsewhere has no counter', (tester) async {
    await pumpApp(
      tester,
      location: '$transactionsPath/t1',
      now: _now,
      finance: _finances(),
    );
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(find.textContaining(' di '), findsNothing);
    expect(GoRouter.of(tester.element(find.byType(Scaffold).last)), isNotNull);
  });
}
