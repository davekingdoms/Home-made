import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/movement_shortcuts.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The time of the device, after the start of the invented household.
final _now = DateTime(2031, 12, 6, 9, 40);

const _cashId = 'cash';

/// The accounts of Anna, with the cash.
List<CachedAccount> _accounts() => [
  ...ownAccounts(),
  const CachedAccount(
    id: _cashId,
    kind: 'cash',
    displayName: 'Contanti',
    archived: false,
  ),
];

/// An invented expense of 24,00 € at "Bar Esempio", classified.
FakeFinanceRemote _finances() =>
    FakeFinanceRemote(unclassified: 0, accounts: _accounts());

/// A movement of the bank of Anna merged with an expense Bruno entered.
void _merged(FakeFinanceRemote finance) {
  finance
    ..addMovement(
      transactionOf(
        'bank-1',
        cents: -2400,
        date: '2031-12-04',
        counterparty: 'Bar Esempio',
      ),
      kind: 'expense',
      categoryId: groceryId,
    )
    ..transactions['manual-1'] =
        transactionOf(
          'manual-1',
          cents: -2400,
          date: '2031-12-03',
          accountId: null,
          source: 'manual',
          deletedAt: serverTime(5),
        ).copyWith(
          enteredByMemberId: const Value(brunoId),
          createdAt: serverTime(0, base: DateTime.utc(2031, 12, 3, 18)),
        )
    ..merges.add(
      CachedMerge(
        bankTransactionId: 'bank-1',
        manualTransactionId: 'manual-1',
        enteredByMemberId: brunoId,
        enteredAt: serverTime(0, base: DateTime.utc(2031, 12, 3, 18)),
      ),
    );
}

/// An expense without account: [paidBy] paid it, [enteredBy] entered it.
void _withoutAccount(
  FakeFinanceRemote finance, {
  required String paidBy,
  required String enteredBy,
}) => finance.addMovement(
  transactionOf(
    'manual-2',
    cents: -5890,
    date: '2031-12-05',
    counterparty: 'Tende Esempio',
    accountId: null,
    source: 'manual',
    paidBy: paidBy,
  ).copyWith(enteredByMemberId: Value(enteredBy)),
  kind: 'expense',
  categoryId: groceryId,
);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Altre azioni'));
  await tester.pumpAndSettle();
}

