import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart'
    show accountsPath;
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_choice_sheet.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/movement_link.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart';
import 'package:homemade/features/finance/investments/plan_sheet.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/investment_fakes.dart';
import 'helpers/pump_app.dart';

/// A phone window tall enough for the whole screen.
const _tall = Size(400, 1800);

/// The time of the device in these tests.
final _now = DateTime(2031, 2, 12, 12);

const _nbsp = '\u00a0';

Finder _field(String label) => find.widgetWithText(TextField, label);

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label).last);

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

/// The search of the movement starts a moment after the last key.
Future<void> _searched(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

/// Chooses the [day] of a plan now on [from].
Future<void> _chooseDay(WidgetTester tester, int day, {int from = 10}) async {
  await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, '$from'));
  await tester.pumpAndSettle();
  await _tap(tester, '$day');
}

/// Two charges of the same amount and a credit, all invented.
FakeFinanceRemote _finances({String? kind}) =>
    FakeFinanceRemote(members: [member(annaId, 'Anna', start: '2031-01-01')])
      ..householdStartDate = '2031-01-01'
      ..addMovement(
        transactionOf(
          't1',
          cents: -10000,
          date: '2031-02-10',
          counterparty: 'Banca Esempio Fondi',
        ),
        kind: kind,
      )
      ..addMovement(
        transactionOf(
          't2',
          cents: -10000,
          date: '2031-02-11',
          counterparty: 'Altro Esempio',
          minute: 1,
        ),
      )
      ..addMovement(
        transactionOf(
          't3',
          cents: 41480,
          date: '2031-02-11',
          counterparty: 'Banca Esempio Fondi',
          minute: 2,
        ),
        kind: 'saving',
      );

MovementCandidate _candidate(String id, int day) => MovementCandidate(
  lineId: 'line-$id',
  transactionId: id,
  date: DateTime(2031, 2, day),
);

Future<GoRouter> _open(
  WidgetTester tester,
  FakeInvestmentsRepository investments, {
  String? location,
  FakeFinanceRemote? finance,
}) => pumpApp(
  tester,
  location: location ?? investmentPath('f1'),
  now: _now,
  window: _tall,
  investments: investments,
  finance: finance ?? _finances(),
);

/// The purchase of [_finances]'s `t1`, linked by hand.
Map<String, Object?> _linkedBuy({String id = 'o2', String line = 'line-t1'}) =>
    operationRow(
      id: id,
      kind: 'buy',
      date: '2031-02-10',
      quantity: 11667000,
      amount: 10000,
      lineId: line,
    );

/// A payment of the plan of [planRow], or of another [plan].
Map<String, Object?> _paid(String due, {String plan = 'p1'}) => operationRow(
  id: 'paid $due',
  kind: 'buy',
  date: due,
  quantity: 11667000,
  amount: 10000,
  planId: plan,
  planDueDate: due,
);

