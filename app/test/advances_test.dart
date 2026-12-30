import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/amount_input.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 12, 6, 9, 40);
const _date = '2031-12-05';

CachedAdvance _advance(
  String lineId, {
  int cents = 8000,
  bool writtenOff = false,
  String contactId = 'marta',
  String name = 'Marta',
}) => CachedAdvance(
  id: 'advance-$lineId',
  lineId: lineId,
  contactId: contactId,
  contactName: name,
  expectedCents: cents,
  writtenOff: writtenOff,
  version: 1,
);

/// Pizzeria di prova, 120,00 €, an expense shared with Bruno; an inflow of
/// 25,00 € to classify; Marta in the address book.
FakeFinanceRemote _finances() {
  final finance = FakeFinanceRemote(unclassified: 1)
    ..addMovement(
      transactionOf(
        't1',
        cents: -12000,
        date: _date,
        counterparty: 'Pizzeria di prova',
        minute: 3,
      ),
      kind: 'expense',
      categoryId: groceryId,
    )
    ..addMovement(
      transactionOf(
        'in',
        cents: 2500,
        date: '2031-12-06',
        counterparty: 'Marta Esempio',
        minute: 4,
      ),
    );
  finance.shares
    ..removeWhere((share) => share.lineId == 'line-t1')
    ..addAll([
      shareOf('line-t1', annaId, -6000),
      shareOf('line-t1', brunoId, -6000),
    ]);
  finance.contacts.add(
    const CachedContact(id: 'marta', name: 'Marta', archived: false),
  );
  return finance;
}

/// An open advance of the whole line t1 for Marta.
FakeFinanceRemote _open({int cents = 12000}) {
  final finance = _finances();
  finance.lines['line-t1'] = lineOf(
    'line-t1',
    transactionId: 't1',
    cents: -cents,
    date: _date,
    kind: 'advance',
    categoryId: groceryId,
    counterparty: 'Pizzeria di prova',
  );
  finance.transactions['t1'] = transactionOf(
    't1',
    cents: -cents,
    date: _date,
    counterparty: 'Pizzeria di prova',
  );
  finance.shares
    ..removeWhere((share) => share.lineId == 'line-t1')
    ..addAll([
      shareOf('line-t1', annaId, -cents ~/ 2),
      shareOf('line-t1', brunoId, -cents ~/ 2),
    ]);
  finance.advances.add(_advance('line-t1', cents: cents));
  return finance;
}

