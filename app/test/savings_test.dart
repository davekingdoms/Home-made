import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/design/avatar_stack.dart';
import 'package:homemade/design/mini_month_columns.dart';
import 'package:homemade/design/month_columns.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/movement_link.dart'
    show linkedSnack, unlinkedSnack;
import 'package:homemade/features/finance/savings/link_saving_sheets.dart';
import 'package:homemade/features/finance/savings/piggy_bank_cards.dart';
import 'package:homemade/features/finance/savings/piggy_bank_form.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_bank_screen.dart';
import 'package:homemade/features/finance/savings/piggy_banks_screen.dart';
import 'package:homemade/features/finance/savings/put_aside_sheet.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show detailPath;
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/analysis_fakes.dart';
import 'helpers/design_harness.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';
import 'helpers/savings_fakes.dart';

/// A phone window tall enough for the whole screen.
const _tall = Size(400, 1800);

final _now = DateTime(2031, 11, 21, 12);
const _summary = '/finance/summary';

/// The text [text] with its amounts as the app writes them.
Finder _text(String text) => find.text(text.replaceAll(' €', '\u{a0}€'));

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(_text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _menu(WidgetTester tester, String item) async {
  await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
  await tester.pumpAndSettle();
  await _tap(tester, item);
}

Future<void> _type(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tester.tap(
      find.descendant(
        of: find.byType(NumericKeypad),
        matching: find.text(digit),
      ),
    );
  }
  await tester.pumpAndSettle();
}

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label).last);

/// Two savings, one still to classify and one expense, all invented.
FakeFinanceRemote _finances() => FakeFinanceRemote()
  ..addMovement(
    transactionOf(
      't1',
      cents: -10000,
      date: '2031-11-20',
      counterparty: 'Deposito Prova',
    ),
    kind: 'saving',
  )
  ..addMovement(
    transactionOf(
      't2',
      cents: 5000,
      date: '2031-11-12',
      counterparty: 'Rientro Prova',
      minute: 1,
    ),
    kind: 'saving',
  )
  ..addMovement(
    transactionOf(
      't3',
      cents: -3000,
      date: '2031-11-11',
      counterparty: 'Bottega Prova',
      minute: 2,
    ),
  );

Future<GoRouter> _open(
  WidgetTester tester,
  FakePiggyBanksRepository piggyBanks, {
  String location = piggyBanksPath,
  FakeFinanceRemote? finance,
}) => pumpApp(
  tester,
  location: location,
  now: _now,
  window: _tall,
  piggyBanks: piggyBanks,
  finance: finance ?? _finances(),
);

/// "Vacanze" with the saving `t1` of the own bank linked.
List<Map<String, Object?>> _withLink() => [
  bankRow(
    'vacanze',
    'Vacanze',
    members: const [annaId, brunoId],
    target: 300000,
    entries: [
      entryRow(
        'linked',
        member: annaId,
        cents: 10000,
        date: '2031-11-20',
        real: true,
        account: bankId,
        transaction: 't1',
        line: 'line-t1',
      ),
    ],
  ),
  ...boardBanks().skip(1),
];