void main() {
  group('the sheets', () {
    testWidgets('a purchase takes the movement found, with its day', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..candidates = [_candidate('t1', 10), _candidate('t2', 11)];
      final finance = _finances();
      await _open(tester, investments, finance: finance);
      await _tap(tester, buyTitle);
      expect(find.byType(MovementField), findsNothing);
      await tester.enterText(_field(paidLabel), '100');
      await _searched(tester);
      expect(investments.searches, ['buy 10000 2031-02-12']);
      expect(find.text('Addebito del 10 feb'), findsOneWidget);
      expect(find.text('−100,00$_nbsp€ · Banca Uno'), findsOneWidget);
      expect(find.text('10 feb 2031'), findsOneWidget);
      expect(find.text(linkedBuyNote), findsOneWidget);

      await _tap(tester, changeLabel);
      expect(
        find.text('−100,00$_nbsp€ · Banca Uno · Altro Esempio'),
        findsOneWidget,
      );
      await _tap(tester, "Addebito dell'11 feb");
      expect(find.text('11 feb 2031'), findsOneWidget);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.single['line'], 'line-t2');
      expect(investments.writes.single['date'], '2031-02-11');
      expect(investments.writes.single, isNot(contains('dismissed')));
    });

    testWidgets('"Nessuno": the app does not propose it again', (tester) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..candidates = [_candidate('t1', 10)];
      await _open(tester, investments);
      await _tap(tester, buyTitle);
      await tester.enterText(_field(paidLabel), '100');
      await _searched(tester);
      await _tap(tester, changeLabel);
      await _tap(tester, noMovementChoice);
      expect(find.text(noMovementText), findsOneWidget);
      expect(find.text(linkedBuyNote), findsNothing);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.single['dismissed'], true);
      expect(investments.writes.single, isNot(contains('line')));
    });

    testWidgets('a coupon and a sale look for a credit', (tester) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..candidates = [_candidate('t3', 11)];
      await _open(tester, investments);
      await _tap(tester, sellTitle);
      expect(find.text(sellNote), findsOneWidget);
      await tester.enterText(_field(soldSharesLabel), '50');
      await tester.enterText(_field(receivedLabel), '414,80');
      await _searched(tester);
      expect(investments.searches, ['sell 41480 2031-02-12']);
      expect(find.text("Accredito dell'11 feb"), findsOneWidget);
      expect(find.text('+414,80$_nbsp€ · Banca Uno'), findsOneWidget);
      expect(find.text(linkedSellNote), findsOneWidget);
      await _tap(tester, saveOperationLabel(OperationKind.sell));
      expect(investments.writes.single['line'], 'line-t3');
    });

    testWidgets('a linked one keeps its amount, until "Scollega"', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          operations: [
            operationRow(
              id: 'o2',
              kind: 'buy',
              date: '2031-02-10',
              quantity: 11667000,
              amount: 10000,
              lineId: 'line-t1',
            ),
            operationRow(),
          ],
        ),
      );
      await _open(tester, investments, finance: _finances(kind: 'saving'));
      expect(find.text('10 feb · 11,667 quote · $linkedText'), findsOneWidget);
      await _tap(tester, '10 feb · 11,667 quote · $linkedText');
      expect(tester.widget<TextField>(_field(paidLabel)).enabled, false);
      expect(tester.widget<TextField>(_field(feesLabel)).enabled, true);
      expect(find.text('Addebito del 10 feb'), findsOneWidget);
      await _tap(tester, unlinkLabel);
      // By hand: nothing is lost, it does not ask.
      expect(investments.writes.single, {'unlink': 'o2', 'version': 1});
      expect(find.byType(OperationSheet), findsNothing);
    });

    testWidgets('another amount drops the movement and its day', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..candidates = [_candidate('t1', 3)];
      await _open(tester, investments);
      await _tap(tester, buyTitle);
      await tester.enterText(_field(paidLabel), '100');
      await _searched(tester);
      expect(find.text('3 feb 2031'), findsOneWidget);
      investments.candidates = const [];
      await tester.enterText(_field(paidLabel), '1000');
      await tester.pump();
      // Gone at once, before the new search.
      expect(find.text('Addebito del 3 feb'), findsNothing);
      expect(find.text('12 feb 2031'), findsOneWidget);
      await _searched(tester);
      expect(investments.searches, [
        'buy 10000 2031-02-12',
        'buy 100000 2031-02-12',
      ]);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.single, isNot(contains('line')));
      expect(investments.writes.single['date'], '2031-02-12');
    });

    testWidgets('after a lost answer the movement chosen last stays', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..candidates = [_candidate('t1', 10), _candidate('t2', 11)]
        ..writeError = Exception('offline');
      await _open(tester, investments);
      await _tap(tester, buyTitle);
      await tester.enterText(_field(paidLabel), '100');
      await _searched(tester);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      final id = investments.writes.single['id']! as String;
      investments
        ..writes.clear()
        ..writeError = null
        ..result = const OpResult(status: 'unchanged', version: 1)
        ..data = twoFunds(
          operations: [
            _linkedBuy(id: id),
            operationRow(),
          ],
        );
      await _tap(tester, changeLabel);
      await _tap(tester, "Addebito dell'11 feb");
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes, hasLength(4));
      expect(investments.writes[0]['new'], true);
      expect(investments.writes[1], {'unlink': id, 'version': 1});
      expect(investments.writes[2]['new'], false);
      expect(investments.writes[3], {
        'link': id,
        'version': 1,
        'line': 'line-t2',
      });
      expect(find.byType(OperationSheet), findsNothing);
    });

    testWidgets('"Scollega" first saves what was typed', (tester) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(operations: [_linkedBuy(), operationRow()]),
      );
      await _open(tester, investments, finance: _finances(kind: 'saving'));
      await _tap(tester, '10 feb · 11,667 quote · $linkedText');
      await tester.enterText(_field(feesLabel), '2');
      await tester.pumpAndSettle();
      await _tap(tester, unlinkLabel);
      expect(investments.writes, hasLength(2));
      expect(investments.writes.first['operation'], 'buy');
      expect(investments.writes.first['fees'], 200);
      expect(investments.writes.last['unlink'], 'o2');
      expect(find.byType(OperationSheet), findsNothing);
    });

    testWidgets('a refusal stays in the sheet', (tester) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..candidates = [_candidate('t1', 10)]
        ..result = const OpResult(status: 'error', error: 'line_not_linkable');
      await _open(tester, investments);
      await _tap(tester, buyTitle);
      await tester.enterText(_field(paidLabel), '100');
      await _searched(tester);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(find.textContaining('non si può più collegare'), findsOneWidget);
    });
  });

  group('the proposals of H7', () {
    FakeInvestmentsRepository proposed(List<Map<String, Object?>> candidates) =>
        FakeInvestmentsRepository(
          twoFunds(
            operations: [
              operationRow(
                id: 'o2',
                kind: 'buy',
                date: '2031-02-09',
                quantity: 11667000,
                amount: 10000,
              ),
              operationRow(),
            ],
            open: [openRow('o2', candidates: candidates)],
          ),
        );

    testWidgets('links the only movement found', (tester) async {
      final investments = proposed([candidateRow('t1', date: '2031-02-10')]);
      await _open(tester, investments);
      expect(find.text('Addebito del 10 feb'), findsOneWidget);
      await _tap(tester, linkLabel);
      expect(investments.writes.single, {
        'link': 'o2',
        'version': 1,
        'line': 'line-t1',
      });
      expect(find.text(linkedSnack), findsOneWidget);
    });

    testWidgets('lets choose among more, and takes a "No"', (tester) async {
      final investments = proposed([
        candidateRow('t1', date: '2031-02-10'),
        candidateRow('t2', date: '2031-02-11'),
      ]);
      await _open(tester, investments);
      expect(find.text(candidatesText(2)), findsOneWidget);
      await _tap(tester, chooseLabel);
      expect(find.text(noMovementChoice), findsNothing);
      await _tap(tester, "Addebito dell'11 feb");
      expect(investments.writes.single['line'], 'line-t2');
      await _tap(tester, refuseLabel);
      expect(investments.writes.last, {'unlink': 'o2', 'version': 1});
    });
  });

  group('the savings plan', () {
    test('its texts', () {
      InvestmentPlan plan(Map<String, Object?> row) =>
          InvestmentPlan.fromJson(row);
      expect(planText(plan(planRow())), 'PAC · 100,00$_nbsp€ al mese');
      expect(
        planText(plan(planRow(everyMonths: 3))),
        'PAC · 100,00$_nbsp€ ogni 3 mesi',
      );
      expect(
        planText(plan(planRow(everyMonths: 12))),
        "PAC · 100,00$_nbsp€ all'anno",
      );
      expect(nextPaymentText(plan(planRow())), 'Prossimo il 10 mar');
      expect(
        nextPaymentText(plan(planRow(next: '2031-03-08'))),
        "Prossimo l'8 mar",
      );
      expect(nextPaymentText(plan(planRow(next: null))), endedPlanText);
      expect(
        nextPaymentText(plan(planRow(suspended: true))),
        suspendedPlanText,
      );
      expect(dayInMonth(DateTime(2031, 2, 3), 31), DateTime(2031, 2, 28));
    });

    testWidgets('is added from the menu, on the only bank account', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds());
      await _open(tester, investments);
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await _tap(tester, addPlanLabel);
      expect(find.text('Banca Uno'), findsOneWidget);
      expect(_button(tester, savePlanLabel).onPressed, isNull);
      await tester.enterText(_field(planAmountLabel), '100');
      await tester.enterText(_field(feesLabel), '100');
      await tester.pump();
      // The fees alone are not a payment.
      expect(_button(tester, savePlanLabel).onPressed, isNull);
      await tester.enterText(_field(feesLabel), '2');
      await tester.pump();
      // The day moves the first payment.
      await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, '12'));
      await tester.pumpAndSettle();
      await _tap(tester, '15');
      expect(find.text('15 feb 2031'), findsOneWidget);
      await _tap(tester, savePlanLabel);
      expect(investments.writes.single, {
        'plan': isA<String>(),
        'new': true,
        'version': 1,
        'account': bankId,
        'amount': 10000,
        'fees': 200,
        'every': 1,
        'day': 15,
        'start': '2031-02-15',
        'end': null,
        'auto': true,
        'suspended': false,
        'successor': null,
      });
    });

    testWidgets('a new amount holds from the next payment', (tester) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          plans: [planRow()],
          operations: [
            operationRow(
              id: 'o2',
              kind: 'buy',
              date: '2031-01-10',
              quantity: 11667000,
              amount: 10000,
              planId: 'p1',
              planDueDate: '2031-01-10',
            ),
            operationRow(),
          ],
        ),
      );
      await _open(tester, investments);
      expect(find.text(planOperationTitle), findsOneWidget);
      await _tap(tester, editPlanLabel);
      expect(find.text(planStartLabel), findsNothing);
      expect(find.text(planFromLabel), findsNothing);
      // The switch alone does not close the plan.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await _tap(tester, savePlanLabel);
      expect(investments.writes.single['auto'], false);
      expect(investments.writes.single['start'], '2031-01-10');
      expect(investments.writes.single['version'], 4);

      await _tap(tester, editPlanLabel);
      await tester.enterText(_field(planAmountLabel), '150');
      await tester.pumpAndSettle();
      expect(find.text(planFromLabel), findsOneWidget);
      expect(find.text('10 mar 2031'), findsOneWidget);
      await _tap(tester, savePlanLabel);
      expect(investments.writes.last['amount'], 15000);
      expect(investments.writes.last['start'], '2031-03-10');
      expect(investments.writes.last['successor'], isA<String>());
    });

    testWidgets('a new day follows the period of the plan', (tester) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          plans: [planRow(everyMonths: 3, next: '2031-04-10')],
          operations: [_paid('2031-01-10'), operationRow()],
        ),
      );
      await _open(tester, investments);
      await _tap(tester, editPlanLabel);
      await _chooseDay(tester, 20);
      expect(find.text('20 apr 2031'), findsOneWidget);
      await _tap(tester, savePlanLabel);
      expect(investments.writes.single['start'], '2031-04-20');
      expect(investments.writes.single['day'], 20);
    });

    testWidgets('without payments of its own it is only corrected', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          plans: [planRow(start: '2031-02-10')],
          operations: [
            _paid('2031-01-10', plan: 'p0'),
            operationRow(),
          ],
        ),
      );
      await _open(tester, investments);
      await _tap(tester, editPlanLabel);
      expect(find.text(planStartLabel), findsOneWidget);
      await tester.enterText(_field(planAmountLabel), '150');
      await tester.pumpAndSettle();
      expect(find.text(planFromLabel), findsNothing);
      await _tap(tester, savePlanLabel);
      expect(investments.writes.single['start'], '2031-02-10');
      expect(investments.writes.single['amount'], 15000);
    });

    testWidgets('a new one starts from a day still to come', (tester) async {
      final investments = FakeInvestmentsRepository(twoFunds());
      await _open(tester, investments);
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await _tap(tester, addPlanLabel);
      await _chooseDay(tester, 8, from: 12);
      expect(find.text('8 mar 2031'), findsOneWidget);
    });

    testWidgets('is suspended, resumed and removed', (tester) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(plans: [planRow()]),
      );
      await _open(tester, investments);
      investments.data = twoFunds(plans: [planRow(suspended: true)]);
      await _tap(tester, editPlanLabel);
      await _tap(tester, suspendPlanLabel);
      expect(investments.writes.single['suspended'], true);
      expect(find.text(suspendedPlanText), findsOneWidget);
      await _tap(tester, editPlanLabel);
      await _tap(tester, resumePlanLabel);
      expect(investments.writes.last['suspended'], false);
      investments.data = twoFunds();
      await _tap(tester, editPlanLabel);
      await _tap(tester, deletePlanLabel);
      expect(investments.writes, hasLength(2));
      await _tap(tester, deletePlanLabel);
      expect(investments.writes.last, {'delete plan': 'p1', 'version': 4});
      expect(find.text(editPlanLabel), findsNothing);
    });

    testWidgets('a payment not found: by hand, or skipped with "Annulla"', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          plans: [planRow()],
          payments: [paymentRow(due: '2031-01-10')],
        ),
      );
      final router = await _open(tester, investments);
      expect(find.text('Versamento del 10 gen non trovato'), findsOneWidget);
      await _tap(tester, skipPaymentLabel);
      await _tap(tester, undoLabel);
      expect(investments.writes, [
        {'skip': 'p1 2031-01-10', 'skipped': true},
        {'skip': 'p1 2031-01-10', 'skipped': false},
      ]);
      // "Annulla" works after H7 is closed too.
      await _tap(tester, skipPaymentLabel);
      router.go(accountsPath);
      await tester.pumpAndSettle();
      await _tap(tester, undoLabel);
      expect(investments.writes, hasLength(4));
      expect(investments.writes.last['skipped'], false);
      router.go(investmentPath('f1'));
      await tester.pumpAndSettle();
      await _tap(tester, enterPaymentLabel);
      expect(find.text('10 gen 2031'), findsOneWidget);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.last, {
        'operation': 'buy',
        'id': isA<String>(),
        'new': true,
        'date': '2031-01-10',
        'shares': null,
        'amount': 10000,
        'fees': 200,
        'price': null,
        'payment': 'p1 2031-01-10',
      });
    });

    testWidgets('a payment with two movements: the one chosen', (tester) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          plans: [planRow()],
          payments: [
            paymentRow(
              status: 'proposed',
              candidates: [
                candidateRow('t1', date: '2031-02-10'),
                candidateRow('t2', date: '2031-02-11'),
              ],
            ),
          ],
        ),
      );
      await _open(tester, investments);
      expect(find.text('Versamento del 10 feb'), findsOneWidget);
      await _tap(tester, chooseLabel);
      await _tap(tester, "Addebito dell'11 feb");
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.single['line'], 'line-t2');
      expect(investments.writes.single['payment'], 'p1 2031-02-10');
      expect(investments.writes.single['date'], '2031-02-11');
      expect(investments.searches, isEmpty);
    });

    testWidgets('an account without a bank: only by hand', (tester) async {
      await _open(
        tester,
        FakeInvestmentsRepository(
          twoFunds(
            plans: [planRow()],
            payments: [paymentRow(status: 'manual')],
          ),
        ),
      );
      expect(find.text('Versamento del 10 feb'), findsOneWidget);
      expect(find.text(accountByHandText), findsOneWidget);
      expect(find.text(enterPaymentLabel), findsOneWidget);
    });

    testWidgets('"Completa": the shares estimated, and "Scollega" asks', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          plans: [planRow()],
          operations: [
            operationRow(
              id: 'o2',
              kind: 'buy',
              date: '2031-02-10',
              quantity: null,
              amount: 10000,
              fees: 200,
              lineId: 'line-t1',
              automatic: true,
              planId: 'p1',
              planDueDate: '2031-02-10',
            ),
            operationRow(),
          ],
          open: [openRow('o2', estimate: 11666667)],
        ),
      );
      await _open(tester, investments, finance: _finances(kind: 'saving'));
      expect(find.text('10 feb · $automaticText'), findsOneWidget);
      expect(find.text('$planOperationTitle · 100,00$_nbsp€'), findsOneWidget);
      await _tap(tester, completeLabel);
      expect(find.text(completePaymentTitle), findsOneWidget);
      expect(find.text('8,4000'), findsOneWidget);
      expect(find.text('11,667'), findsOneWidget);
      expect(find.text(estimateNote), findsOneWidget);
      await _tap(tester, confirmSharesLabel);
      expect(investments.writes.single['shares'], 11667000);
      // The price of another day is not one of this day.
      expect(investments.writes.single['price'], isNull);

      await _tap(tester, completeLabel);
      await _tap(tester, unlinkLabel);
      expect(find.text(unlinkAutomaticText), findsOneWidget);
      expect(investments.writes, hasLength(1));
      await _tap(tester, unlinkLabel);
      expect(investments.writes.last, {'unlink': 'o2', 'version': 1});
    });

    testWidgets('offline only reads', (tester) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(plans: [planRow()], payments: [paymentRow()]),
      );
      await _open(tester, investments);
      investments.error = TimeoutException('no answer');
      await tester.fling(find.text('Quote'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      for (final label in [
        editPlanLabel,
        skipPaymentLabel,
        enterPaymentLabel,
      ]) {
        final button = tester.widget<TextButton>(
          find.widgetWithText(TextButton, label),
        );
        expect(button.onPressed, isNull, reason: label);
      }
    });

    testWidgets('fits with the text at 200%', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
        tester,
        FakeInvestmentsRepository(
          twoFunds(plans: [planRow()], payments: [paymentRow()]),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text(editPlanLabel));
      await tester.pumpAndSettle();
      await _tap(tester, editPlanLabel);
      expect(tester.takeException(), isNull);
    });
  });

  group('E1', () {
    testWidgets('a saving goes to an investment, as a new purchase', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds());
      final finance = _finances(kind: 'saving');
      await _open(
        tester,
        investments,
        location: '$transactionsPath/t1',
        finance: finance,
      );
      await _tap(tester, investmentChoiceTitle);
      expect(find.text('Addebito del 10 feb · −100,00$_nbsp€'), findsOneWidget);
      await _tap(tester, 'Fondo Obbligazionario Esempio');
      await _tap(tester, continueWithBuyLabel);
      expect(tester.widget<TextField>(_field(paidLabel)).enabled, false);
      expect(find.text('100,00'), findsOneWidget);
      investments.data = twoFunds(operations: [_linkedBuy(), operationRow()]);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.single['line'], 'line-t1');
      expect(investments.writes.single['date'], '2031-02-10');
      expect(investments.writes.single['amount'], 10000);
      expect(find.text(linkedSnack), findsOneWidget);
    });

    testWidgets('saved with "Nessuno" it is not said linked', (tester) async {
      final investments = FakeInvestmentsRepository(twoFunds());
      await _open(
        tester,
        investments,
        location: '$transactionsPath/t1',
        finance: _finances(kind: 'saving'),
      );
      await _tap(tester, investmentChoiceTitle);
      await _tap(tester, continueWithBuyLabel);
      await _tap(tester, changeLabel);
      await _tap(tester, noMovementChoice);
      await _tap(tester, saveOperationLabel(OperationKind.buy));
      expect(investments.writes.single, isNot(contains('line')));
      expect(find.text(linkedSnack), findsNothing);
      expect(find.text(savedInvestmentSnack), findsOneWidget);
    });

    testWidgets('a purchase already there is linked, not entered twice', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          operations: [
            operationRow(
              id: 'o2',
              kind: 'buy',
              date: '2031-02-08',
              quantity: 11667000,
              amount: 10000,
            ),
            operationRow(),
          ],
        ),
      );
      await _open(
        tester,
        investments,
        location: '$transactionsPath/t1',
        finance: _finances(kind: 'saving'),
      );
      await _tap(tester, investmentChoiceTitle);
      await _tap(tester, "Collega l'acquisto dell'8 feb");
      expect(investments.writes.single, {
        'link': 'o2',
        'version': 1,
        'line': 'line-t1',
      });
    });

    testWidgets('a credit is a sale; "Nessuno" changes nothing', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds());
      await _open(tester, investments, location: '$transactionsPath/t3');
      await _tap(tester, investmentChoiceTitle);
      expect(find.text(continueWithSellLabel), findsOneWidget);
      await _tap(tester, noInvestmentNote);
      await _tap(tester, closeChoiceLabel);
      expect(investments.writes, isEmpty);
    });

    testWidgets('a linked one opens the investment, and is unlinked', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          operations: [
            operationRow(
              id: 'o2',
              kind: 'buy',
              date: '2031-02-10',
              quantity: 11667000,
              amount: 10000,
              lineId: 'line-t1',
            ),
            operationRow(),
          ],
        ),
      );
      final router = await _open(
        tester,
        investments,
        location: '$transactionsPath/t1',
        finance: _finances(kind: 'saving'),
      );
      expect(find.text('Annulla prima il collegamento'), findsOneWidget);
      final kind = tester.widget<DetailEntry>(
        find.widgetWithText(DetailEntry, 'Tipo'),
      );
      expect(kind.onTap, isNull);
      await _tap(tester, 'Fondo Azionario Esempio');
      expect(find.byType(InvestmentDetailScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      investments.data = twoFunds();
      await _tap(tester, unlinkInvestmentLabel);
      expect(investments.writes.single, {'unlink': 'o2', 'version': 1});
      expect(find.text(unlinkedSnack), findsOneWidget);
      expect(find.text(noMovementChoice), findsOneWidget);
    });

    testWidgets('with more linked lines, the one to unlink is chosen', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        twoFunds(
          operations: [
            _linkedBuy()..['amount_cents'] = 6000,
            _linkedBuy(id: 'o3', line: 'line-t1-2')
              ..['investment_id'] = 'f2'
              ..['amount_cents'] = 4000,
            operationRow(),
          ],
        ),
      );
      final finance = _finances(kind: 'saving');
      for (final (id, cents) in [('line-t1', -6000), ('line-t1-2', -4000)]) {
        finance.lines[id] = lineOf(
          id,
          transactionId: 't1',
          cents: cents,
          date: '2031-02-10',
          kind: 'saving',
        );
      }
      finance.shares
        ..removeWhere((share) => share.lineId == 'line-t1')
        ..add(shareOf('line-t1', annaId, -6000))
        ..add(shareOf('line-t1-2', annaId, -4000));
      await _open(
        tester,
        investments,
        location: '$transactionsPath/t1',
        finance: finance,
      );
      await tester.tap(find.byTooltip('Altre azioni'));
      await tester.pumpAndSettle();
      await _tap(tester, unlinkInvestmentLabel);
      expect(investments.writes, isEmpty);
      expect(find.text('40,00$_nbsp€'), findsWidgets);
      await _tap(tester, 'Fondo Obbligazionario Esempio');
      expect(investments.writes.single['unlink'], 'o3');
    });

    testWidgets('a fund sold entirely shows for the sale already there', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(
        investmentsOf(
          [investmentRow(quantity: 0, cost: 0, value: 0)],
          operations: [
            operationRow(
              id: 'o2',
              kind: 'sell',
              date: '2031-02-09',
              amount: 41480,
            ),
            operationRow(),
          ],
        ),
      );
      await _open(tester, investments, location: '$transactionsPath/t3');
      await _tap(tester, investmentChoiceTitle);
      expect(find.text(continueWithSellLabel), findsNothing);
      await _tap(tester, 'Collega la vendita del 9 feb');
      expect(investments.writes.single['link'], 'o2');
    });

    testWidgets('without investments, or for an expense, nothing shows', (
      tester,
    ) async {
      await _open(
        tester,
        FakeInvestmentsRepository(),
        location: '$transactionsPath/t1',
        finance: _finances(kind: 'saving'),
      );
      expect(find.text(investmentChoiceTitle), findsNothing);
      final investments = FakeInvestmentsRepository(twoFunds());
      await _open(
        tester,
        investments,
        location: '$transactionsPath/t2',
        finance: _finances(),
      );
      expect(find.text(investmentChoiceTitle), findsNothing);
      expect(investments.reads, isEmpty);
    });
  });
}