/// A refund of [cents] of the advance of [_open], on the inflow.
void _refund(FakeFinanceRemote finance, int cents) {
  finance.addMovement(
    transactionOf(
      'r1',
      cents: cents,
      date: '2031-12-06',
      counterparty: 'Marta Esempio',
    ),
    kind: 'refund',
  );
  finance.repayments.add(
    CachedRepayment(
      advanceId: 'advance-line-t1',
      lineId: 'line-r1',
      amountCents: cents,
    ),
  );
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

String _euro(int cents) => Money(cents).format();

void main() {
  usePhoneWindow();

  Future<GoRouter> open(
    WidgetTester tester,
    FakeFinanceRemote finance,
    String id, {
    FakeClassificationRemote? server,
  }) => pumpApp(
    tester,
    location: '$transactionsPath/$id',
    now: _now,
    finance: finance,
    classification: server ?? FakeClassificationRemote(finance),
  );

  FilledButton button(WidgetTester tester, String text) =>
      tester.widget(find.widgetWithText(FilledButton, text));

  group('E4', () {
    testWidgets('a part of the line for Marta: the rest stays an expense, one '
        'call with the new line, then two cards', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 't1', server: server);
      await _tap(tester, 'Rimborsabile da terzi');
      expect(button(tester, 'Salva').onPressed, isNull);
      expect(find.text('Ti dovrà ${_euro(6000)}'), findsOneWidget);
      expect(find.text('Condiviso con Bruno'), findsOneWidget);

      await _tap(tester, 'Persona');
      await _tap(tester, 'Marta');
      await _tap(tester, _euro(12000));
      await typeAmount(tester, '80');
      await _tap(tester, 'Fatto');
      expect(find.text('Ti dovrà ${_euro(4000)}'), findsOneWidget);
      expect(
        find.text('Il resto, ${_euro(4000)}, resta Spesa'),
        findsOneWidget,
      );
      await _tap(tester, 'Salva');

      final (name, args) = server.directCalls.single;
      expect(name, 'save_advance');
      expect(args['line_id'], 'line-t1');
      expect(args['contact_id'], 'marta');
      expect(args['expected_cents'], 8000);
      expect(args['advance_line_id'], isNotNull);
      expect(args['category_id'], groceryId);
      expect((args['shares']! as Map)['mode'], 'custom');
      expect(find.text('Anticipo salvato'), findsOneWidget);
      expect(find.text('2 righe'), findsOneWidget);
    });

    testWidgets('"+ Nuova persona" goes in the address book and is chosen', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 't1', server: server);
      await _tap(tester, 'Rimborsabile da terzi');
      await _tap(tester, 'Persona');
      await _tap(tester, 'Nuova persona');
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        ' Livia ',
      );
      await tester.pump();
      await _tap(tester, 'Aggiungi');
      expect(server.directCalls.single.$1, 'insert_contact');
      expect(server.directCalls.single.$2['name'], 'Livia');
      expect(server.directCalls.single.$2['owner_member_id'], annaId);
      expect(find.text('Livia'), findsOneWidget);
      await _tap(tester, 'Salva');
      expect(server.directCalls.last.$2['advance_line_id'], isNull);
      expect(finance.advances.single.contactName, 'Livia');
      expect(find.text('Anticipo'), findsOneWidget);
    });

    testWidgets('who is only involved marks the whole line', (tester) async {
      final finance = _finances();
      finance.lines['lb'] = lineOf(
        'lb',
        transactionId: 'tb',
        cents: -3000,
        date: _date,
        kind: 'expense',
        categoryId: groceryId,
        counterparty: 'Cinema Esempio',
        paidBy: brunoId,
      );
      finance.shares.addAll([
        shareOf('lb', brunoId, -1500),
        shareOf('lb', annaId, -1500),
      ]);
      await open(tester, finance, 'tb');
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Anticipo');
      expect(
        find.text('La riga intera: solo chi ha pagato può dividerla'),
        findsOneWidget,
      );
      expect(find.text('Ti dovrà ${_euro(1500)}'), findsOneWidget);
    });

    testWidgets('a refusal stays in the sheet with its reason', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..directAnswers['save_advance'] = [
          const OpResult(status: 'error', error: 'contact_not_valid'),
        ];
      await open(tester, finance, 't1', server: server);
      await _tap(tester, 'Rimborsabile da terzi');
      await _tap(tester, 'Persona');
      await _tap(tester, 'Marta');
      await _tap(tester, 'Salva');
      expect(
        find.text('La persona non è più nella tua rubrica'),
        findsOneWidget,
      );
      expect(button(tester, 'Salva').onPressed, isNotNull);
    });

    testWidgets('"Non rimborsabile" makes the line an expense again', (
      tester,
    ) async {
      final finance = _open();
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 't1', server: server);
      expect(find.text('Marta'), findsOneWidget);
      await _tap(tester, 'Rimborsabile da terzi');
      expect(
        find.text("L'importo non si cambia: togli l'anticipo e rifallo"),
        findsOneWidget,
      );
      await _tap(tester, 'Non rimborsabile');
      expect(server.directCalls.single.$1, 'clear_advance');
      expect(find.text('Non è più un anticipo'), findsOneWidget);
      expect(finance.lines['line-t1']!.kind, 'expense');
    });

    testWidgets('with a refund: what is left, the refund to open, the shares '
        'locked', (tester) async {
      final finance = _open();
      _refund(finance, 2000);
      final router = await open(tester, finance, 't1');
      expect(
        find.text('Restano ${_euro(10000)} di ${_euro(12000)}'),
        findsOneWidget,
      );
      await _tap(tester, 'Ripartizione');
      expect(find.text('Conferma'), findsNothing);
      await _tap(tester, 'Rimborsabile da terzi');
      final clear = tester.widget<TextButton>(
        find.widgetWithText(
          TextButton,
          'Non rimborsabile · Annulla prima i rimborsi',
        ),
      );
      expect(clear.onPressed, isNull);
      Navigator.of(tester.element(find.text('Importo atteso'))).pop();
      await tester.pumpAndSettle();
      await _tap(tester, 'Rimborso · 6 dic · ${_euro(2000)}');
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '$transactionsPath/r1',
      );
    });

    testWidgets('the category of an open advance saves with save_advance', (
      tester,
    ) async {
      final finance = _open();
      finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
        categoryId: const Value(null),
      );
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 't1', server: server);
      expect(find.text('Facoltativa'), findsOneWidget);
      await _tap(tester, 'Categoria');
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Alimentari');
      expect(server.calls, isEmpty);
      final args = server.directCalls.single.$2;
      expect(args['category_id'], groceryId);
      expect(args['expected_cents'], 12000);
      expect(args['contact_id'], 'marta');
      expect(find.text('Cibo › Alimentari'), findsOneWidget);
    });

    testWidgets('"Detraibile 730" of an open advance saves at once, with a '
        'category', (tester) async {
      final finance = _open();
      finance.categories.add(categoryOf('cure', 'Cure finte'));
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 't1', server: server);
      expect(find.text('Fuori dal bilancio'), findsNothing);
      await tester.scrollUntilVisible(
        find.byType(Switch),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(server.calls, isEmpty);
      final args = server.directCalls.single.$2;
      expect(args['deductible_730'], isTrue);
      expect(args['category_id'], groceryId);
      expect(finance.lines['line-t1']!.deductible730, isTrue);

      // Untouched, the server keeps the one it has.
      await _tap(tester, 'Categoria');
      await _tap(tester, 'Alimentari');
      await _tap(tester, 'Ripartizione');
      await _tap(tester, 'Mia');
      await _tap(tester, 'Conferma');
      expect(server.directCalls.last.$2['deductible_730'], isNull);
      expect(finance.lines['line-t1']!.deductible730, isTrue);

      // Another category brings its own.
      await _tap(tester, 'Categoria');
      await _tap(tester, 'Cure finte');
      expect(server.directCalls.last.$2['deductible_730'], isNull);
    });

    testWidgets('without a category there is no "Detraibile 730"', (
      tester,
    ) async {
      final finance = _open();
      finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
        categoryId: const Value(null),
      );
      await open(tester, finance, 't1');
      expect(find.text('Detraibile 730'), findsNothing);
    });
  });

  group('Rimborso', () {
    testWidgets('linked to the advance of Marta, then "Annulla il rimborso"', (
      tester,
    ) async {
      final finance = _open();
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 'in', server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Per un anticipo');
      expect(button(tester, 'Abbina').onPressed, isNull);
      await _tap(tester, 'Marta · Pizzeria di prova');
      expect(find.text('Resta aperto per ${_euro(9500)}.'), findsOneWidget);
      await _tap(tester, 'Abbina');
      final args = server.directCalls.single.$2;
      expect(args['advance_id'], 'advance-line-t1');
      expect(args['amount_cents'], 2500);
      expect(args['refund_line_id'], isNull);
      expect(find.text('Rimborso abbinato'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Classifica'), findsNothing);
      expect(
        find.text("Per l'anticipo a Marta · 5 dic · Pizzeria di prova"),
        findsOneWidget,
      );
      expect(find.text('Annulla prima il collegamento'), findsOneWidget);

      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annulla il rimborso'));
      await tester.pumpAndSettle();
      await _tap(tester, 'Annulla rimborso');
      expect(server.directCalls.last.$1, 'cancel_refund');
      expect(finance.repayments, isEmpty);
      expect(find.widgetWithText(FilledButton, 'Classifica'), findsOneWidget);
    });

    testWidgets('larger than what is left: the line is split, the rest an '
        'income with its category', (tester) async {
      final finance = _open(cents: 2000);
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 'in', server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Per un anticipo');
      await _tap(tester, 'Marta · Pizzeria di prova');
      expect(
        find.text(
          'La riga si divide: ${_euro(2000)} sono il rimborso, '
          '${_euro(500)} restano da classificare.',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Categoria del resto');
      await _tap(tester, 'Stipendio');
      await _tap(tester, 'Abbina');
      final args = server.directCalls.single.$2;
      expect(args['amount_cents'], 2000);
      expect(args['refund_line_id'], isNotNull);
      expect((args['rest']! as Map)['category_id'], salaryId);
      expect(find.text('2 righe'), findsOneWidget);
    });

    testWidgets('"Spesa prima dell\'inizio": a refund without a category, '
        'through the queue', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 'in', server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      expect(find.text('Nessun anticipo aperto'), findsOneWidget);
      await _tap(tester, "Spesa prima dell'inizio");
      expect(find.text('Categoria'), findsNothing);
      await _tap(tester, 'Classifica');
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      final op = server.calls.single.single;
      expect(op['kind'], 'refund');
      expect(op['category_id'], isNull);
      expect(op['excluded_from_budget'], isTrue);
    });

    testWidgets('without the network only "Spesa prima dell\'inizio"', (
      tester,
    ) async {
      final finance = _open();
      final server = FakeClassificationRemote(finance);
      await open(tester, finance, 'in', server: server);
      finance.error = const SocketException('offline');
      server.error = const SocketException('offline');
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Per un anticipo');
      await _tap(tester, 'Marta · Pizzeria di prova');
      await _tap(tester, 'Abbina');
      expect(find.text('Serve la connessione'), findsWidgets);
      expect(button(tester, 'Abbina').onPressed, isNull);
      await tester.tap(find.byTooltip('Indietro').last);
      await tester.pumpAndSettle();
      // "Per un anticipo" is off, the other cases go through the queue.
      await _tap(tester, 'Per un anticipo');
      expect(find.text('Che rimborso è?'), findsOneWidget);
      await _tap(tester, "Spesa prima dell'inizio");
      expect(button(tester, 'Classifica').onPressed, isNotNull);
    });
  });

  test('what is left, the advances made an expense, the ones not mine', () {
    final snapshot = snapshotOf(
      lines: [
        for (final id in ['a', 'b', 'c', 'd'])
          lineOf(
            id,
            transactionId: 't$id',
            cents: -8000,
            date: '2031-12-0${id.codeUnitAt(0) - 96}',
            kind: id == 'b' ? 'expense' : 'advance',
            paidBy: id == 'c' ? brunoId : annaId,
          ),
      ],
      shares: [
        shareOf('a', annaId, -8000),
        shareOf('c', brunoId, -8000),
        // Paid by the own member for Bruno.
        shareOf('d', brunoId, -8000),
      ],
      advances: [
        _advance('a'),
        _advance('b', writtenOff: true),
        _advance('c'),
        _advance('d'),
      ],
      repayments: const [
        CachedRepayment(advanceId: 'advance-a', lineId: 'r', amountCents: 3000),
      ],
    );
    expect(advanceOf(snapshot, 'b'), isNull);
    expect(residualOf(snapshot, snapshot.advances['b']!), 0);
    expect(
      [for (final one in openAdvances(snapshot)) (one.line.id, one.residual)],
      [('d', 8000), ('a', 5000)],
    );
    expect(refundOf(snapshot, 'r')!.advanceId, 'advance-a');
    expect(
      creditorsText(snapshot, [shareOf('d', brunoId, -8000)]).owed,
      'Dovrà ${_euro(8000)} a Bruno',
    );
    expect(
      creditorsText(snapshot, [shareOf('a', annaId, -8000)]).shared,
      'Solo a te',
    );
  });
}
