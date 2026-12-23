import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 12, 6, 9, 40);
const _people = '/settings/finance/people';

String _euro(int cents) => Money(cents).format();

/// An advance of 80,00 € for Marta, shared with Bruno, paid by Anna on
/// [date]; two inflows, the latest of 25,00 €, the other of 100,00 €.
FakeFinanceRemote _finances({
  String date = '2031-12-01',
  String? category = groceryId,
  bool alone = false,
}) {
  final finance = FakeFinanceRemote(unclassified: 2)
    ..addMovement(
      transactionOf(
        't1',
        cents: -8000,
        date: date,
        counterparty: 'Pizzeria di prova',
      ),
      kind: 'advance',
      categoryId: category,
    )
    ..addMovement(
      transactionOf(
        'in',
        cents: 2500,
        date: '2031-12-05',
        counterparty: 'Marta Esempio',
        minute: 4,
      ),
    )
    ..addMovement(
      transactionOf(
        'big',
        cents: 10000,
        date: '2031-12-04',
        counterparty: 'Bonifico di prova',
        minute: 3,
      ),
    );
  finance.shares
    ..removeWhere((share) => share.lineId == 'line-t1')
    ..addAll([
      if (alone)
        shareOf('line-t1', annaId, -8000)
      else ...[
        shareOf('line-t1', annaId, -4000),
        shareOf('line-t1', brunoId, -4000),
      ],
    ]);
  finance.contacts.addAll(const [
    CachedContact(id: 'marta', name: 'Marta', archived: false),
    CachedContact(id: 'livia', name: 'Livia', archived: false),
  ]);
  finance.advances.add(
    const CachedAdvance(
      id: 'advance-line-t1',
      lineId: 'line-t1',
      contactId: 'marta',
      contactName: 'Marta',
      expectedCents: 8000,
      writtenOff: false,
      version: 3,
    ),
  );
  return finance;
}

/// [cents] of the advance already back, half for Bruno.
void _back(FakeFinanceRemote finance, int cents) {
  finance
    ..addMovement(
      transactionOf(
        'r1',
        cents: cents,
        date: '2031-12-03',
        counterparty: 'Marta Esempio',
      ),
      kind: 'refund',
    )
    ..shares.removeWhere((share) => share.lineId == 'line-r1')
    ..shares.addAll([
      shareOf('line-r1', annaId, cents ~/ 2),
      shareOf('line-r1', brunoId, cents ~/ 2),
    ])
    ..repayments.add(
      CachedRepayment(
        advanceId: 'advance-line-t1',
        lineId: 'line-r1',
        amountCents: cents,
      ),
    );
}

SummaryData _alone() =>
    summaryData(members: const [memberAnna], balances: {memberAnna.id: 0});

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String digits) async {
  for (final char in digits.split('')) {
    await tester.tap(find.bySemanticsLabel(char).last);
    await tester.pump();
  }
}

