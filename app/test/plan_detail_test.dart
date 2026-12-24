import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/plans/plan_detail_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The time of the device: the instalments are of the days before.
final _now = DateTime(2031, 12, 6, 9, 40);

/// A plan in 3 instalments of the PayPal account of Anna, bought before
/// the start date, with one instalment before it and one arrived; all
/// invented.
FakeFinanceRemote _finances({String? categoryId, bool shared = false}) {
  final finance = FakeFinanceRemote(unclassified: 1)
    ..plans = [
      planOf(
        'p1',
        merchant: 'Abbigliamento Esempio',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-02-13',
        beforeStart: 1,
        categoryId: categoryId,
      ),
    ]
    ..addMovement(
      transactionOf(
        'r2',
        cents: -3333,
        date: '2031-12-02',
        counterparty: 'Abbigliamento Esempio',
        accountId: paypalId,
        planId: 'p1',
      ),
      kind: categoryId == null ? null : 'expense',
      categoryId: categoryId,
    );
  if (shared) {
    finance.planShares = [
      const CachedPlanShare(planId: 'p1', memberId: annaId, weight: '1'),
      const CachedPlanShare(planId: 'p1', memberId: brunoId, weight: '1'),
    ];
  }
  return finance;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _chooseGrocery(WidgetTester tester) async {
  await _tap(tester, 'Categoria');
  await _tap(tester, 'Cibo');
  await _tap(tester, 'Alimentari');
}

void main() {
  usePhoneWindow();

  testWidgets('a plan to classify from Da classificare: the plan, the '
      'instalments, "Classifica", "Classificato" and the list', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    final router = await pumpApp(
      tester,
      location: planPath('p1', inbox: true),
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlanDetailScreen), findsOneWidget);
    expect(find.text('1 di 1'), findsOneWidget);
    expect(find.text('Abbigliamento Esempio'), findsOneWidget);
    expect(find.text('Piano in 3 rate · PayPal'), findsOneWidget);
    expect(find.text('Acquisto del 13 feb, prima dell’inizio'), findsOneWidget);
    expect(find.text('2/3 pagate'), findsOneWidget);
    expect(find.textContaining('Da pagare 33,33'), findsOneWidget);
    expect(find.text('Rata 1/3'), findsOneWidget);
    expect(find.text('Prima dell’inizio'), findsOneWidget);
    expect(find.text('Rata 2/3'), findsOneWidget);
    expect(find.text('2 dic'), findsOneWidget);
    expect(find.text('Da classificare'), findsOneWidget);
    expect(find.text('Rata 3/3'), findsOneWidget);
    expect(find.text('prevista ~1° gen'), findsOneWidget);
    expect(find.text('Mia'), findsOneWidget);

    final classify = find.widgetWithText(FilledButton, 'Classifica');
    expect(tester.widget<FilledButton>(classify).onPressed, isNull);
    await _chooseGrocery(tester);
    expect(find.text('Cibo › Alimentari'), findsOneWidget);
    await tester.tap(classify);
    await tester.pumpAndSettle();

    final (name, args) = server.directCalls.single;
    expect(name, 'classify_plan');
    expect(args['category_id'], groceryId);
    expect(args['shares'], {'mode': 'payer_only'});
    expect(find.text('Classificato'), findsOneWidget);
    // Nothing else to classify: back to the list.
    expect(router.location, transactionsPath);
  });

  testWidgets('a plan classified and shared: the shares of the total, the '
      'note, a change saved at once', (tester) async {
    final finance = _finances(categoryId: groceryId, shared: true);
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: planPath('p1'),
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.pumpAndSettle();

    expect(find.text('Condivisa con Bruno'), findsOneWidget);
    expect(
      find.text(
        'Vale per le prossime rate e per quelle ancora da classificare.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Classifica'), findsNothing);
    expect(find.text('Da classificare'), findsNothing);

    // Only categories of expenses.
    await _tap(tester, 'Categoria');
    expect(find.text('Stipendio'), findsNothing);
    Navigator.of(tester.element(find.text('Cibo').last)).pop();
    await tester.pumpAndSettle();

    // The shares, saved at the confirmation of the sheet.
    await _tap(tester, 'Ripartizione');
    await _tap(tester, 'Mia');
    await _tap(tester, 'Conferma');
    expect(
      find.text('Applicare anche alla rata già classificata?'),
      findsOneWidget,
    );
    expect(
      find.text('La nuova ripartizione vale per le rate future.'),
      findsOneWidget,
    );
    await _tap(tester, 'Solo alle prossime');
    final (name, args) = server.directCalls.single;
    expect(name, 'classify_plan');
    expect(args['category_id'], groceryId);
    expect(args['shares'], {'mode': 'payer_only'});
    expect(args['include_classified'], isFalse);
    expect(find.text('Piano classificato'), findsOneWidget);
  });

  testWidgets('a change also on the instalments already classified, with '
      'one that could not take it', (tester) async {
    final finance = _finances(categoryId: groceryId, shared: true);
    final server = FakeClassificationRemote(finance)
      ..directAnswers['classify_plan'] = [
        const PlanResult(
          result: OpResult(status: 'ok', version: 2),
          notUpdated: 1,
        ),
      ];
    await pumpApp(
      tester,
      location: planPath('p1'),
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'Ripartizione');
    await _tap(tester, 'Mia');
    await _tap(tester, 'Conferma');
    // Closed without an answer: nothing is saved.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(server.directCalls, isEmpty);

    await _tap(tester, 'Ripartizione');
    await _tap(tester, 'Mia');
    await _tap(tester, 'Conferma');
    await _tap(tester, 'Sì, anche a quella');
    expect(server.directCalls.single.$2['include_classified'], isTrue);
    expect(
      find.text('Piano classificato · 1 rata non aggiornata'),
      findsOneWidget,
    );
  });

  testWidgets('"Annulla il piano" and "Ripristina il piano"', (tester) async {
    final finance = _finances(categoryId: groceryId);
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: planPath('p1'),
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    await _tap(tester, planCancelLabel);
    expect(find.text(planCancelTitle), findsOneWidget);
    await _tap(tester, planCancelAction);
    expect(server.directCalls.single.$1, 'cancel_plan');
    expect(find.text(planCancelledSnack), findsOneWidget);
    expect(find.text(planCancelledText), findsOneWidget);
    expect(find.textContaining('Da pagare'), findsNothing);
    expect(find.text('Rata 3/3'), findsNothing);
    expect(find.byTooltip('Altre azioni'), findsNothing);

    // From the instalment back to the cancelled plan.
    await _tap(tester, 'Rata 2/3');
    await _tap(tester, 'Piano annullato · Abbigliamento Esempio');
    // The snackbar goes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _tap(tester, planRestoreAction);
    expect(server.directCalls.last.$1, 'restore_plan');
    expect(server.directCalls.last.$2['version'], 2);
    expect(find.text(planRestoredSnack), findsOneWidget);
    expect(find.text('Rata 3/3'), findsOneWidget);
  });

  testWidgets('the classification of the plan with a partial outcome', (
    tester,
  ) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance)
      ..directAnswers['classify_plan'] = [
        const PlanResult(
          result: OpResult(status: 'ok', version: 2),
          notClassified: 1,
        ),
      ];
    await pumpApp(
      tester,
      location: planPath('p1'),
      now: _now,
      finance: finance,
      classification: server,
    );
    await tester.pumpAndSettle();
    await _chooseGrocery(tester);
    await _tap(tester, 'Classifica');
    expect(
      find.text('Piano classificato · 1 rata da classificare a parte'),
      findsOneWidget,
    );
  });

  testWidgets('an instalment opens its E1, with the plan in Collegamenti', (
    tester,
  ) async {
    final finance = _finances();
    await pumpApp(
      tester,
      location: planPath('p1'),
      now: _now,
      finance: finance,
      classification: FakeClassificationRemote(finance),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'Rata 2/3');
    expect(find.byType(TransactionDetailScreen), findsOneWidget);
    expect(
      find.text('Piano in 3 rate · Abbigliamento Esempio'),
      findsOneWidget,
    );
  });

  testWidgets('an instalment that could not take the classification of the '
      'plan says so', (tester) async {
    final finance = _finances(categoryId: groceryId);
    finance.lines['line-r2'] = lineOf(
      'line-r2',
      transactionId: 'r2',
      cents: -3333,
      date: '2031-12-02',
      planId: 'p1',
      counterparty: 'Abbigliamento Esempio',
    );
    await pumpApp(
      tester,
      location: '$transactionsPath/r2',
      now: _now,
      finance: finance,
      classification: FakeClassificationRemote(finance),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Questa rata non ha potuto prendere la classificazione del piano. '
        'Classificala qui.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a plan not in the cache: "Movimento non disponibile"', (
    tester,
  ) async {
    await pumpApp(
      tester,
      location: planPath('altro'),
      now: _now,
      finance: _finances(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Movimento non disponibile'), findsOneWidget);
  });
}