void main() {
  setUpAll(loadAppFonts);

  group('the numbers', () {
    test('come from the answer of the server', () {
      final data = PiggyBanksData(_withLink());
      final bank = data.bank('vacanze')!;
      expect(bank.shared, isTrue);
      expect(bank.totalCents, 10000);
      expect(bank.centsOf(annaId), 10000);
      expect(bank.centsOf(brunoId), 0);
      expect(bank.entries.single.real, isTrue);
      expect(data.bankOfLine('line-t1'), bank);
      expect(data.bankOfLine('line-t2'), isNull);
      expect(data.active, hasLength(3));
      expect(data.archived.single.name, 'Bicicletta');
    });

    test('of the last three months up to a period', () {
      final bank = PiggyBanksData([
        bankRow(
          'b',
          'Prova',
          members: const [annaId],
          months: const [100, 200, 300, 400],
        ),
      ]).banks.single;
      List<int> until(DateTime end) => [
        for (final one in bank.monthsUpTo(end)) one.cents,
      ];
      expect(until(DateTime(2027, 9, 18)), [200, 300, 400]);
      expect(until(DateTime(2027, 7, 31)), [100, 200]);
      expect(until(DateTime(2027, 5, 31)), isEmpty);
    });
  });

  group('C4', () {
    testWidgets('shows the active ones, the archived ones on request', (
      tester,
    ) async {
      final router = await _open(
        tester,
        FakePiggyBanksRepository(boardBanks()),
      );
      expect(find.text('Vacanze'), findsOneWidget);
      expect(_text('1.200 di 3.000 €'), findsOneWidget);
      expect(_text('850 € accantonati'), findsOneWidget);
      expect(
        tester.widget<AvatarStack>(find.byType(AvatarStack)).semanticLabel,
        'Condiviso con Bruno',
      );
      expect(find.text('Bicicletta'), findsNothing);
      await _tap(tester, archivedPiggyBanksText(1));
      expect(find.text('Bicicletta'), findsOneWidget);
      await _tap(tester, 'Vacanze');
      expect(router.location, piggyBankPath('vacanze'));
    });

    testWidgets('without piggy banks offers to create one', (tester) async {
      final router = await _open(tester, FakePiggyBanksRepository());
      expect(find.text(noPiggyBanksTitle), findsOneWidget);
      expect(find.text(newPiggyBankLabel), findsNothing);
      await _tap(tester, createPiggyBankLabel);
      expect(router.location, newPiggyBankPath);
    });

    testWidgets('offline has nothing to show and nothing to create', (
      tester,
    ) async {
      await _open(
        tester,
        FakePiggyBanksRepository()..error = TimeoutException('no answer'),
      );
      expect(find.text(offlineText), findsOneWidget);
      expect(find.text(createPiggyBankLabel), findsNothing);
      expect(find.text(noPiggyBanksTitle), findsNothing);
    });
  });

  group('C4.2', () {
    testWidgets('creates one with a target and a member', (tester) async {
      final piggyBanks = FakePiggyBanksRepository();
      final router = await _open(
        tester,
        piggyBanks,
        location: newPiggyBankPath,
      );
      expect(_button(tester, createLabel).onPressed, isNull);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), ' Vacanze ');
      await tester.enterText(fields.at(1), '3000,50');
      await _tap(tester, 'Bruno');
      await _tap(tester, createLabel);
      expect(piggyBanks.writes.single, {
        'save': 'Vacanze',
        'version': null,
        'target': 300050,
        'members': [brunoId],
      });
      expect(router.location, startsWith('$piggyBanksPath/'));
      expect(router.location, isNot(newPiggyBankPath));
    });

    testWidgets('a target of zero does not save', (tester) async {
      await _open(
        tester,
        FakePiggyBanksRepository(),
        location: newPiggyBankPath,
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Vacanze');
      await tester.enterText(fields.at(1), '0');
      await tester.pump();
      expect(_button(tester, createLabel).onPressed, isNull);
    });

    testWidgets('alone does not ask for the members', (tester) async {
      await _open(
        tester,
        FakePiggyBanksRepository(),
        location: newPiggyBankPath,
        finance: FakeFinanceRemote(members: [member(annaId, 'Anna')]),
      );
      expect(find.text(piggyBankMembersLabel), findsNothing);
    });

    testWidgets('a failed save stays, with the reason', (tester) async {
      final piggyBanks = FakePiggyBanksRepository()
        ..writeError = TimeoutException('no answer');
      final router = await _open(
        tester,
        piggyBanks,
        location: newPiggyBankPath,
      );
      await tester.enterText(find.byType(TextField).first, 'Vacanze');
      await tester.pump();
      await _tap(tester, createLabel);
      expect(router.location, newPiggyBankPath);
      expect(find.text(piggyBanksNeedConnection), findsOneWidget);
    });
  });

  group('C4.1', () {
    Future<FakePiggyBanksRepository> open(
      WidgetTester tester, {
      String id = 'vacanze',
      List<Object?>? rows,
    }) async {
      final piggyBanks = FakePiggyBanksRepository(rows ?? boardBanks());
      await _open(tester, piggyBanks, location: piggyBankPath(id));
      return piggyBanks;
    }

    testWidgets('shows who put in how much and the history', (tester) async {
      await open(tester);
      expect(find.text(byMemberTitle), findsOneWidget);
      expect(_text('700,00 €'), findsOneWidget);
      expect(find.text('18 nov · accantonato · Banca Uno'), findsOneWidget);
      // Never the account of another member.
      expect(find.text('10 nov · versato'), findsOneWidget);
    });

    testWidgets('of one member alone has no parts', (tester) async {
      await open(tester, id: 'regali');
      expect(find.text(byMemberTitle), findsNothing);
      expect(find.text(historyTitle), findsOneWidget);
    });

    testWidgets('shared, with the money of one, has no parts', (tester) async {
      final rows = _withLink();
      (rows.first['by_member']! as List).add({
        'member_id': brunoId,
        'cents': 0,
      });
      await open(tester, rows: rows);
      expect(find.text(byMemberTitle), findsNothing);
      expect(_text('0,00 €'), findsNothing);
    });

    testWidgets('"Accantona" saves the amount on the usual account', (
      tester,
    ) async {
      final piggyBanks = await open(tester);
      await _tap(tester, putAsideLabel);
      expect(_button(tester, putAsideLabel).onPressed, isNull);
      await _type(tester, '200');
      await _tap(tester, putAsideLabel);
      expect(piggyBanks.writes.single, {
        'entry': null,
        'bank': 'vacanze',
        'account': bankId,
        'cents': 20000,
        'date': '2031-11-21',
      });
      expect(find.byType(PutAsideSheet), findsNothing);
      expect(find.text(savedPiggyBankSnack), findsOneWidget);
    });

    testWidgets('"Preleva" never takes out more than one put in', (
      tester,
    ) async {
      final piggyBanks = await open(tester);
      await _tap(tester, takeOutLabel);
      await _type(tester, '701');
      expect(find.text(tooMuchText(70000)), findsOneWidget);
      expect(_button(tester, takeOutLabel).onPressed, isNull);
      await tester.tap(find.bySemanticsLabel('Cancella'));
      await tester.pumpAndSettle();
      await _tap(tester, takeOutLabel);
      expect(piggyBanks.writes.single['cents'], -7000);
    });

    testWidgets('an own entry can change and go, the others not', (
      tester,
    ) async {
      final piggyBanks = await open(tester);
      await _tap(tester, '10 nov · versato');
      expect(find.byType(PutAsideSheet), findsNothing);
      await _tap(tester, '18 nov · accantonato · Banca Uno');
      expect(find.byType(PutAsideSheet), findsOneWidget);
      await _tap(tester, saveEntryLabel);
      expect(piggyBanks.writes.last, {
        'entry': 'e3',
        'bank': 'vacanze',
        'account': bankId,
        'cents': 20000,
        'date': '2031-11-18',
      });
      await _tap(tester, '18 nov · accantonato · Banca Uno');
      await _tap(tester, deleteEntryLabel);
      expect(find.text(deleteEntryQuestion), findsOneWidget);
      await _tap(tester, deleteEntryLabel);
      expect(piggyBanks.writes.last, {'delete': 'e3'});
      expect(find.byType(PutAsideSheet), findsNothing);
    });

    testWidgets('a linked movement opens its detail', (tester) async {
      final piggyBanks = FakePiggyBanksRepository(_withLink());
      final router = await _open(
        tester,
        piggyBanks,
        location: piggyBankPath('vacanze'),
      );
      await _tap(tester, '20 nov · versato · Banca Uno');
      expect(router.location, detailPath('t1'));
    });

    testWidgets('"Collega un movimento" lists only the savings left', (
      tester,
    ) async {
      final piggyBanks = await open(tester, rows: _withLink());
      await _tap(tester, linkMovementLabel);
      expect(find.text('Rientro Prova'), findsOneWidget);
      expect(find.text('Deposito Prova'), findsNothing);
      expect(find.text('Bottega Prova'), findsNothing);
      // What comes back from a deposit goes out of the piggy bank.
      expect(_text('−50,00 €'), findsOneWidget);
      await _tap(tester, 'Rientro Prova');
      expect(piggyBanks.writes.single, {'link': 'line-t2', 'bank': 'vacanze'});
      expect(find.byType(LinkSavingSheet), findsNothing);
    });

    testWidgets('"Collega un movimento" says when there is none', (
      tester,
    ) async {
      await _open(
        tester,
        FakePiggyBanksRepository(boardBanks()),
        location: piggyBankPath('vacanze'),
        finance: FakeFinanceRemote(),
      );
      await _tap(tester, linkMovementLabel);
      expect(find.text(noSavingsText), findsOneWidget);
    });

    testWidgets('"Modifica" changes the target and the members', (
      tester,
    ) async {
      final piggyBanks = await open(tester);
      await _menu(tester, editPiggyBankLabel);
      await tester.enterText(find.byType(TextField).at(1), '');
      await tester.tap(find.widgetWithText(FilterChip, 'Bruno'));
      await tester.pumpAndSettle();
      expect(find.text(removedMemberNote), findsOneWidget);
      await _tap(tester, savePiggyBankLabel);
      expect(piggyBanks.writes.single, {
        'save': 'Vacanze',
        'version': 1,
        'target': null,
        'members': [annaId],
      });
    });

    testWidgets('"Archivia", and an archived one comes back', (tester) async {
      final piggyBanks = await open(tester);
      await _menu(tester, archivePiggyBankLabel);
      expect(piggyBanks.writes.single, {
        'archive': 'vacanze',
        'archived': true,
      });
      expect(find.text(archivedPiggyBankSnack), findsOneWidget);
    });

    testWidgets('an archived one only comes back', (tester) async {
      final piggyBanks = await open(tester, id: 'bici');
      expect(find.text(archivedPiggyBankText), findsOneWidget);
      expect(find.text(putAsideLabel), findsNothing);
      expect(find.text(linkMovementLabel), findsNothing);
      await _tap(tester, '1° mag · accantonato · Banca Uno');
      expect(find.byType(PutAsideSheet), findsNothing);
      await _tap(tester, restorePiggyBankLabel);
      expect(piggyBanks.writes.single, {'archive': 'bici', 'archived': false});
    });

    testWidgets('a refusal says why', (tester) async {
      final piggyBanks = await open(tester)
        ..result = const OpResult(status: 'conflict', version: 3);
      await _menu(tester, archivePiggyBankLabel);
      expect(piggyBanks.writes, hasLength(1));
      expect(find.text(piggyBankConflict), findsOneWidget);
    });

    testWidgets('offline shows the last numbers, without changes', (
      tester,
    ) async {
      final piggyBanks = FakePiggyBanksRepository(boardBanks());
      final router = await _open(tester, piggyBanks);
      piggyBanks.error = TimeoutException('no answer');
      router.go(piggyBankPath('vacanze'));
      await tester.pumpAndSettle();
      expect(find.text(offlineText), findsOneWidget);
      expect(_text('700,00 €'), findsOneWidget);
      expect(_button(tester, putAsideLabel).onPressed, isNull);
      expect(_button(tester, takeOutLabel).onPressed, isNull);
    });
  });

  testWidgets('one just added waits for the read, then says if it is missing', (
    tester,
  ) async {
    final piggyBanks = FakePiggyBanksRepository();
    final router = await _open(tester, piggyBanks);
    piggyBanks.gate = Completer<void>();
    router.go(piggyBankPath('vacanze'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(piggyBankMissingTitle), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    piggyBanks.data = PiggyBanksData(boardBanks());
    piggyBanks.gate!.complete();
    await tester.pumpAndSettle();
    expect(_text('700,00 €'), findsOneWidget);

    piggyBanks.error = TimeoutException('no answer');
    router.go(piggyBankPath('altro'));
    await tester.pumpAndSettle();
    expect(find.text(readPiggyBanksFailedText), findsOneWidget);
  });

  group('E1', () {
    testWidgets('puts a saving in a piggy bank', (tester) async {
      final piggyBanks = FakePiggyBanksRepository(boardBanks());
      await _open(tester, piggyBanks, location: detailPath('t1'));
      expect(find.text(noPiggyBankChoice), findsOneWidget);
      piggyBanks.after = _withLink();
      await _tap(tester, piggyBankChoiceTitle);
      // Never an archived one.
      expect(find.text('Bicicletta'), findsNothing);
      await _tap(tester, 'Vacanze');
      expect(piggyBanks.writes.single, {'link': 'line-t1', 'bank': 'vacanze'});
      expect(find.text(linkedSnack), findsOneWidget);
      expect(find.text('Vacanze'), findsOneWidget);

      piggyBanks.after = boardBanks();
      await _tap(tester, piggyBankChoiceTitle);
      await _tap(tester, noPiggyBankChoice);
      expect(piggyBanks.writes.last, {'link': 'line-t1', 'bank': null});
      expect(find.text(unlinkedSnack), findsOneWidget);
    });

    testWidgets('has no row without piggy banks or on another kind', (
      tester,
    ) async {
      final piggyBanks = FakePiggyBanksRepository();
      final router = await _open(
        tester,
        piggyBanks,
        location: detailPath('t1'),
      );
      expect(piggyBanks.reads, isNotEmpty);
      expect(find.text(piggyBankChoiceTitle), findsNothing);
      router.go(detailPath('t3'));
      await tester.pumpAndSettle();
      expect(find.text(piggyBankChoiceTitle), findsNothing);
    });
  });

  group('the card of C1', () {
    testWidgets('has the first three', (tester) async {
      final router = await _open(
        tester,
        FakePiggyBanksRepository(boardBanks()),
        location: _summary,
      );
      expect(find.byType(PiggyBanksCard), findsOneWidget);
      expect(find.text('Regali di Natale'), findsOneWidget);
      expect(find.text('Bicicletta'), findsNothing);
      await _tap(tester, allPiggyBanksLabel);
      expect(router.location, piggyBanksPath);
    });

    testWidgets('without piggy banks says how to start', (tester) async {
      final router = await _open(
        tester,
        FakePiggyBanksRepository(),
        location: _summary,
      );
      expect(find.text(emptyPiggyBanksText), findsOneWidget);
      expect(find.text(allPiggyBanksLabel), findsNothing);
      await _tap(tester, createPiggyBankLabel);
      expect(router.location, newPiggyBankPath);
    });

    testWidgets('is missing when they were never read', (tester) async {
      await _open(
        tester,
        FakePiggyBanksRepository()..error = TimeoutException('no answer'),
        location: _summary,
      );
      expect(find.byType(PiggyBanksCard), findsNothing);
    });
  });

  testWidgets('the card of G1 follows the view', (tester) async {
    final router = await pumpApp(
      tester,
      location: analysisPath,
      now: analysisNow,
      window: const Size(400, 3000),
      piggyBanks: FakePiggyBanksRepository(boardBanks()),
    );
    expect(find.text(sharedPiggyBanksTitle), findsOneWidget);
    expect(find.text('Vacanze'), findsOneWidget);
    expect(find.text('Regali di Natale'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('$monthEndLabel: lug 600,00')),
      findsOneWidget,
    );
    await _tap(tester, 'Personale');
    expect(find.text(ownPiggyBanksTitle), findsOneWidget);
    expect(find.text('Vacanze'), findsNothing);
    await _tap(tester, 'Regali di Natale');
    expect(router.location, piggyBankPath('regali'));
  });

  testWidgets('the small columns say their amounts', (tester) async {
    await pumpInTheme(
      tester,
      (AppPalette.teal, Brightness.dark),
      const MiniMonthColumns([
        MonthColumn(value: 0, amount: '0 euro', label: 'ago'),
        MonthColumn(value: 100, amount: '1 euro', label: 'set'),
      ], semanticLabel: 'A fine mese'),
    );
    expect(
      find.bySemanticsLabel('A fine mese: ago 0 euro, set 1 euro'),
      findsOneWidget,
    );
  });
}
