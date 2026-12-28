import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/payment_row.dart';
import 'package:homemade/features/finance/summary/payment_plan.dart';
import 'package:homemade/features/finance/summary/payment_sheet.dart';
import 'package:homemade/features/finance/summary/person_screen.dart';
import 'package:homemade/features/finance/summary/summary_controller.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/summary/summary_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show transactionsPath;
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 12, 6, 9, 40);

Future<GoRouter> _pump(
  WidgetTester tester,
  SummaryData data, {
  String location = summaryPath,
  FakeSummaryRepository? summary,
  FakePreferencesRepository? preferences,
}) => pumpApp(
  tester,
  location: location,
  summary: summary ?? FakeSummaryRepository(data),
  preferences: preferences,
  window: const Size(390, 2000),
  now: _now,
);

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

void main() {
  group('payment plan', () {
    test('with two members, the one in debt pays the other', () {
      expect(paymentPlan({'a': -4730, 'b': 4730}), const [
        PlannedPayment(payerId: 'a', payeeId: 'b', cents: 4730),
      ]);
    });

    test('with three members, at most two payments that even everyone', () {
      final balances = {'a': -4730, 'b': 6230, 'c': -1500};
      final plan = paymentPlan(balances);
      expect(plan, const [
        PlannedPayment(payerId: 'a', payeeId: 'b', cents: 4730),
        PlannedPayment(payerId: 'c', payeeId: 'b', cents: 1500),
      ]);
      final after = {...balances};
      for (final payment in plan) {
        after[payment.payerId] = after[payment.payerId]! + payment.cents;
        after[payment.payeeId] = after[payment.payeeId]! - payment.cents;
      }
      expect(after.values, everyElement(0));
    });

    test('pays who is owed the most first, ties by member id', () {
      expect(paymentPlan({'c': 1000, 'b': 1000, 'a': -2000}), const [
        PlannedPayment(payerId: 'a', payeeId: 'b', cents: 1000),
        PlannedPayment(payerId: 'a', payeeId: 'c', cents: 1000),
      ]);
    });

    test('has no payment when everyone is even', () {
      expect(paymentPlan({'a': 0, 'b': 0}), isEmpty);
    });

    test('never has more than N−1 payments', () {
      final balances = {'a': -1234, 'b': 777, 'c': -3000, 'd': 2500, 'e': 957};
      expect(balances.values.reduce((a, b) => a + b), 0);
      expect(paymentPlan(balances).length, lessThanOrEqualTo(4));
    });
  });

  group('texts', () {
    test('count the payments to make and to receive', () {
      expect(paymentsText(-100, 1), 'Per saldare: 1 pagamento');
      expect(paymentsText(-100, 2), 'Per saldare: 2 pagamenti');
      expect(paymentsText(100, 1), isNull);
      expect(paymentsText(100, 2), 'Da ricevere: 2 pagamenti');
      expect(paymentsText(0, 0), isNull);
    });

    test('say who owes, for the own member and for the others', () {
      expect(memberBalanceText(-1, own: true), 'devi');
      expect(memberBalanceText(1, own: true), 'ti devono');
      expect(memberBalanceText(-1, own: false), 'deve');
      expect(memberBalanceText(1, own: false), 'deve ricevere');
      expect(memberBalanceText(0, own: false), 'in pari');
    });

    test('ask for the cash by the own start date', () {
      final today = DateTime(2031, 3, 15);
      expect(cashQuestion(today, today), 'Quanti contanti hai adesso?');
      expect(
        cashQuestion(DateTime(2031, 3), today),
        'Quanti contanti avevi il 1° marzo?',
      );
      expect(
        cashQuestion(DateTime(2031, 4), today),
        'Quanti contanti avrai il 1° aprile?',
      );
    });

    test('write the paths of the payment sheet', () {
      expect(paymentPath('m'), '/finance/summary/pay/m');
      expect(
        paymentPath('m', received: true),
        '/finance/summary/pay/m?mode=received',
      );
      expect(
        paymentPath('m', settlementId: 's'),
        '/finance/summary/pay/m?settlement=s',
      );
    });
  });

  group('snapshot', () {
    test('keeps every number', () {
      final data = summaryData(
        members: const [
          memberAnna,
          memberBruno,
          SummaryMember(id: 'member-old', active: false),
        ],
        settlements: [
          SummarySettlement(
            id: 's1',
            payerId: memberAnna.id,
            payeeId: memberBruno.id,
            cents: 2500,
            settledOn: DateTime(2031, 11, 18),
            linked: true,
          ),
        ],
        initialBalances: null,
        bankProblems: const [syncFailed],
      );
      final back = SummaryData.fromJson(data.toJson());
      expect(back.toJson(), data.toJson());
      expect(back.initialBalances, isNull);
      expect(back.settlements.single.linked, isTrue);
      expect(back.bankProblems, const [syncFailed]);
    });

    test('of an older version has no incomes', () {
      final json = summaryData().toJson()..remove('income_cents');
      expect(SummaryData.fromJson(json).incomeCents, isNull);
    });
  });

  group('C1 Riepilogo', () {
    testWidgets('in debt with two members: the payment with PayPal', (
      tester,
    ) async {
      await _pump(tester, summaryData());

      expect(find.byType(SummaryScreen), findsOneWidget);
      expect(find.text('−47,30\u00a0€'), findsWidgets);
      expect(find.text('Devi'), findsOneWidget);
      expect(find.text('Devi 47,30\u00a0€'), findsOneWidget);
      expect(find.text('Per saldare: 1 pagamento'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'PayPal'), findsOneWidget);
      expect(find.text('8 transazioni da classificare'), findsOneWidget);
      expect(find.text('Le tue spese di dicembre'), findsOneWidget);
      expect(find.text('1.553,30\u00a0€'), findsOneWidget);
      expect(find.text('5.642,15\u00a0€'), findsOneWidget);
      expect(find.text(onboardingTitle), findsNothing);
    });

    testWidgets('the payment opens the sheet of the payment', (tester) async {
      await _pump(tester, summaryData());

      await tester.tap(find.widgetWithText(FilledButton, 'PayPal'));
      await tester.pumpAndSettle();

      expect(find.byType(PaymentSheet), findsOneWidget);
      expect(find.text('paypal.me/BrunoProva'), findsOneWidget);
    });

    testWidgets('without PayPal.Me: "Segna come pagato"', (tester) async {
      await _pump(
        tester,
        summaryData(
          members: const [
            memberAnna,
            SummaryMember(
              id: 'member-memberBruno',
              active: true,
              name: 'Bruno',
            ),
          ],
        ),
      );

      expect(find.text(markPaidLabel), findsOneWidget);
      expect(find.text(paypalLabel), findsNothing);
    });

    testWidgets('in credit with three members: "Ricevuto" on each row', (
      tester,
    ) async {
      await _pump(
        tester,
        summaryData(
          members: const [memberAnna, memberBruno, memberCarla],
          balances: {
            memberAnna.id: 3200,
            memberBruno.id: -2000,
            memberCarla.id: -1200,
          },
        ),
      );

      expect(find.text('+32,00\u00a0€'), findsOneWidget);
      expect(find.text('Ti devono'), findsOneWidget);
      expect(find.text('Da ricevere: 2 pagamenti'), findsOneWidget);
      expect(find.text('Bruno ti deve 20,00\u00a0€'), findsOneWidget);
      expect(find.text('Carla ti deve 12,00\u00a0€'), findsOneWidget);
      expect(find.text(receivedLabel), findsNWidgets(2));
    });

    testWidgets('only the own payments with three members', (tester) async {
      await _pump(
        tester,
        summaryData(
          members: const [memberAnna, memberBruno, memberCarla],
          balances: {
            memberAnna.id: -4730,
            memberBruno.id: 6230,
            memberCarla.id: -1500,
          },
        ),
      );

      expect(find.byType(PaymentRow), findsOneWidget);
      expect(find.text('Devi 47,30\u00a0€'), findsOneWidget);
    });

    testWidgets('even: "In pari" and no payment', (tester) async {
      await _pump(
        tester,
        summaryData(balances: {memberAnna.id: 0, memberBruno.id: 0}),
      );

      expect(find.text('0,00\u00a0€'), findsOneWidget);
      expect(find.text('In pari'), findsOneWidget);
      expect(find.text(noPaymentsText), findsOneWidget);
    });

    testWidgets('alone: no settlement and no split of the spending', (
      tester,
    ) async {
      await _pump(
        tester,
        summaryData(members: const [memberAnna], balances: {memberAnna.id: 0}),
      );

      expect(find.text(ownBalanceLabel), findsNothing);
      expect(find.textContaining('Condivise'), findsNothing);
      expect(
        find.text('$ownIncomeLabel +1.840,00\u00a0€', findRichText: true),
        findsOneWidget,
      );
      expect(find.text(initialBalanceTitle), findsNothing);
    });

    testWidgets('the own incomes last, out of the total, open Movimenti', (
      tester,
    ) async {
      final router = await _pump(tester, summaryData());

      final income = find.text(
        '$ownIncomeLabel +1.840,00\u00a0€',
        findRichText: true,
      );
      final personal = find.text('Personali 312,80\u00a0€', findRichText: true);
      expect(find.text('1.553,30\u00a0€'), findsOneWidget);
      expect(
        tester.getTopLeft(income).dy,
        greaterThan(tester.getTopLeft(personal).dy),
      );
      await tester.ensureVisible(income);
      await tester.pumpAndSettle();
      await tester.tap(income);
      await tester.pumpAndSettle();
      expect(router.location, transactionsPath);
      expect(find.text('Entrata'), findsOneWidget);
    });

    testWidgets('no line of the incomes when they are not known', (
      tester,
    ) async {
      await _pump(tester, summaryData(incomeCents: null));

      expect(
        find.textContaining(ownIncomeLabel, findRichText: true),
        findsNothing,
      );
    });

    testWidgets('the balance is in the highlighted card, readable on it', (
      tester,
    ) async {
      await _pump(tester, summaryData());

      final card = find.ancestor(
        of: find.text(ownBalanceLabel),
        matching: find.byType(HighlightCard),
      );
      expect(card, findsOneWidget);
      final row = find.descendant(
        of: card,
        matching: find.text('−47,30\u00a0€'),
      );
      final white = Theme.of(tester.element(find.byType(SummaryScreen)))
          .colorScheme
          .onPrimaryContainer;
      expect(row, findsNWidgets(2));
      for (final text in tester.widgetList<Text>(row)) {
        expect(text.style?.color, white);
      }
    });

    testWidgets('"Tutto a posto" without notices', (tester) async {
      await _pump(tester, summaryData(unclassified: 0));

      expect(find.text(allGoodText), findsOneWidget);
    });

    testWidgets('the notices of the banks first', (tester) async {
      await _pump(tester, summaryData(bankProblems: const [syncFailed]));

      final sync = tester.getTopLeft(
        find.text('Sincronizzazione non riuscita'),
      );
      final classify = tester.getTopLeft(
        find.text('8 transazioni da classificare'),
      );
      expect(sync.dy, lessThan(classify.dy));
      expect(find.text(allGoodText), findsNothing);
    });

    testWidgets('"Per iniziare": the opening balance cannot be skipped', (
      tester,
    ) async {
      await _pump(
        tester,
        summaryData(
          initialBalances: null,
          accounts: const SummaryAccounts(
            totalCents: 0,
            hasAccounts: false,
            hasBank: false,
            notUpdated: 0,
            cashAccountId: 'account-cash',
          ),
        ),
      );

      expect(find.text(onboardingTitle), findsOneWidget);
      expect(find.text(linkBankTitle), findsOneWidget);
      expect(find.text(cashTitle), findsOneWidget);
      expect(find.text(initialBalanceTitle), findsOneWidget);
      expect(find.text('Quanto vi dovevate al 1° marzo?'), findsOneWidget);
      // The "×" of the first two items only.
      expect(find.byTooltip(hideLabel), findsNWidgets(2));
      expect(find.text(noAccountsText), findsOneWidget);
    });

    testWidgets('"×" hides an item in the preferences of the account', (
      tester,
    ) async {
      final preferences = FakePreferencesRepository();
      await _pump(
        tester,
        summaryData(
          accounts: const SummaryAccounts(
            totalCents: 0,
            hasAccounts: false,
            hasBank: false,
            notUpdated: 0,
          ),
        ),
        preferences: preferences,
      );

      await tester.tap(find.byTooltip(hideLabel));
      await tester.pumpAndSettle();

      expect(find.text(linkBankTitle), findsNothing);
      expect(find.text(onboardingTitle), findsNothing);
      expect(
        _container(tester)
            .read(preferencesStoreProvider)
            .value
            .onboardingDismissed,
        {bankItem},
      );
    });

    testWidgets('before the start of the household', (tester) async {
      await _pump(tester, summaryData(startDate: DateTime(2032)));

      expect(find.text('La casa parte il 1° gennaio 2032'), findsOneWidget);
      expect(find.text(ownBalanceLabel), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('8 transazioni da classificare'), findsNothing);
    });

    testWidgets('offline: the saved numbers, the actions off', (tester) async {
      final summary = FakeSummaryRepository();
      await _pump(tester, summaryData(), summary: summary);

      summary.error = offline;
      await _container(tester)
          .read(summaryControllerProvider.notifier)
          .refresh();
      await tester.pumpAndSettle();

      expect(
        _container(tester).read(summaryControllerProvider).freshness,
        HubFreshness.offline,
      );
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Serve la connessione'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'PayPal'),
      );
      expect(button.onPressed, isNull);
    });
  });

  group('C2 Saldi', () {
    testWidgets('a bar for every member and the plan with three', (
      tester,
    ) async {
      await _pump(
        tester,
        summaryData(
          members: const [memberAnna, memberBruno, memberCarla],
          balances: {
            memberAnna.id: -4730,
            memberBruno.id: 6230,
            memberCarla.id: -1500,
          },
          settlements: [
            SummarySettlement(
              id: 's1',
              payerId: memberAnna.id,
              payeeId: memberBruno.id,
              cents: 2500,
              settledOn: DateTime(2031, 11, 18),
              linked: false,
            ),
          ],
          initialBalances: {
            memberAnna.id: -1520,
            memberBruno.id: 1520,
            memberCarla.id: 0,
          },
        ),
        location: balancesPath,
      );

      expect(find.text('Tu · devi'), findsOneWidget);
      expect(find.text('Bruno · deve ricevere'), findsOneWidget);
      expect(find.text('Carla · deve'), findsOneWidget);
      expect(find.text('Piano dei pagamenti'), findsOneWidget);
      expect(find.text('Carla deve 15,00\u00a0€ a Bruno'), findsOneWidget);
      expect(find.text('18 nov'), findsOneWidget);
      expect(find.text(manualSettlementText), findsOneWidget);
      expect(find.text('Saldo iniziale al 1° marzo'), findsOneWidget);
      expect(find.text('Il tuo: −15,20\u00a0€'), findsOneWidget);
    });

    testWidgets('no plan with two members; a bar opens C3', (tester) async {
      await _pump(tester, summaryData(), location: balancesPath);

      expect(find.text('Piano dei pagamenti'), findsNothing);
      await tester.tap(find.text('Bruno · deve ricevere'));
      await tester.pumpAndSettle();

      expect(find.text('Conguagli tra voi'), findsOneWidget);
      expect(find.text('Nessun conguaglio con Bruno.'), findsOneWidget);
      expect(find.text('+47,30\u00a0€'), findsOneWidget);
    });

    testWidgets('an ex member only with a balance', (tester) async {
      await _pump(
        tester,
        summaryData(
          members: const [
            memberAnna,
            memberBruno,
            SummaryMember(id: 'member-old', active: false),
            SummaryMember(id: 'member-gone', active: false),
          ],
          balances: {
            memberAnna.id: -4730,
            memberBruno.id: 4000,
            'member-old': 730,
            'member-gone': 0,
          },
        ),
        location: balancesPath,
      );

      // The one with a balance only.
      expect(find.text('Ex membro · deve ricevere'), findsOneWidget);
      expect(find.text('Ex membro · in pari'), findsNothing);
    });
  });

  group('C3 Dettaglio persona', () {
    testWidgets('the history between the two members', (tester) async {
      await _pump(
        tester,
        summaryData(
          members: const [memberAnna, memberBruno, memberCarla],
          balances: {
            memberAnna.id: -4730,
            memberBruno.id: 6230,
            memberCarla.id: -1500,
          },
          settlements: [
            SummarySettlement(
              id: 's1',
              payerId: memberBruno.id,
              payeeId: memberAnna.id,
              cents: 6000,
              settledOn: DateTime(2031, 11, 2),
              linked: true,
            ),
            SummarySettlement(
              id: 's2',
              payerId: memberAnna.id,
              payeeId: memberCarla.id,
              cents: 1000,
              settledOn: DateTime(2031, 11),
              linked: false,
            ),
          ],
        ),
        location: personPath(memberBruno.id),
      );

      expect(find.text('+62,30\u00a0€'), findsOneWidget);
      expect(find.text('deve ricevere'), findsOneWidget);
      expect(find.text(visibilityNote), findsOneWidget);
      expect(find.text('2 nov'), findsOneWidget);
      expect(find.text(linkedSettlementText), findsOneWidget);
      expect(find.byType(PaymentRow), findsOneWidget);
    });
  });

  test('the preference of "Per iniziare" reads a list of items', () {
    expect(
      Preferences.fromValues(const {
        PreferenceKeys.onboardingDismissed: 'bank,cash',
      }).onboardingDismissed,
      {'bank', 'cash'},
    );
    expect(const Preferences().onboardingDismissed, isEmpty);
  });
}