void main() {
  Future<List<String>> open(
    WidgetTester tester,
    String location,
    FakeFinanceRemote finance, {
    FakeClassificationRemote? server,
    SummaryData? summary,
    Size window = const Size(390, 1600),
  }) async {
    final shared = <String>[];
    await pumpApp(
      tester,
      location: location,
      now: _now,
      window: window,
      finance: finance,
      classification: server ?? FakeClassificationRemote(finance),
      summary: FakeSummaryRepository(summary ?? summaryData()),
      sharedTexts: shared,
    );
    await tester.pumpAndSettle();
    return shared;
  }

  group('texts', () {
    test('say since when', () {
      expect(sinceText(0), 'da oggi');
      expect(sinceText(1), 'da ieri');
      expect(sinceText(23), 'da 23 giorni');
    });

    test('count the advances that wait', () {
      expect(oldAdvancesTitle(1), '1 anticipo in sospeso da più di 30 giorni');
      expect(oldAdvancesTitle(3), '3 anticipi in sospeso da più di 30 giorni');
    });
  });

  group('Saldi (C2)', () {
    testWidgets('a row for each open advance, with the own part', (
      tester,
    ) async {
      final finance = _finances();
      _back(finance, 4000);
      await open(tester, balancesPath, finance);
      expect(find.text(externalPeopleTitle), findsOneWidget);
      expect(
        find.textContaining('Ti deve ${_euro(2000)} di ${_euro(4000)}'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Condiviso con Bruno · da 5 giorni'),
        findsOneWidget,
      );
      await _tap(tester, 'Marta');
      expect(find.byType(ExternalPersonScreen), findsOneWidget);
    });

    testWidgets('no section without open advances', (tester) async {
      final finance = _finances();
      _back(finance, 8000);
      await open(tester, balancesPath, finance);
      expect(find.text(externalPeopleTitle), findsNothing);
    });

    testWidgets('not for who gets nothing back', (tester) async {
      final finance = _finances();
      finance.shares
        ..removeWhere((share) => share.lineId == 'line-t1')
        ..add(shareOf('line-t1', brunoId, -8000));
      await open(tester, balancesPath, finance);
      expect(find.text(externalPeopleTitle), findsNothing);
    });

    testWidgets('alone: only the external people', (tester) async {
      await open(
        tester,
        balancesPath,
        _finances(alone: true),
        summary: _alone(),
      );
      expect(find.textContaining('Solo a te · da 5 giorni'), findsOneWidget);
      expect(find.text('Membri'), findsNothing);
      expect(find.byType(SettlementCard), findsNothing);
    });
  });

  group('Riepilogo (C1)', () {
    testWidgets('the notice only after 30 days, to Saldi', (tester) async {
      // 6 November to 6 December: 30 days, not more.
      await open(tester, summaryPath, _finances(date: '2031-11-06'));
      expect(find.text(oldAdvancesTitle(1)), findsNothing);
    });

    testWidgets('31 days: the notice opens Saldi', (tester) async {
      await open(tester, summaryPath, _finances(date: '2031-11-05'));
      await _tap(tester, oldAdvancesTitle(1));
      expect(find.text(externalPeopleTitle), findsOneWidget);
    });

    testWidgets('alone: the row "Anticipi" opens Saldi', (tester) async {
      await open(
        tester,
        summaryPath,
        _finances(alone: true),
        summary: _alone(),
      );
      expect(find.text('Marta ti deve ${_euro(8000)}'), findsOneWidget);
      await _tap(tester, 'Anticipi');
      expect(find.text(externalPeopleTitle), findsOneWidget);
    });

    testWidgets('with other members no row "Anticipi"', (tester) async {
      await open(tester, summaryPath, _finances());
      expect(find.text('Anticipi'), findsNothing);
    });
  });

  group('Dettaglio persona (C3)', () {
    testWidgets('open and closed advances', (tester) async {
      final finance = _finances();
      _back(finance, 4000);
      await open(tester, personPath('marta'), finance);
      expect(find.text('Ti deve ${_euro(2000)}'), findsOneWidget);
      expect(
        find.text(
          '1° dic · tua parte ${_euro(4000)} · rimborsati ${_euro(2000)}',
        ),
        findsOneWidget,
      );
      expect(find.text(closedAdvancesTitle), findsNothing);

      finance.repayments.clear();
      _back(finance, 8000);
      await tester.fling(
        find.byType(ListView).last,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text(noOpenAdvancesText), findsOneWidget);
      expect(
        find.text('1° dic · condiviso con Bruno · rimborsato il 3 dic'),
        findsOneWidget,
      );
    });

    testWidgets('a person without advances', (tester) async {
      await open(tester, personPath('livia'), _finances());
      expect(find.text('Nessun anticipo con Livia.'), findsOneWidget);
    });

    testWidgets('the person of another member keeps the name copied', (
      tester,
    ) async {
      final finance = _finances()..contacts.clear();
      await open(tester, personPath('marta'), finance);
      expect(find.text('Marta'), findsOneWidget);
      expect(find.text(repaidLabel), findsOneWidget);
    });

    testWidgets('a tap opens the movement', (tester) async {
      await open(tester, personPath('marta'), _finances());
      await _tap(tester, 'Pizzeria di prova');
      expect(find.text('Rimborsabile da terzi'), findsOneWidget);
    });

    testWidgets('"Invia promemoria" shares the text', (tester) async {
      final shared = await open(tester, personPath('marta'), _finances());
      await _tap(tester, reminderLabel);
      expect(
        shared.single,
        'Ciao Marta, ti ricordo i ${_euro(4000)} per Pizzeria di prova del '
        '1° dic. Grazie!',
      );
    });

    testWidgets('an inflow smaller than what is left: it stays open', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, repaidLabel);
      await _tap(tester, 'Marta Esempio · ${_euro(2500)}');
      expect(find.text('Resta aperto per ${_euro(5500)}.'), findsOneWidget);
      await _tap(tester, 'Conferma');
      final (name, args) = server.directCalls.single;
      expect(name, 'link_refund');
      expect(args['line_id'], 'line-in');
      expect(args['amount_cents'], 2500);
      expect(args['refund_line_id'], isNull);
      expect(find.text('Rimborso segnato'), findsOneWidget);
      expect(find.text('Ti deve ${_euro(2750)}'), findsOneWidget);
    });

    testWidgets('a larger inflow is split', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, repaidLabel);
      await _tap(tester, 'Bonifico di prova · ${_euro(10000)}');
      expect(
        find.text(
          'La riga si divide: ${_euro(8000)} sono il rimborso, '
          '${_euro(2000)} restano da classificare.',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Conferma');
      final args = server.directCalls.single.$2;
      expect(args['amount_cents'], 8000);
      expect(args['refund_line_id'], isNotNull);
      expect(find.text(noOpenAdvancesText), findsOneWidget);
    });

    testWidgets('"Ricevuto in contanti", a part, today', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, repaidLabel);
      await _tap(tester, _euro(8000));
      await _type(tester, '30');
      await _tap(tester, 'Fatto');
      await _tap(tester, 'Ricevuto in contanti');
      await _tap(tester, 'Conferma');
      final (name, args) = server.directCalls.single;
      expect(name, 'save_cash_refund');
      expect(args['advance_id'], 'advance-line-t1');
      expect(args['amount_cents'], 3000);
      expect(args['movement_date'], '2031-12-06');
      expect(find.text('Ti deve ${_euro(2500)}'), findsOneWidget);
    });

    testWidgets('a refusal stays in the sheet, the same id goes again', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      server.directAnswers['save_cash_refund'] = [
        const OpResult(status: 'error', error: 'account_not_allowed'),
      ];
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, repaidLabel);
      await _tap(tester, 'Ricevuto in contanti');
      await _tap(tester, 'Conferma');
      expect(find.text('Il conto Contanti non è disponibile'), findsOneWidget);
      await _tap(tester, 'Conferma');
      expect(server.directCalls, hasLength(2));
      expect(
        server.directCalls.last.$2['id'],
        server.directCalls.first.$2['id'],
      );
    });

    testWidgets('"Trasforma in spesa": the red confirmation, then closed', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, writeOffLabel);
      expect(server.directCalls, isEmpty);
      await _tap(tester, writeOffAction);
      final (name, args) = server.directCalls.single;
      expect(name, 'write_off_advance');
      expect(args['version'], 3);
      expect(args['category_id'], groceryId);
      expect(find.text(writtenOffSnack), findsOneWidget);
      expect(
        find.text('1° dic · condiviso con Bruno · trasformato in spesa'),
        findsOneWidget,
      );
    });

    testWidgets('"Trasforma in spesa" asks for the category if missing', (
      tester,
    ) async {
      final finance = _finances(category: null);
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, writeOffLabel);
      expect(find.text(writeOffTitle), findsNothing);
      expect(find.text('Cerca categoria'), findsOneWidget);
    });

    testWidgets('after a refund only who paid makes it an expense', (
      tester,
    ) async {
      final finance = _finances();
      _back(finance, 4000);
      finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
        paidByMemberId: brunoId,
      );
      await open(tester, personPath('marta'), finance);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, writeOffLabel),
            )
            .onPressed,
        isNull,
      );
      expect(find.textContaining('solo chi ha pagato'), findsOneWidget);
    });

    testWidgets('large text on a small phone does not overflow', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final finance = _finances();
      _back(finance, 4000);
      await open(
        tester,
        personPath('marta'),
        finance,
        window: const Size(360, 640),
      );
      expect(tester.takeException(), isNull);
      await _tap(tester, repaidLabel);
      expect(tester.takeException(), isNull);
    });
  });

  group('Rubrica (I8)', () {
    testWidgets('a new person', (tester) async {
      final finance = _finances();
      await open(tester, _people, finance);
      await _tap(tester, 'Nuova persona');
      await tester.enterText(find.byType(TextField), 'Dario');
      await tester.pump();
      await _tap(tester, 'Aggiungi');
      expect(find.text('Dario'), findsOneWidget);
    });

    testWidgets('a new name, also on the advances', (tester) async {
      final finance = _finances();
      await open(tester, _people, finance);
      await _tap(tester, 'Marta');
      await _tap(tester, 'Rinomina');
      await tester.enterText(find.byType(TextField), 'Marta B');
      await _tap(tester, 'Salva');
      expect(find.text('Marta B'), findsOneWidget);
      expect(finance.advances.single.contactName, 'Marta B');
    });

    testWidgets('archive and bring back', (tester) async {
      final finance = _finances();
      await open(tester, _people, finance);
      await _tap(tester, 'Livia');
      await _tap(tester, 'Archivia');
      expect(find.text('Archiviate'), findsOneWidget);
      await _tap(tester, 'Livia');
      await _tap(tester, 'Ripristina');
      expect(find.text('Archiviate'), findsNothing);
      expect(finance.contacts.any((one) => one.archived), isFalse);
    });

    testWidgets('"Unisci doppioni": the advances go to who stays', (
      tester,
    ) async {
      final finance = _finances();
      await open(tester, _people, finance);
      await _tap(tester, 'Marta');
      await _tap(tester, 'Unisci doppioni');
      await _tap(tester, 'Livia');
      expect(finance.advances.single.contactId, 'marta');
      await _tap(tester, 'Unisci');
      expect(finance.advances.single.contactId, 'livia');
      expect(
        finance.contacts.firstWhere((one) => one.id == 'marta').archived,
        isTrue,
      );
    });

    testWidgets('I1 has its row', (tester) async {
      await open(tester, '/settings', _finances());
      await _tap(tester, 'Rubrica');
      expect(find.text('Persone'), findsOneWidget);
    });
  });
}
