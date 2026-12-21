import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart'
    show expenseSettledText;
import 'package:homemade/features/finance/summary/initial_balance_sheet.dart';
import 'package:homemade/features/finance/summary/payment_sheet.dart';
import 'package:homemade/features/finance/summary/settlement_expense.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/settings/paypal_identity.dart';
import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 12, 6, 9, 40);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tester.tap(
      find.descendant(
        of: find.byType(NumericKeypad),
        matching: find.text(digit),
      ),
    );
    await tester.pump();
  }
}

Future<void> _pumpSheet(
  WidgetTester tester,
  String location,
  FakeSummaryRepository summary, {
  List<Uri>? openedLinks,
}) async {
  await pumpApp(
    tester,
    location: location,
    summary: summary,
    openedLinks: openedLinks,
    window: const Size(390, 2000),
    now: _now,
  );
  await tester.pumpAndSettle();
}

/// A settlement of Anna to Bruno of 20,00 € on 1 Dec, all invented.
SummarySettlement _settlement({bool linked = false, int version = 1}) =>
    SummarySettlement(
      id: 'settlement-1',
      payerId: memberAnna.id,
      payeeId: memberBruno.id,
      cents: 2000,
      settledOn: DateTime(2031, 12),
      linked: linked,
      version: version,
    );

