import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/amount_input.dart';
import 'helpers/analysis_fakes.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The time of the device: the movements are of the days before.
final _now = DateTime(2031, 12, 6, 9, 40);

/// A movement of Anna classified as Spesa, all invented.
FakeFinanceRemote _finances({List<CachedMember>? members, int cents = -8240}) {
  final finance = FakeFinanceRemote(unclassified: 0, members: members)
    ..addMovement(
      transactionOf(
        't1',
        cents: cents,
        date: '2031-12-05',
        counterparty: 'Alimentari Uno',
        minute: 3,
      ),
      kind: 'expense',
      categoryId: groceryId,
    );
  return finance;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

/// Opens E1 of `t1` from Tutti.
Future<void> _open(
  WidgetTester tester,
  FakeFinanceRemote finance,
  FakeClassificationRemote server,
) async {
  await pumpApp(
    tester,
    location: '$transactionsPath/t1',
    now: _now,
    finance: finance,
    classification: server,
  );
  await tester.pumpAndSettle();
}

Future<void> _menu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('Altre azioni'));
  await tester.pumpAndSettle();
  await _tap(tester, item);
}

void main() {
  usePhoneWindow();

  group('menu ⋮', () {
    testWidgets('the owner has the actions; a movement without a transfer '
        'has no transfer item', (tester) async {
      final finance = _finances();
      await _open(tester, finance, FakeClassificationRemote(finance));
      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      expect(find.text('Dividi in righe'), findsOneWidget);
      expect(find.text('Cambia la data'), findsOneWidget);
      expect(find.text('Non è un giroconto'), findsNothing);
      expect(find.text('Annulla il giroconto'), findsNothing);
    });

    testWidgets('"Segna come ricorrente", then "Non è ricorrente"', (
      tester,
    ) async {
      final finance = _finances();
      final analysis = FakeAnalysisRepository();
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: finance,
        analysis: analysis,
      );
      await _menu(tester, 'Segna come ricorrente');
      expect(analysis.choices, [('Alimentari Uno', true)]);
      expect(find.text('Segnata come ricorrente'), findsOneWidget);
      await _tap(tester, 'Annulla');
      expect(analysis.choices.last, ('Alimentari Uno', null));

      await _menu(tester, 'Segna come ricorrente');
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await _menu(tester, 'Non è ricorrente');
      expect(analysis.choices.last, ('Alimentari Uno', false));
      expect(find.text('Tolta dalle spese ricorrenti'), findsOneWidget);
      // It was by hand: "Annulla" marks it again.
      await _tap(tester, 'Annulla');
      expect(analysis.choices.last, ('Alimentari Uno', true));
    });

    testWidgets('"Annulla" goes back to an earlier "Non è ricorrente"', (
      tester,
    ) async {
      final analysis = FakeAnalysisRepository(
        overview: analysisOverview(choices: {'alimentari uno': false}),
      );
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: _finances(),
        analysis: analysis,
      );
      await _menu(tester, 'Segna come ricorrente');
      await _tap(tester, 'Annulla');
      expect(analysis.choices, [
        ('Alimentari Uno', true),
        ('Alimentari Uno', false),
      ]);
    });

    testWidgets('found by the rule, whatever the capitals are', (tester) async {
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: _finances(),
        analysis: FakeAnalysisRepository(
          overview: analysisOverview(
            recurring: [
              analysisRecurring('ALIMENTARI  uno', DateTime(2032), 8240),
            ],
          ),
        ),
      );
      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      expect(find.text('Non è ricorrente'), findsOneWidget);
    });

    testWidgets('no item when the recurring expenses are not known', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: _finances(),
        analysis: FakeAnalysisRepository()..error = serverError,
      );
      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      expect(find.text('Cambia la data'), findsOneWidget);
      expect(find.text('Segna come ricorrente'), findsNothing);
    });

    test('only what the rule looks at can be recurring', () {
      String? shop({
        int cents = -1000,
        bool excluded = false,
        String? planId,
        String sharedWith = annaId,
      }) {
        final snapshot = snapshotOf(
          lines: [
            lineOf(
              'l1',
              transactionId: 't1',
              cents: cents,
              date: '2031-12-05',
              kind: 'expense',
              counterparty: 'Alimentari Uno',
              planId: planId,
            ).copyWith(excludedFromBudget: excluded),
          ],
          transactions: [transactionOf('t1', cents: cents, date: '2031-12-05')],
          shares: [shareOf('l1', sharedWith, cents)],
        );
        return recurringCounterparty(
          detailOf(snapshot, const [], 't1')!,
          annaId,
        );
      }

      expect(shop(), 'Alimentari Uno');
      expect(shop(cents: 1000), isNull);
      expect(shop(excluded: true), isNull);
      expect(shop(planId: 'p1'), isNull);
      expect(shop(sharedWith: brunoId), isNull);
    });

    testWidgets('an income is never recurring', (tester) async {
      final finance = FakeFinanceRemote(unclassified: 0)
        ..addMovement(
          transactionOf(
            't1',
            cents: 1000,
            date: '2031-12-05',
            counterparty: 'Mercatino Prova',
          ),
          kind: 'income',
        );
      await _open(tester, finance, FakeClassificationRemote(finance));
      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      expect(find.text('Cambia la data'), findsOneWidget);
      expect(find.text('Segna come ricorrente'), findsNothing);
    });

    testWidgets('who is only involved has no menu', (tester) async {
      final finance = FakeFinanceRemote(unclassified: 0);
      finance.lines['line-b1'] = lineOf(
        'line-b1',
        transactionId: 'b1',
        cents: -4800,
        date: '2031-12-05',
        kind: 'expense',
        categoryId: groceryId,
        counterparty: 'Spesa Esempio',
        paidBy: brunoId,
      );
      finance.shares.addAll([
        shareOf('line-b1', brunoId, -2400),
        shareOf('line-b1', annaId, -2400),
      ]);
      await pumpApp(
        tester,
        location: '$transactionsPath/b1',
        now: _now,
        finance: finance,
        classification: FakeClassificationRemote(finance),
      );
      await tester.pumpAndSettle();
      expect(find.text('Spesa Esempio'), findsWidgets);
      expect(find.byTooltip('Altre azioni'), findsNothing);
    });

    test('items: an instalment does not split, a linked first line asks to '
        'undo the link, offline every item needs the connection', () {
      final snapshot = snapshotOf(
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -1000,
            date: '2031-12-05',
            kind: 'transfer',
            transferId: 'tr1',
          ),
        ],
        transactions: [transactionOf('t1', cents: -1000, date: '2031-12-05')],
        transfers: [transferOf('tr1', from: bankId, to: paypalId, outId: 't1')],
      );
      final detail = detailOf(snapshot, const [], 't1')!;
      final items = detailMenuItems(detail, snapshot, offline: false);
      expect(
        [for (final item in items) item.label],
        [
          'Dividi in righe',
          'Cambia la data',
          "Aggiungi l'ora",
          'Non è un giroconto',
        ],
      );
      expect(items.first.note, 'Annulla prima il collegamento');
      expect(items[1].enabled, isTrue);
      final offline = detailMenuItems(detail, snapshot, offline: true);
      expect(offline.skip(1).map((item) => item.note), [
        needsConnection,
        needsConnection,
        needsConnection,
      ]);

      final plan = snapshotOf(
        lines: [
          lineOf(
            'l2',
            transactionId: 't2',
            cents: -3333,
            date: '2031-12-05',
            planId: 'p1',
          ),
        ],
        transactions: [
          transactionOf('t2', cents: -3333, date: '2031-12-05', planId: 'p1'),
        ],
      );
      final instalment = detailMenuItems(
        detailOf(plan, const [], 't2')!,
        plan,
        offline: false,
      );
      expect(instalment.first.note, 'Le rate non si dividono');
    });
  });

  group('name, time and note', () {
    Finder field() => find.byType(TextField);

    testWidgets('who paid changes the name; empty, the one of the bank is '
        'back', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await tester.tap(find.byTooltip('Cambia il nome'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field()).controller!.text,
        'Alimentari Uno',
      );
      await tester.enterText(field(), '  Spesa del sabato ');
      await _tap(tester, 'Salva');
      expect(finance.transactions['t1']!.customName, 'Spesa del sabato');
      expect(find.text('Spesa del sabato'), findsOneWidget);
      expect(find.text(renamedSnack), findsOneWidget);
      // The new version of the line is the own one.
      expect(find.text('Aggiornata altrove'), findsNothing);
      // The name of the bank stays under its text.
      await _tap(tester, 'Descrizione della banca');
      expect(find.text('Alimentari Uno'), findsOneWidget);

      await tester.tap(find.byTooltip('Cambia il nome'));
      await tester.pumpAndSettle();
      expect(find.textContaining('«Alimentari Uno»'), findsOneWidget);
      await tester.enterText(field(), '');
      await _tap(tester, 'Salva');
      expect(server.directCalls.last.$2['name'], isNull);
      expect(finance.transactions['t1']!.customName, isNull);
      expect(find.text('Descrizione della banca'), findsNothing);
      expect(find.text('Alimentari Uno'), findsOneWidget);
    });

    testWidgets('the same name saves nothing', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await tester.tap(find.byTooltip('Cambia il nome'));
      await tester.pumpAndSettle();
      await _tap(tester, 'Salva');
      expect(server.directCalls, isEmpty);
    });

    testWidgets('"Aggiungi l\'ora": the digits alone, a wrong one refused, '
        'empty takes it away', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await _menu(tester, "Aggiungi l'ora");
      expect(
        tester.widget<TextField>(field()).keyboardType,
        TextInputType.number,
      );
      await tester.enterText(field(), '1475');
      await _tap(tester, 'Salva');
      expect(find.text(timeError), findsOneWidget);
      await tester.enterText(field(), '1405');
      await _tap(tester, 'Salva');
      expect(finance.transactions['t1']!.movementTime, '14:05');
      expect(find.textContaining('2031, 14:05 · Banca Uno'), findsOneWidget);

      await _menu(tester, "Cambia l'ora");
      await tester.enterText(field(), '');
      await _tap(tester, 'Salva');
      expect(finance.transactions['t1']!.movementTime, isNull);
      expect(find.text('Ora tolta'), findsOneWidget);
    });

    testWidgets('who is only involved reads the name and the time, and '
        'writes the note', (tester) async {
      final finance = FakeFinanceRemote(unclassified: 0);
      finance.lines['line-b1'] = lineOf(
        'line-b1',
        transactionId: 'b1',
        cents: -4800,
        date: '2031-12-05',
        kind: 'expense',
        categoryId: groceryId,
        counterparty: 'Spesa Esempio',
        customName: 'Cena di prova',
        time: '20:30',
        paidBy: brunoId,
      );
      finance.shares.addAll([
        shareOf('line-b1', brunoId, -2400),
        shareOf('line-b1', annaId, -2400),
      ]);
      finance.lineNotes['line-b1'] = 'Nota di Bruno';
      await pumpApp(
        tester,
        location: '$transactionsPath/b1',
        now: _now,
        finance: finance,
        classification: FakeClassificationRemote(finance),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cena di prova'), findsOneWidget);
      expect(find.text('Spesa Esempio'), findsNothing);
      expect(find.textContaining('2031, 20:30'), findsOneWidget);
      expect(find.byTooltip('Cambia il nome'), findsNothing);

      await tester.ensureVisible(find.text(noteTitle));
      await tester.pumpAndSettle();
      expect(find.text('Nota di Bruno'), findsOneWidget);
      await _tap(tester, noteTitle);
      expect(find.text(noteHelp), findsOneWidget);
      await tester.enterText(field(), 'Il resto a gennaio');
      await _tap(tester, 'Salva');
      expect(finance.lineNotes['line-b1'], 'Il resto a gennaio');
      expect(find.text('Il resto a gennaio'), findsOneWidget);

      await _tap(tester, noteTitle);
      await tester.enterText(field(), ' ');
      await _tap(tester, 'Salva');
      expect(finance.lineNotes, isEmpty);
      expect(find.text('Nessuna'), findsOneWidget);
    });

    testWidgets('a text not saved stays in the dialog, with the reason', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await tester.ensureVisible(find.text(noteTitle));
      await tester.pumpAndSettle();
      await _tap(tester, noteTitle);
      await tester.enterText(field(), 'Una nota lunga');
      server.error = serverError;
      await _tap(tester, 'Salva');
      expect(find.text('Una nota lunga'), findsOneWidget);
      expect(finance.lineNotes, isEmpty);
      server.error = null;
      await _tap(tester, 'Salva');
      expect(finance.lineNotes.values, ['Una nota lunga']);
      expect(find.byType(DetailTextDialog), findsNothing);

      server.directAnswers['set_custom_name'] = [
        const OpResult(status: 'error', error: 'not_found'),
      ];
      await tester.ensureVisible(find.byTooltip('Cambia il nome'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cambia il nome'));
      await tester.pumpAndSettle();
      await tester.enterText(field(), 'Altro nome');
      await _tap(tester, 'Salva');
      expect(find.byType(DetailTextDialog), findsOneWidget);
      expect(find.text('Altro nome'), findsOneWidget);
      await _tap(tester, 'Annulla');
      expect(finance.transactions['t1']!.customName, isNull);
    });

    test('the colon of a time comes by itself', () {
      String typed(String text) => const TimeInputFormatter()
          .formatEditUpdate(
            TextEditingValue.empty,
            TextEditingValue(text: text),
          )
          .text;
      expect(typed('9'), '09');
      expect(typed('1'), '1');
      expect(typed('14'), '14');
      expect(typed('140'), '14:0');
      expect(typed('14:05'), '14:05');
      expect(typed('14056'), '14:05');
      expect(typed('830'), '08:30');
      expect(typed('ore 8'), '08');
    });
  });

  group('lines', () {
    testWidgets('"Dividi in righe": what stays on the first line, one call '
        'with the ids of the device, two cards', (tester) async {
      // Tall enough for the two cards.
      setWindow(tester, const Size(390, 1200));
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await _menu(tester, 'Dividi in righe');
      expect(find.textContaining('Alimentari Uno · 82,40'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Dividi'))
            .onPressed,
        isNull,
      );

      await _tap(tester, 'Importo');
      await typeAmount(tester, '20');
      await _tap(tester, 'Fatto');
      expect(
        find.text('Resta sulla prima riga: ${const Money(6240).format()}'),
        findsOneWidget,
      );
      await _tap(tester, 'Dividi');

      final (name, args) = server.directCalls.single;
      expect(name, 'split_line');
      expect(args['line_id'], 'line-t1');
      final parts = args['parts']! as List<(String, int)>;
      expect(parts.single.$2, -2000);
      expect(find.text('Diviso in 2 righe'), findsOneWidget);
      expect(find.text('2 righe'), findsOneWidget);
      expect(find.text('Riga 2'), findsOneWidget);
    });

    testWidgets('"Dividi in righe": the first line cannot stay at zero', (
      tester,
    ) async {
      final finance = _finances(cents: -1000);
      await _open(tester, finance, FakeClassificationRemote(finance));
      await _menu(tester, 'Dividi in righe');
      await _tap(tester, 'Importo');
      await typeAmount(tester, '10');
      await _tap(tester, 'Fatto');
      expect(find.text('La prima riga non può restare a zero'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Dividi'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('the sheet of the second line: the amount, then "Elimina '
        'riga"', (tester) async {
      // Tall enough for the two cards.
      setWindow(tester, const Size(390, 1200));
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await server.splitLine(
        lineId: 'line-t1',
        parts: const [(id: 'line-t1-2', cents: -2000)],
      );
      server.directCalls.clear();
      await _open(tester, finance, server);
      expect(find.text('2 righe'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('line-amount-Riga 2')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'La differenza va alla riga 1 (resta ${const Money(6240).format()})',
        ),
        findsOneWidget,
      );
      await typeAmount(tester, '30');
      expect(
        find.text(
          'La differenza va alla riga 1 (resta ${const Money(5240).format()})',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Salva');
      expect(server.directCalls.last.$1, 'set_line_amount');
      expect(server.directCalls.last.$2['amount_cents'], -3000);
      expect(find.text('Importo salvato'), findsOneWidget);

      // The snackbar goes, then the line opens again.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('line-amount-Riga 2')),
      );
      await tester.tap(find.byKey(const ValueKey('line-amount-Riga 2')));
      await tester.pumpAndSettle();
      expect(find.text("L'importo torna alla riga 1"), findsOneWidget);
      await _tap(tester, 'Elimina riga');
      expect(server.directCalls.last.$1, 'delete_line');
      expect(find.text('Riga eliminata'), findsOneWidget);
      expect(find.text('Classificazione'), findsOneWidget);
    });
  });

  group('direct actions', () {
    testWidgets('a conflict twice: "Modificato altrove: riprova"', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..directAnswers['split_line'] = [
          const OpResult(status: 'conflict'),
          const OpResult(status: 'conflict'),
        ];
      await _open(tester, finance, server);
      await _menu(tester, 'Dividi in righe');
      await _tap(tester, 'Importo');
      await typeAmount(tester, '5');
      await _tap(tester, 'Fatto');
      await _tap(tester, 'Dividi');
      expect(server.directCalls, hasLength(2));
      expect(find.text(changedElsewhere), findsOneWidget);
    });

    testWidgets('a change refused on the movement stops the action', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..scripted.add([
          const OpResult(status: 'error', error: 'category_archived'),
        ]);
      await _open(tester, finance, server);
      // A change of the line refused by the server: "Non salvato".
      await tester.ensureVisible(find.byType(Switch).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Non salvato'), findsWidgets);

      await _menu(tester, 'Dividi in righe');
      await _tap(tester, 'Importo');
      await typeAmount(tester, '5');
      await _tap(tester, 'Fatto');
      await _tap(tester, 'Dividi');
      expect(server.directCalls, isEmpty);
      expect(find.text(blockedByChanges), findsOneWidget);
    });
  });

  group('date', () {
    /// Anna and Bruno 1:1 from the start; Anna alone from 2031-12-03, so
    /// the 2nd and the 3rd differ.
    FakeFinanceRemote shared() {
      final finance = _finances()
        ..shareSets = const [
          CachedShareSet(id: 'set-1', validFrom: startDate),
          CachedShareSet(id: 'set-2', validFrom: '2031-12-03'),
        ]
        ..shareWeights = const [
          CachedShareWeight(setId: 'set-1', memberId: annaId, weight: '1'),
          CachedShareWeight(setId: 'set-1', memberId: brunoId, weight: '1'),
          CachedShareWeight(setId: 'set-2', memberId: annaId, weight: '3'),
          CachedShareWeight(setId: 'set-2', memberId: brunoId, weight: '1'),
        ];
      finance.shares
        ..removeWhere((share) => share.lineId == 'line-t1')
        ..addAll([
          shareOf('line-t1', annaId, -6180, weight: '3'),
          shareOf('line-t1', brunoId, -2060),
        ]);
      return finance;
    }

    test('the box with the default shares of the new date, when the line '
        'has the default ones of the date now', () {
      final finance = shared();
      final snapshot = snapshotOf(
        lines: finance.lines.values.toList(),
        shares: finance.shares,
        transactions: finance.transactions.values.toList(),
        shareSets: const [
          ShareSet(validFrom: startDate, weights: {annaId: '1', brunoId: '1'}),
          ShareSet(
            validFrom: '2031-12-03',
            weights: {annaId: '3', brunoId: '1'},
          ),
        ],
      );
      final detail = detailOf(snapshot, const [], 't1')!;
      final change = dateChangeOf(detail, snapshot, '2031-12-02');
      expect(change.blockedReason, isNull);
      expect(change.defaultsText, 'Usa le quote predefinite del 2 dic (50/50)');
      expect(change.defaultLines.single.id, 'line-t1');
      // The same default shares at the new date: no box.
      expect(dateChangeOf(detail, snapshot, '2031-12-04').defaultsText, isNull);
    });

    test('blocked: a member with a share starts after the new date', () {
      final snapshot = snapshotOf(
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -9000,
            date: '2031-12-05',
            kind: 'expense',
            categoryId: groceryId,
          ),
        ],
        shares: [shareOf('l1', annaId, -4500), shareOf('l1', carlaId, -4500)],
        transactions: [transactionOf('t1', cents: -9000, date: '2031-12-05')],
        members: [
          member(annaId, 'Anna'),
          member(brunoId, 'Bruno'),
          member(carlaId, 'Carla', start: '2031-11-17'),
        ],
      );
      final detail = detailOf(snapshot, const [], 't1')!;
      expect(
        dateChangeOf(detail, snapshot, '2031-11-10').blockedReason,
        'Carla entra nella casa il 17 nov: a questa data non può avere una '
        "quota. Togli la sua quota o scegli un'altra data.",
      );
      expect(
        dateChangeOf(detail, snapshot, '2031-11-20').blockedReason,
        isNull,
      );
    });

    testWidgets('the calendar, the confirmation, the date and the default '
        'shares in the queue', (tester) async {
      final finance = shared();
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await _menu(tester, 'Cambia la data');
      expect(
        find.text('Prima del 1° mar la casa non tiene traccia dei movimenti.'),
        findsOneWidget,
      );
      await _tap(tester, '2');
      await _tap(tester, 'OK');

      expect(find.text('Cambiare la data della spesa?'), findsOneWidget);
      expect(
        find.textContaining('La data attuale è il 5 dic.'),
        findsOneWidget,
      );
      expect(
        find.text('Usa le quote predefinite del 2 dic (50/50)'),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(DangerDialog),
          matching: find.text('Cambia data'),
        ),
      );
      await tester.pumpAndSettle();

      final date = server.directCalls.single;
      expect(date.$1, 'set_movement_date');
      expect(date.$2['date'], '2031-12-02');
      expect(finance.transactions['t1']!.movementDate, '2031-12-02');
      expect(server.calls.last.single['shares'], {'mode': 'household_default'});
      expect(find.text('Data cambiata'), findsOneWidget);
    });

    testWidgets('a refusal of the server: the message, nothing changes', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..directAnswers['set_movement_date'] = [
          const OpResult(status: 'error', error: 'movement_before_start_date'),
        ];
      await _open(tester, finance, server);
      await _menu(tester, 'Cambia la data');
      await _tap(tester, '2');
      await _tap(tester, 'OK');
      await tester.tap(
        find.descendant(
          of: find.byType(DangerDialog),
          matching: find.text('Cambia data'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("La data è prima dell'inizio"), findsOneWidget);
      expect(finance.transactions['t1']!.movementDate, '2031-12-05');
    });
  });

  group('transfers', () {
    FakeFinanceRemote withTransfer(String origin) {
      final finance = FakeFinanceRemote(unclassified: 0)
        ..addMovement(
          transactionOf(
            't1',
            cents: -1500,
            date: '2031-12-05',
            counterparty: 'PayPal',
          ),
          kind: 'transfer',
        )
        ..transfers['tr1'] = transferOf(
          'tr1',
          from: bankId,
          to: paypalId,
          outId: 't1',
          origin: origin,
        );
      finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
        transferId: const Value('tr1'),
      );
      return finance;
    }

    testWidgets('"Non è un giroconto": the confirmation, then the lines back '
        'to classify', (tester) async {
      final finance = withTransfer('auto');
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      await _menu(tester, 'Non è un giroconto');
      expect(
        find.text(
          'I due movimenti tornano da classificare e non verranno più '
          'abbinati in automatico.',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Annulla giroconto');
      expect(server.directCalls.single.$1, 'cancel_transfer');
      expect(find.text('Giroconto annullato'), findsOneWidget);
      expect(finance.lines['line-t1']!.kind, isNull);
      expect(find.text('Da classificare'), findsWidgets);
    });

    testWidgets('a charge of a PayPal payment before the start date: the '
        'detail explains it, and it stays out of the budget', (tester) async {
      final finance = withTransfer('auto');
      finance.transactions['t1'] = finance.transactions['t1']!.copyWith(
        earlyPaymentOn: const Value('2031-11-28'),
        earlyPaymentName: const Value('Negozio di prova'),
      );
      finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
        excludedFromBudget: true,
      );
      final server = FakeClassificationRemote(finance);
      await _open(tester, finance, server);
      const explanation =
          'Pagamento PayPal del 28 nov a Negozio di prova, '
          'prima della data di inizio';
      expect(find.text(explanation), findsOneWidget);
      expect(find.text('Fuori dal bilancio'), findsOneWidget);

      await _menu(tester, 'Non è un giroconto');
      await _tap(tester, 'Annulla giroconto');
      expect(find.text('Da classificare'), findsWidgets);
      expect(find.text(explanation), findsOneWidget);
      final excluded = find.widgetWithText(DetailSwitch, 'Fuori dal bilancio');
      await tester.scrollUntilVisible(
        excluded,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<DetailSwitch>(excluded).value, isTrue);

      // Another kind and back: still out of the budget.
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Risparmio');
      expect(excluded, findsNothing);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Spesa');
      expect(tester.widget<DetailSwitch>(excluded).value, isTrue);
    });

    test('the explanation without a name, and without a payment', () {
      final charge = transactionOf(
        't1',
        cents: -1500,
        date: '2031-12-05',
        earlyPaymentOn: '2031-12-01',
      );
      expect(
        earlyPaymentText(charge),
        'Pagamento PayPal del 1° dic, prima della data di inizio',
      );
      expect(
        earlyPaymentText(transactionOf('t2', cents: -1500, date: '2031-12-05')),
        isNull,
      );
    });

    testWidgets('a transfer by hand: "Annulla il giroconto"; gone: "Il '
        'giroconto non c\'è più"', (tester) async {
      final finance = withTransfer('manual');
      final server = FakeClassificationRemote(finance)
        ..directAnswers['cancel_transfer'] = [
          const OpResult(status: 'error', error: 'not_found'),
        ];
      await _open(tester, finance, server);
      await _menu(tester, 'Annulla il giroconto');
      await _tap(tester, 'Annulla giroconto');
      expect(find.text("Il giroconto non c'è più"), findsOneWidget);
    });
  });
}
