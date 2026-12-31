import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/cash_count_sheet.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:homemade/features/finance/manual_entry/queued_movement_view.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/amount_input.dart';
import 'helpers/bank_fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The time of the device, after the start of the invented household.
final _now = DateTime(2031, 12, 6, 9, 40);

const _cashId = 'cash';
const _differenceOut = 'category-difference-out';
const _differenceIn = 'category-difference-in';

/// Banca Uno, Carta Uno, PayPal and the cash of Anna; the categories with
/// the two Differenza di cassa.
FakeFinanceRemote _finances() => FakeFinanceRemote(
  unclassified: 0,
  accounts: [
    ...ownAccounts(),
    const CachedAccount(
      id: _cashId,
      kind: 'cash',
      displayName: 'Contanti',
      archived: false,
    ),
  ],
  categories: [
    ...someCategories(),
    categoryOf(
      _differenceOut,
      'Differenza di cassa',
    ).copyWith(systemKey: const Value('cash_difference')),
    categoryOf(
      _differenceIn,
      'Differenza di cassa',
      kind: 'income',
    ).copyWith(systemKey: const Value('cash_difference')),
  ],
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

void main() {
  usePhoneWindow();

  group('F2', () {
    testWidgets('an expense on the cash is saved with the network', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/finance/new/expense',
        now: _now,
        finance: finance,
        classification: server,
      );
      expect(find.text(newMovementTitle), findsOneWidget);
      expect(find.text('Contanti'), findsOneWidget);
      // "Salva" waits for the amount and the category.
      final save = find.widgetWithText(FilledButton, saveLabel);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await typeAmount(tester, '12,50');
      expect(amountTyped(tester), '12,50');
      await _chooseGrocery(tester);
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await tester.pumpAndSettle();
      final call = server.movementCalls.single;
      expect(call['kind'], 'expense');
      expect(call['amount_cents'], 1250);
      expect(call['account_id'], _cashId);
      expect(call['category_id'], groceryId);
      expect(call['movement_date'], '2031-12-06');
      expect(call.containsKey('movement_time'), isFalse);
      expect(call['shares'], {'mode': 'payer_only'});
      expect(find.text(savedSnack), findsOneWidget);
      expect(find.byType(NewMovementScreen), findsNothing);
    });

    testWidgets('the time is optional, typed with the keyboard', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/finance/new/expense',
        now: _now,
        finance: finance,
        classification: server,
      );
      await typeAmount(tester, '5');
      await _chooseGrocery(tester);
      await tester.ensureVisible(find.text(timeTitle));
      await tester.pumpAndSettle();
      await _tap(tester, timeTitle);
      await tester.enterText(find.byType(TextField).last, '830');
      await _tap(tester, 'Salva');
      expect(find.text('08:30'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, saveLabel));
      await tester.pumpAndSettle();
      expect(server.movementCalls.single['movement_time'], '08:30');
    });

    testWidgets('"Salva e nuovo" keeps F2 open and empties the amount', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/finance/new/expense',
        now: _now,
        finance: finance,
        classification: server,
      );
      await typeAmount(tester, '5');
      await _chooseGrocery(tester);
      // The back of Android closes the keyboard and leaves the focus.
      await tester.tap(amountInput());
      await tester.pumpAndSettle();
      tester.testTextInput.hide();
      await _tap(tester, saveAndNewLabel);
      expect(tester.testTextInput.isVisible, isTrue);

      expect(server.movementCalls, hasLength(1));
      expect(find.byType(NewMovementScreen), findsOneWidget);
      expect(amountTyped(tester), '');
      expect(find.text(chooseValue), findsOneWidget);
      expect(find.text(savedSnack), findsOneWidget);
    });

    testWidgets('a refusal of the server keeps F2 open with its data', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..movementAnswers.add(
          const OpResult(status: 'error', error: 'movement_before_start_date'),
        );
      await pumpApp(
        tester,
        location: '/finance/new/expense',
        now: _now,
        finance: finance,
        classification: server,
      );
      await typeAmount(tester, '5');
      await _chooseGrocery(tester);
      await _tap(tester, saveLabel);

      expect(find.text('La data è prima del tuo inizio'), findsOneWidget);
      expect(find.byType(NewMovementScreen), findsOneWidget);
      expect(find.text('Cibo › Alimentari'), findsOneWidget);
    });

    testWidgets('offline it is saved on the device and shows "Da inviare"; '
        'its E1 deletes it from the queue', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..error = const SocketException('offline');
      await pumpApp(
        tester,
        location: '/finance/transactions',
        now: _now,
        finance: finance,
        classification: server,
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await typeAmount(tester, '5');
      await _chooseGrocery(tester);
      await _tap(tester, saveLabel);
      expect(find.text(queuedSnack), findsOneWidget);

      // Without a description the row shows the category.
      await _tap(tester, 'Tutti');
      expect(find.text(unsentLabel), findsOneWidget);
      await _tap(tester, 'Alimentari');
      expect(find.byType(QueuedMovementView), findsOneWidget);
      expect(find.text(unsentNote), findsOneWidget);

      await _tap(tester, deleteLabel);
      expect(find.text(deleteQueuedText), findsOneWidget);
      await _tap(tester, deleteLabel);
      expect(find.byType(QueuedMovementView), findsNothing);
      expect(find.text(unsentLabel), findsNothing);
    });

    testWidgets('"Pagato da" another member: no account, and the note', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/finance/new/expense',
        now: _now,
        finance: finance,
        classification: server,
      );
      await typeAmount(tester, '24');
      await _chooseGrocery(tester);
      await _tap(tester, payerTitle);
      expect(find.textContaining(payerNote), findsOneWidget);
      await _tap(tester, 'Bruno');

      expect(find.text(noAccountValue), findsOneWidget);
      expect(find.text(otherPayerNote('Bruno')), findsOneWidget);
      await _tap(tester, saveLabel);
      final call = server.movementCalls.single;
      expect(call['paid_by_member_id'], brunoId);
      expect(call['account_id'], isNull);
    });

    testWidgets('a withdrawal: from the bank to the cash, with its note', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/finance/new/expense',
        now: _now,
        finance: finance,
        classification: server,
      );
      await typeAmount(tester, '50');
      await _tap(tester, 'Giroconto');
      // The amount stays.
      expect(amountTyped(tester), '50');
      await _tap(tester, 'Da');
      await _tap(tester, 'Banca Uno');
      await _tap(tester, 'A');
      // Two linked accounts recognise each other.
      expect(find.text(linkedAccountNote), findsWidgets);
      await _tap(tester, 'Contanti');
      expect(find.text(withdrawalNote('Banca Uno')), findsOneWidget);

      await _tap(tester, saveLabel);
      final call = server.movementCalls.single;
      expect(call['kind'], 'transfer');
      expect(call['account_id'], bankId);
      expect(call['to_account_id'], _cashId);
      expect(call['pair_id'], isNotNull);
      expect(call.containsKey('category_id'), isFalse);
    });
  });

  group('H3', () {
    FakeBankLinkRepository banks({required int balance, int? opening}) =>
        FakeBankLinkRepository()
          ..accounts = [
            OwnAccount(
              id: _cashId,
              kind: 'cash',
              name: 'Contanti',
              version: 1,
              openingBalanceCents: opening,
              balance: AccountBalance(
                currency: 'EUR',
                type: '',
                cents: balance,
              ),
            ),
          ];

    testWidgets('"Registra la differenza" saves a Differenza di cassa, with '
        '"Annulla"', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/finance/accounts/$_cashId',
        now: _now,
        finance: finance,
        classification: server,
        banks: banks(opening: 1000, balance: 2500),
      );
      await _tap(tester, cashCountTitle);
      expect(find.text(cashCountQuestion), findsOneWidget);
      await typeAmount(tester, '20');
      expect(find.text(inAppLabel), findsOneWidget);
      await _tap(tester, recordDifferenceLabel);
      expect(find.text(differenceRecordedSnack), findsOneWidget);
      // Held while the snackbar shows.
      expect(server.movementCalls, isEmpty);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final call = server.movementCalls.single;
      expect(call['kind'], 'expense');
      expect(call['amount_cents'], 500);
      expect(call['account_id'], _cashId);
      expect(call['category_id'], _differenceOut);
    });

    testWidgets('the first count sets the opening balance; a negative one '
        'is 0 and the rest a difference', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      final repository = banks(balance: 3000);
      await pumpApp(
        tester,
        location: '/finance/accounts/$_cashId',
        now: _now,
        finance: finance,
        classification: server,
        banks: repository,
      );
      await _tap(tester, cashCountTitle);
      expect(find.text(firstCountNote('1° gen')), findsOneWidget);
      await typeAmount(tester, '10');
      expect(find.text(restNote(-2000)), findsOneWidget);
      await _tap(tester, setOpeningLabel);

      expect(repository.allAccounts.single.openingBalanceCents, 0);
      final call = server.movementCalls.single;
      expect(call['kind'], 'expense');
      expect(call['amount_cents'], 2000);
    });
  });
}