void main() {
  test('the link PayPal.Me has the amount and the currency after the name', () {
    expect(
      paypalMeLink('BrunoProva', 4730).toString(),
      'https://paypal.me/BrunoProva/47.30EUR',
    );
    expect(
      paypalMeLink('BrunoProva', 1500).toString(),
      'https://paypal.me/BrunoProva/15.00EUR',
    );
  });

  test('PayPal.Me: letters and digits only, 20 at most', () {
    expect(validPaypalMe('BrunoProva2'), isTrue);
    expect(validPaypalMe('bruno-prova'), isFalse);
    expect(validPaypalMe('a' * 21), isFalse);
  });

  group('C5 Pagamento', () {
    testWidgets('PayPal.Me with the amount, then back in the app "Hai '
        'completato il pagamento?" and the settlement by hand', (tester) async {
      final summary = FakeSummaryRepository();
      final opened = <Uri>[];
      await _pumpSheet(
        tester,
        paymentPath(memberBruno.id),
        summary,
        openedLinks: opened,
      );
      expect(find.text('paypal.me/BrunoProva'), findsOneWidget);
      expect(find.text(proposedText(4730)), findsOneWidget);

      await _tap(tester, payWithPaypalLabel);
      expect(opened, [Uri.parse('https://paypal.me/BrunoProva/47.30EUR')]);
      expect(summary.marks, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(paypalReturnQuestion), findsOneWidget);

      await _tap(tester, paypalReturnYes);
      expect(summary.marks.single, {
        'id': isA<String>(),
        'payer': memberAnna.id,
        'payee': memberBruno.id,
        'cents': 4730,
        'settled_on': hubToday,
        'expense_line_id': null,
      });
      expect(find.byType(PaymentSheet), findsNothing);
      expect(find.text(paidSnack), findsOneWidget);
    });

    testWidgets('a part of the amount, without PayPal.Me: "Segna come '
        'pagato" first', (tester) async {
      final summary = FakeSummaryRepository(
        summaryData(
          members: const [
            memberAnna,
            SummaryMember(id: 'member-bruno', active: true, name: 'Bruno'),
          ],
        ),
      );
      await _pumpSheet(tester, paymentPath(memberBruno.id), summary);
      expect(find.text(noPaypalMeText), findsOneWidget);
      expect(find.text(payWithPaypalLabel), findsNothing);

      for (var i = 0; i < 5; i++) {
        await tester.tap(find.bySemanticsLabel('Cancella'));
        await tester.pump();
      }
      await _type(tester, '20');
      await _tap(tester, markPaidLabel);
      expect(summary.marks.single['cents'], 2000);
    });

    testWidgets('"Ricevuto": "Pagamento da Bruno" and the settlement of '
        'Bruno to the own member', (tester) async {
      final summary = FakeSummaryRepository(
        summaryData(balances: {memberAnna.id: 4730, memberBruno.id: -4730}),
      );
      await _pumpSheet(
        tester,
        paymentPath(memberBruno.id, received: true),
        summary,
      );
      expect(find.text('Pagamento da Bruno'), findsOneWidget);

      await _tap(tester, markReceivedLabel);
      expect(summary.marks.single['payer'], memberBruno.id);
      expect(summary.marks.single['payee'], memberAnna.id);
      expect(summary.marks.single['cents'], 4730);
      expect(find.text(receivedSnack), findsOneWidget);
    });

    testWidgets('a settlement linked: amount and date locked, "Elimina" with '
        'the red confirmation', (tester) async {
      final summary = FakeSummaryRepository(
        summaryData(settlements: [_settlement(linked: true, version: 2)]),
      );
      await _pumpSheet(
        tester,
        paymentPath(memberBruno.id, settlementId: 'settlement-1'),
        summary,
      );
      expect(find.text('Pagamento a Bruno'), findsOneWidget);
      expect(find.text(lockedPaymentNote), findsOneWidget);
      expect(find.byType(NumericKeypad), findsNothing);
      // "Salva" stays for the expense it refers to.
      expect(find.widgetWithText(FilledButton, 'Salva'), findsOneWidget);

      await _tap(tester, deletePaymentLabel);
      expect(find.byType(DangerDialog), findsOneWidget);
      await _tap(tester, deletePaymentLabel);
      expect(summary.cancels.single, {'id': 'settlement-1', 'version': 2});
      expect(find.text(deletedPaymentSnack), findsOneWidget);
    });

    testWidgets('a change of another member first: "Modificato da un altro '
        'membro" with the new values', (tester) async {
      final summary = FakeSummaryRepository(
        summaryData(settlements: [_settlement()]),
      );
      await _pumpSheet(
        tester,
        paymentPath(memberBruno.id, settlementId: 'settlement-1'),
        summary,
      );
      summary.settlements['settlement-1'] = SummarySettlement(
        id: 'settlement-1',
        payerId: memberAnna.id,
        payeeId: memberBruno.id,
        cents: 2500,
        settledOn: DateTime(2031, 12),
        linked: false,
        version: 2,
      );

      await _tap(tester, 'Salva');
      expect(find.text(changedByOtherText), findsOneWidget);
      expect(find.text(const Money(2500).format()), findsOneWidget);
      expect(find.byType(PaymentSheet), findsOneWidget);
    });
  });

  group('Spesa di riferimento (it6-8)', () {
    /// An expense of Anna of 30,00 € shared with Bruno, and one only hers,
    /// invented.
    FakeFinanceRemote finances() {
      final finance = FakeFinanceRemote(unclassified: 0)
        ..addMovement(
          transactionOf(
            't1',
            cents: -3000,
            date: '2031-12-05',
            counterparty: 'Negozio di prova',
            minute: 3,
          ),
          kind: 'expense',
          categoryId: groceryId,
        )
        ..addMovement(
          transactionOf(
            't2',
            cents: -1200,
            date: '2031-12-04',
            counterparty: 'Solo di Anna',
            minute: 2,
          ),
          kind: 'expense',
          categoryId: groceryId,
        );
      finance.shares.add(shareOf('line-t1', brunoId, -1500));
      return finance;
    }

    testWidgets('C5: only the expenses of the two members, saved with the '
        'payment', (tester) async {
      final summary = FakeSummaryRepository(
        summaryData(balances: {memberAnna.id: 1500, memberBruno.id: -1500}),
      );
      await pumpApp(
        tester,
        location: paymentPath(memberBruno.id, received: true),
        summary: summary,
        finance: finances(),
        window: const Size(390, 2000),
        now: _now,
      );
      await tester.pumpAndSettle();
      expect(find.text(noExpenseText), findsOneWidget);

      await _tap(tester, expenseEntryLabel);
      final label = '5 dic · Negozio di prova · ${const Money(3000).format()}';
      expect(find.text(label), findsOneWidget);
      expect(find.textContaining('Solo di Anna'), findsNothing);
      await _tap(tester, label);
      expect(find.text(label), findsOneWidget);

      await _tap(tester, markReceivedLabel);
      expect(summary.marks.single['expense_line_id'], 'line-t1');
    });

    testWidgets('C5: the expense of a settlement linked still changes', (
      tester,
    ) async {
      final summary = FakeSummaryRepository(
        summaryData(settlements: [_settlement(linked: true)]),
      );
      await pumpApp(
        tester,
        location: paymentPath(memberBruno.id, settlementId: 'settlement-1'),
        summary: summary,
        finance: finances(),
        window: const Size(390, 2000),
        now: _now,
      );
      await tester.pumpAndSettle();
      await _tap(tester, expenseEntryLabel);
      await _tap(
        tester,
        '5 dic · Negozio di prova · ${const Money(3000).format()}',
      );
      await _tap(tester, 'Salva');
      expect(summary.updates.single['expense_line_id'], 'line-t1');
      expect(summary.updates.single['cents'], 2000);
      expect(find.text(savedPaymentSnack), findsOneWidget);
    });

    test('the proposal: paid by who receives, with the share of who pays '
        'equal to the payment, in the 60 days before, not taken', () {
      final finance = finances()
        ..addMovement(
          transactionOf(
            't3',
            cents: -1500,
            date: '2031-10-01',
            counterparty: 'Troppo vecchia',
            minute: 4,
          ),
          kind: 'expense',
          categoryId: groceryId,
        );
      finance.shares.add(shareOf('line-t3', brunoId, -1500));
      final snapshot = snapshotOf(
        lines: finance.lines.values.toList(),
        shares: finance.shares,
      );
      List<String> ids({String payer = brunoId, int cents = 1500}) => [
        for (final line in proposedExpenses(
          snapshot,
          payerId: payer,
          payeeId: payer == brunoId ? memberAnna.id : brunoId,
          cents: cents,
          settledOn: DateTime(2031, 12, 6),
        ))
          line.id,
      ];
      expect(ids(), ['line-t1']);
      expect(ids(cents: 3000), isEmpty);
      expect(ids(payer: memberAnna.id), isEmpty);
      expect(
        proposedExpenses(
          snapshot,
          payerId: brunoId,
          payeeId: memberAnna.id,
          cents: 1500,
          settledOn: DateTime(2031, 12, 4),
        ),
        isEmpty,
      );
      final taken = snapshotOf(
        lines: finance.lines.values.toList(),
        shares: finance.shares,
        settlements: {
          'settlement-1': const CachedSettlement(
            id: 'settlement-1',
            origin: 'manual',
            updatedAt: '2031-12-05T10:00:00Z',
            version: 1,
            expenseLineId: 'line-t1',
          ),
        },
      );
      List<String> takenIds(String? settlementId) => [
        for (final line in proposedExpenses(
          taken,
          payerId: brunoId,
          payeeId: memberAnna.id,
          cents: 1500,
          settledOn: DateTime(2031, 12, 6),
          settlementId: settlementId,
        ))
          line.id,
      ];
      expect(takenIds(null), isEmpty);
      expect(takenIds('settlement-1'), ['line-t1']);
    });

    testWidgets('C5: the expense with the same share is proposed, one tap '
        'links it', (tester) async {
      final summary = FakeSummaryRepository(
        summaryData(balances: {memberAnna.id: 1500, memberBruno.id: -1500}),
      );
      await pumpApp(
        tester,
        location: paymentPath(memberBruno.id, received: true),
        summary: summary,
        finance: finances(),
        window: const Size(390, 2000),
        now: _now,
      );
      await tester.pumpAndSettle();
      final label = '5 dic · Negozio di prova · ${const Money(3000).format()}';
      expect(find.text(expenseProposalText(label)), findsOneWidget);

      await _tap(tester, linkExpenseLabel);
      expect(find.text(expenseProposalText(label)), findsNothing);
      expect(find.text(label), findsOneWidget);

      await _tap(tester, markReceivedLabel);
      expect(summary.marks.single['expense_line_id'], 'line-t1');
    });

    testWidgets('C5: on a saved settlement "Collega" saves at once', (
      tester,
    ) async {
      final summary = FakeSummaryRepository(
        summaryData(
          settlements: [
            SummarySettlement(
              id: 'settlement-2',
              payerId: memberBruno.id,
              payeeId: memberAnna.id,
              cents: 1500,
              settledOn: DateTime(2031, 12, 6),
              linked: true,
            ),
          ],
        ),
      );
      await pumpApp(
        tester,
        location: paymentPath(memberBruno.id, settlementId: 'settlement-2'),
        summary: summary,
        finance: finances(),
        window: const Size(390, 2000),
        now: _now,
      );
      await tester.pumpAndSettle();
      await _tap(tester, linkExpenseLabel);
      expect(summary.updates.single['expense_line_id'], 'line-t1');
      expect(summary.updates.single['cents'], 1500);
      expect(find.text(savedPaymentSnack), findsOneWidget);
    });

    testWidgets('C5: with more expenses "Scegli", those first with "Stesso '
        'importo"', (tester) async {
      final finance = finances()
        ..addMovement(
          transactionOf(
            't3',
            cents: -1500,
            date: '2031-12-03',
            counterparty: 'Altro negozio',
            minute: 4,
          ),
          kind: 'expense',
          categoryId: groceryId,
        );
      finance.shares.add(shareOf('line-t3', brunoId, -1500));
      final summary = FakeSummaryRepository(
        summaryData(balances: {memberAnna.id: 1500, memberBruno.id: -1500}),
      );
      await pumpApp(
        tester,
        location: paymentPath(memberBruno.id, received: true),
        summary: summary,
        finance: finance,
        window: const Size(390, 2000),
        now: _now,
      );
      await tester.pumpAndSettle();
      expect(find.text(expenseProposalsText(2)), findsOneWidget);

      await _tap(tester, chooseExpenseLabel);
      expect(find.text(sameAmountText), findsNWidgets(2));
      final label = '3 dic · Altro negozio · ${const Money(1500).format()}';
      await _tap(tester, label);
      expect(find.text(expenseProposalsText(2)), findsNothing);

      await _tap(tester, markReceivedLabel);
      expect(summary.marks.single['expense_line_id'], 'line-t3');
    });

    testWidgets('E1: the expense says a settlement refers to it', (
      tester,
    ) async {
      final finance = finances()
        ..settlements['settlement-1'] = const CachedSettlement(
          id: 'settlement-1',
          origin: 'manual',
          updatedAt: '2031-12-05T10:00:00Z',
          version: 1,
          expenseLineId: 'line-t1',
        );
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: finance,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining(expenseSettledText),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining(expenseSettledText), findsOneWidget);
    });
  });

  group('C6 Saldo iniziale', () {
    testWidgets('with two members: "Io dovevo a Bruno", the effect and the '
        'save', (tester) async {
      final summary = FakeSummaryRepository();
      await _pumpSheet(tester, initialBalancePath, summary);
      expect(find.text(initialQuestion(DateTime(2031, 3))), findsOneWidget);
      expect(initialQuestion(DateTime(2031, 3)), contains('al 1° marzo,'));

      await _tap(tester, iOwedLabel('Bruno'));
      await _type(tester, '15,20');
      expect(find.text(initialEffectText(-1520, 'Bruno')), findsOneWidget);
      expect(
        initialEffectText(-1520, 'Bruno').replaceAll('\u00a0', ' '),
        'Il tuo saldo iniziale: −15,20 € · quello di Bruno: +15,20 €',
      );

      await _tap(tester, 'Salva');
      expect(summary.initialWrites.single, {
        memberAnna.id: -1520,
        memberBruno.id: 1520,
      });
      expect(find.text(initialSavedSnack), findsOneWidget);
    });

    testWidgets('with three members: "Salva" only with the sum at zero; '
        '"Nessun saldo da riportare" sets every amount to zero', (
      tester,
    ) async {
      final summary = FakeSummaryRepository(
        summaryData(
          members: const [memberAnna, memberBruno, memberCarla],
          balances: {
            memberAnna.id: -1000,
            memberBruno.id: 1000,
            memberCarla.id: 0,
          },
        ),
      );
      await _pumpSheet(tester, initialBalancePath, summary);
      expect(find.text(zeroSumNote), findsOneWidget);

      await tester.tap(find.text(const Money(0).format()).first);
      await tester.pumpAndSettle();
      await _type(tester, '10');
      await tester.tap(find.widgetWithText(FilledButton, 'Salva').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Somma: ${const Money(1000).format(sign: MoneySign.always)}'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Salva'))
            .onPressed,
        isNull,
      );

      await _tap(tester, noBalanceLabel);
      expect(summary.initialWrites.single, {
        memberAnna.id: 0,
        memberBruno.id: 0,
        memberCarla.id: 0,
      });
    });

    testWidgets('a change of another member first: the new values, nothing '
        'saved', (tester) async {
      final summary = FakeSummaryRepository();
      await _pumpSheet(tester, initialBalancePath, summary);
      summary.initial[memberAnna.id] = (cents: 700, version: 1);
      summary.initial[memberBruno.id] = (cents: -700, version: 1);

      await _tap(tester, noBalanceLabel);
      expect(find.text(changedByOtherText), findsOneWidget);
      expect(summary.initialWrites, isEmpty);
      expect(find.text(const Money(700).format()), findsOneWidget);
    });
  });

  group('I13 PayPal', () {
    testWidgets('PayPal.Me saved when the keyboard confirms, the format '
        'checked', (tester) async {
      final paypal = FakePaypalRepository(
        paypalMe: 'AnnaProva',
        emails: [
          const PaypalEmail(
            id: 'email-1',
            email: 'anna@example.com',
            linked: true,
          ),
        ],
      );
      await pumpApp(
        tester,
        location: '/settings/finance/paypal',
        now: _now,
        paypal: paypal,
        finance: FakeFinanceRemote(unclassified: 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('AnnaProva'), findsOneWidget);
      expect(find.text(linkedEmailText), findsOneWidget);
      expect(find.byTooltip(removeEmailTooltip), findsNothing);

      await tester.enterText(find.byType(TextField), 'anna-prova');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text(paypalMeError), findsOneWidget);
      expect(paypal.savedNames, isEmpty);

      await tester.enterText(find.byType(TextField), 'AnnaCasa');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(paypal.savedNames, ['AnnaCasa']);
      expect(find.text(paypalSavedSnack), findsOneWidget);
    });

    testWidgets('PayPal.Me: the ✓ in the field once the name changes, then '
        'saved with it', (tester) async {
      final paypal = FakePaypalRepository(paypalMe: 'AnnaProva');
      await pumpApp(
        tester,
        location: '/settings/finance/paypal',
        now: _now,
        paypal: paypal,
        finance: FakeFinanceRemote(unclassified: 0),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip(savePaypalMeTooltip), findsNothing);

      await tester.enterText(find.byType(TextField), 'AnnaCasa');
      await tester.pump();
      expect(find.byTooltip(savePaypalMeTooltip), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'AnnaProva');
      await tester.pump();
      expect(find.byTooltip(savePaypalMeTooltip), findsNothing);

      await tester.enterText(find.byType(TextField), 'AnnaCasa');
      await tester.pump();
      await tester.tap(find.byTooltip(savePaypalMeTooltip));
      await tester.pumpAndSettle();
      expect(paypal.savedNames, ['AnnaCasa']);
      expect(find.text(paypalSavedSnack), findsOneWidget);
      expect(find.byTooltip(savePaypalMeTooltip), findsNothing);
    });

    testWidgets('"Aggiungi email": not valid, already there, used by another '
        'member, then added and removed', (tester) async {
      final paypal = FakePaypalRepository(
        emails: [
          const PaypalEmail(
            id: 'email-1',
            email: 'anna@example.com',
            linked: false,
          ),
        ],
      )..taken.add('bruno@example.com');
      await pumpApp(
        tester,
        location: '/settings/finance/paypal',
        now: _now,
        paypal: paypal,
        finance: FakeFinanceRemote(unclassified: 0),
      );
      await tester.pumpAndSettle();

      await _tap(tester, addEmailLabel);
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      Future<void> add(String email) async {
        await tester.enterText(field, email);
        await _tap(tester, 'Aggiungi');
      }

      await add('anna');
      expect(find.text(emailInvalid), findsOneWidget);
      await add('Anna@example.com');
      expect(find.text(emailDuplicate), findsOneWidget);
      await add('bruno@example.com');
      expect(find.text(emailTaken), findsOneWidget);
      await add('anna.casa@example.com');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('anna.casa@example.com'), findsOneWidget);

      await tester.tap(find.byTooltip(removeEmailTooltip).first);
      await tester.pumpAndSettle();
      expect(find.text('anna@example.com'), findsNothing);
    });
  });

  group('E5 Conguaglio', () {
    /// An outflow of 47,30 € of Anna on Banca Uno, to classify, invented.
    FakeFinanceRemote finances() => FakeFinanceRemote(unclassified: 1)
      ..addMovement(
        transactionOf(
          't1',
          cents: -4730,
          date: '2031-12-05',
          counterparty: 'Bonifico a Bruno',
          minute: 3,
        ),
      );

    testWidgets('with whom, then a new settlement', (tester) async {
      final finance = finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Conguaglio');
      expect(find.text('Pagato a'), findsOneWidget);
      await _tap(tester, 'Bruno');
      expect(finance.openQuestions.single, {
        'other_member_id': brunoId,
        'outgoing': true,
        'cents': 4730,
      });
      expect(find.text('Collega a un conguaglio segnato a mano'), findsNothing);
      await _tap(tester, 'Crea conguaglio');
      expect(server.settlementCalls.single, {
        'line_id': 'line-t1',
        'version': 1,
        'other_member_id': brunoId,
        'settlement_id': null,
      });
    });

    testWidgets('a settlement marked by hand comes chosen, and links', (
      tester,
    ) async {
      final finance = finances()
        ..openSettlements.add((id: 'settlement-9', settledOn: '2031-12-04'));
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Conguaglio');
      await _tap(tester, 'Bruno');
      expect(
        find.text('4 dic · ${const Money(4730).format()}'),
        findsOneWidget,
      );
      await _tap(tester, 'Collega al conguaglio');
      expect(server.settlementCalls.single['settlement_id'], 'settlement-9');
    });

    testWidgets('a refusal stays in the sheet with its text', (tester) async {
      final finance = finances();
      final server = FakeClassificationRemote(finance)
        ..settlementAnswer = const OpResult(
          status: 'error',
          error: 'settlement_side_not_valid',
        );
      await pumpApp(
        tester,
        location: '$transactionsPath/t1',
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Conguaglio');
      await _tap(tester, 'Bruno');
      await _tap(tester, 'Crea conguaglio');
      expect(
        find.text('Il conguaglio scelto non è più collegabile'),
        findsOneWidget,
      );
    });
  });

  testWidgets('"Non è un conguaglio": the red confirmation, then the line '
      'back to classify', (tester) async {
    final finance = FakeFinanceRemote(unclassified: 0)
      ..addMovement(
        transactionOf(
          't1',
          cents: -4730,
          date: '2031-12-05',
          counterparty: 'Bonifico a Bruno',
          minute: 3,
        ),
        kind: 'settlement',
      )
      ..settlements['settlement-1'] = const CachedSettlement(
        id: 'settlement-1',
        origin: 'bank_transfer',
        updatedAt: '2031-12-05T10:00:00Z',
        version: 3,
      );
    finance.lines['line-t1'] = finance.lines['line-t1']!.copyWith(
      settlementId: const Value('settlement-1'),
    );
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: '$transactionsPath/t1',
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    await _tap(tester, settlementCancelLabel);
    expect(find.text(settlementCancelText), findsOneWidget);
    await _tap(tester, settlementCancelAction);

    final (name, args) = server.directCalls.single;
    expect(name, 'cancel_settlement');
    expect(args, {'settlement_id': 'settlement-1', 'version': 3});
    expect(find.text(settlementCancelledSnack), findsOneWidget);
    expect(finance.lines['line-t1']!.kind, isNull);
  });
}