/// The merge with the movements of the bank, "Pagato da" and the date of
/// the manual movements in E1, and the shortcuts of the icon
/// (`docs/spec/inserimento.md`). Invented data only.
void main() {
  usePhoneWindow();

  group('cache', () {
    test('the merges come with the basics and are read again whole', () async {
      final finance = _finances();
      _merged(finance);
      final cache = FinanceCache(FinanceDatabase(NativeDatabase.memory()));
      addTearDown(cache.close);
      final now = DateTime.utc(2031, 12, 6, 9, 40);

      await cache.update(finance, now);
      var snapshot = (await cache.read())!;
      expect(snapshot.merges.keys, {'bank-1'});
      expect(snapshot.merges['bank-1']!.enteredByMemberId, brunoId);
      // The manual movement is deleted: it is not a movement of the list.
      expect(snapshot.transactions.containsKey('manual-1'), isFalse);

      finance.merges.clear();
      await cache.update(finance, now);
      snapshot = (await cache.read())!;
      expect(snapshot.merges, isEmpty);
    });
  });

  group('E1 of a merged movement', () {
    testWidgets('"Unita", who entered it, and "Non è la stessa spesa"', (
      tester,
    ) async {
      final finance = _finances();
      _merged(finance);
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: detailPath('bank-1'),
        now: _now,
        finance: finance,
        classification: server,
      );
      expect(find.text(mergedLabel), findsOneWidget);
      expect(find.text('Inserita a mano da Bruno · 3 dic'), findsOneWidget);

      await _openMenu(tester);
      await _tap(tester, separateLabel);
      expect(find.text(separateTitle), findsOneWidget);
      expect(find.text(separateText('Bruno')), findsOneWidget);
      await _tap(tester, separateAction);

      expect(server.directCalls.map((call) => call.$1), [
        'separate_manual_movement',
      ]);
      expect(find.text(separatedSnack), findsOneWidget);
      expect(find.text(mergedLabel), findsNothing);
      expect(find.text('Da classificare'), findsWidgets);
    });

    testWidgets('a movement of the bank not merged has neither', (
      tester,
    ) async {
      final finance = _finances()
        ..addMovement(
          transactionOf('bank-2', cents: -900, date: '2031-12-04'),
          kind: 'expense',
          categoryId: groceryId,
        );
      await pumpApp(
        tester,
        location: detailPath('bank-2'),
        now: _now,
        finance: finance,
      );
      expect(find.text(mergedLabel), findsNothing);
      await _openMenu(tester);
      expect(find.text(separateLabel), findsNothing);
      expect(find.text(moveToCashLabel), findsNothing);
    });
  });

  group('E1 of an expense without account', () {
    testWidgets('who paid sees who entered it and moves it on the cash, '
        'with "Annulla"', (tester) async {
      final finance = _finances();
      _withoutAccount(finance, paidBy: annaId, enteredBy: brunoId);
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: detailPath('manual-2'),
        now: _now,
        finance: finance,
        classification: server,
      );
      expect(find.textContaining(enteredByText('Bruno')), findsOneWidget);
      expect(find.textContaining('Pagata da'), findsNothing);

      await _openMenu(tester);
      await _tap(tester, moveToCashLabel);
      expect(server.directCalls.map((call) => call.$1), [
        'move_manual_to_cash',
      ]);
      expect(finance.transactions['manual-2']!.accountId, _cashId);
      expect(find.text(movedToCashSnack), findsOneWidget);
      expect(find.textContaining('Contanti'), findsWidgets);

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(server.directCalls.last.$1, 'clear_manual_account');
      expect(finance.transactions['manual-2']!.accountId, isNull);
    });

    testWidgets('who entered it sees who paid, and cannot move it', (
      tester,
    ) async {
      final finance = _finances();
      _withoutAccount(finance, paidBy: brunoId, enteredBy: annaId);
      await pumpApp(
        tester,
        location: detailPath('manual-2'),
        now: _now,
        finance: finance,
      );
      expect(find.text('Pagata da Bruno'), findsOneWidget);
      expect(find.textContaining('Inserita da'), findsNothing);

      await _openMenu(tester);
      expect(find.text(moveToCashLabel), findsNothing);
      expect(find.text('Cambia la data'), findsOneWidget);
      // In the menu and, further down, under the lines.
      expect(find.text(deleteLabel), findsWidgets);
    });

    testWidgets('it is deleted from the button under its lines', (
      tester,
    ) async {
      final finance = _finances();
      _withoutAccount(finance, paidBy: annaId, enteredBy: annaId);
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: detailPath('manual-2'),
        now: _now,
        finance: finance,
        classification: server,
      );
      final button = find.byKey(const ValueKey('delete-movement'));
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text(deleteTitle), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, deleteLabel));
      await tester.pumpAndSettle();
      expect(server.directCalls.last.$1, 'delete_manual_movement');
      expect(find.text(deletedSnack), findsOneWidget);
    });

    testWidgets('a movement of the bank has no button to delete it', (
      tester,
    ) async {
      final finance = _finances();
      _merged(finance);
      await pumpApp(
        tester,
        location: detailPath('bank-1'),
        now: _now,
        finance: finance,
      );
      expect(find.byKey(const ValueKey('delete-movement')), findsNothing);
    });
  });

  group('date of a manual movement', () {
    testWidgets('it changes without a confirmation', (tester) async {
      final finance = _finances()
        ..addMovement(
          transactionOf(
            'manual-3',
            cents: -1250,
            date: '2031-12-05',
            accountId: _cashId,
            source: 'manual',
          ).copyWith(enteredByMemberId: const Value(annaId)),
          kind: 'expense',
          categoryId: groceryId,
        );
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: detailPath('manual-3'),
        now: _now,
        finance: finance,
        classification: server,
      );
      await _openMenu(tester);
      await _tap(tester, 'Cambia la data');
      await tester.tap(find.text('4'));
      await tester.pumpAndSettle();
      await _tap(tester, 'OK');

      expect(find.text('Cambiare la data?'), findsNothing);
      expect(server.directCalls.single.$1, 'set_movement_date');
      expect(server.directCalls.single.$2['date'], '2031-12-04');
      expect(finance.transactions['manual-3']!.movementDate, '2031-12-04');
    });
  });

  group('shortcuts of the icon', () {
    testWidgets('they are set at the start and open F2 on their kind', (
      tester,
    ) async {
      final shortcuts = FakeAppShortcuts();
      await pumpApp(
        tester,
        now: _now,
        finance: _finances(),
        shortcuts: shortcuts,
      );
      expect(shortcuts.shortcuts.map((shortcut) => shortcut.title), [
        'Spesa in contanti',
        'Entrata',
      ]);
      expect(
        shortcuts.shortcuts.map((shortcut) => shortcutPath(shortcut.type)),
        ['/finance/new/expense', '/finance/new/income'],
      );

      shortcuts.choose('new_income');
      await tester.pumpAndSettle();
      expect(find.byType(NewMovementScreen), findsOneWidget);
      final segments = tester.widget<SegmentedButton<MovementKind>>(
        find.byType(SegmentedButton<MovementKind>),
      );
      expect(segments.selected, {MovementKind.income});

      // Back goes to the hub.
      await tester.tap(find.byTooltip('Chiudi'));
      await tester.pumpAndSettle();
      expect(find.byType(NewMovementScreen), findsNothing);
    });

    testWidgets('an unknown shortcut does nothing', (tester) async {
      final shortcuts = FakeAppShortcuts();
      await pumpApp(
        tester,
        now: _now,
        finance: _finances(),
        shortcuts: shortcuts,
      );
      shortcuts.choose('new_transfer');
      await tester.pumpAndSettle();
      expect(find.byType(NewMovementScreen), findsNothing);
    });

    testWidgets('before the start of the household F2 does not open', (
      tester,
    ) async {
      final shortcuts = FakeAppShortcuts();
      await pumpApp(
        tester,
        now: DateTime(2031, 2, 20, 9),
        finance: _finances(),
        shortcuts: shortcuts,
      );
      shortcuts.choose('new_expense');
      await tester.pumpAndSettle();
      expect(find.byType(NewMovementScreen), findsNothing);
      expect(find.textContaining('La casa parte il 1° mar'), findsOneWidget);
    });
  });
}
