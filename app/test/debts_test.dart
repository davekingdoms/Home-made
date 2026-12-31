import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/repayment_step.dart';
import 'package:homemade/features/finance/detail/settle_sheet.dart';
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/repaid_sheet.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/amount_input.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 12, 6, 9, 40);

const _marta = CachedContact(id: 'marta', name: 'Marta', archived: false);
const _dario = CachedContact(id: 'dario', name: 'Dario', archived: false);
const _old = CachedContact(id: 'old', name: 'Luca', archived: true);

String _euro(int cents) => Money(cents).format();

/// Marta paid 40,00 € at Pizzeria di prova for Anna on [date]; an outflow of
/// 60,00 € to classify, one of 15,00 €.
FakeFinanceRemote _finances({
  String date = '2031-12-01',
  bool alone = true,
  bool advance = false,
}) {
  final finance =
      FakeFinanceRemote(
          unclassified: 0,
          members: alone ? [member(annaId, 'Anna')] : null,
        )
        ..addMovement(
          transactionOf(
            'd1',
            cents: -4000,
            date: date,
            counterparty: 'Pizzeria di prova',
            accountId: null,
            source: 'manual',
          ),
          kind: 'expense',
          categoryId: groceryId,
        )
        ..addMovement(
          transactionOf(
            'out',
            cents: -6000,
            date: '2031-12-05',
            counterparty: 'Bonifico di prova',
            minute: 4,
          ),
        )
        ..addMovement(
          transactionOf(
            'small',
            cents: -1500,
            date: '2031-12-04',
            counterparty: 'Uscita di prova',
            minute: 3,
          ),
        );
  finance.contacts.addAll(const [_marta, _dario, _old]);
  finance.debts.add(
    const CachedDebt(
      id: 'debt-d1',
      transactionId: 'd1',
      contactId: 'marta',
      version: 1,
    ),
  );
  if (advance) {
    finance
      ..addMovement(
        transactionOf(
          'a1',
          cents: -10000,
          date: '2031-12-02',
          counterparty: 'Cinema Esempio',
        ),
        kind: 'advance',
        categoryId: groceryId,
      )
      ..addMovement(
        transactionOf(
          'in',
          cents: 7000,
          date: '2031-12-05',
          counterparty: 'Marta Esempio',
          minute: 5,
        ),
      )
      ..advances.add(
        const CachedAdvance(
          id: 'advance-a1',
          lineId: 'line-a1',
          contactId: 'marta',
          contactName: 'Marta',
          expectedCents: 10000,
          writtenOff: false,
          version: 1,
        ),
      );
  }
  return finance;
}

/// [cents] of the debt given back with a movement [id] of the bank.
void _givenBack(FakeFinanceRemote finance, int cents, {String id = 'r1'}) {
  finance
    ..addMovement(
      transactionOf(
        id,
        cents: -cents,
        date: '2031-12-03',
        counterparty: 'Marta Esempio',
      ),
      kind: 'repayment',
    )
    ..debtRepayments.add(
      CachedDebtRepayment(
        debtId: 'debt-d1',
        lineId: 'line-$id',
        amountCents: cents,
      ),
    );
}

/// The debt against 40,00 € of the advance, and the inflow for the other
/// 60,00 €.
void _settled(FakeFinanceRemote finance) {
  finance
    ..addMovement(
      transactionOf(
        'off-in',
        cents: 4000,
        date: '2031-12-05',
        accountId: null,
        source: 'offset',
      ),
      kind: 'refund',
    )
    ..addMovement(
      transactionOf(
        'off-out',
        cents: -4000,
        date: '2031-12-05',
        accountId: null,
        source: 'offset',
      ),
      kind: 'repayment',
    )
    ..addMovement(
      transactionOf(
        'paid',
        cents: 6000,
        date: '2031-12-05',
        counterparty: 'Marta Esempio',
      ),
      kind: 'refund',
    )
    ..repayments.addAll(const [
      CachedRepayment(
        advanceId: 'advance-a1',
        lineId: 'line-off-in',
        amountCents: 4000,
      ),
      CachedRepayment(
        advanceId: 'advance-a1',
        lineId: 'line-paid',
        amountCents: 6000,
      ),
    ])
    ..debtRepayments.add(
      const CachedDebtRepayment(
        debtId: 'debt-d1',
        lineId: 'line-off-out',
        amountCents: 4000,
      ),
    )
    ..personSettlements.add(
      CachedPersonSettlement(
        id: 's1',
        contactId: 'marta',
        createdAt: serverTime(0),
      ),
    )
    ..personSettlementLines.add(
      const CachedPersonSettlementLine(lineId: 'line-paid', settlementId: 's1'),
    )
    ..offsets.add(
      const CachedOffset(
        refundTransactionId: 'off-in',
        repaymentTransactionId: 'off-out',
        settlementId: 's1',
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

void main() {
  Future<GoRouter> open(
    WidgetTester tester,
    String location,
    FakeFinanceRemote finance, {
    FakeClassificationRemote? server,
  }) async {
    final router = await pumpApp(
      tester,
      location: location,
      now: _now,
      window: const Size(390, 1600),
      finance: finance,
      classification: server ?? FakeClassificationRemote(finance),
      summary: FakeSummaryRepository(
        finance.members.length == 1 ? _alone() : summaryData(),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  FilledButton button(WidgetTester tester, String text) =>
      tester.widget(find.widgetWithText(FilledButton, text));

  Future<void> menu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Symbols.more_vert_rounded).last);
    await tester.pumpAndSettle();
  }

  group('settlePlan', () {
    const a = (id: 'a', residual: 10000);
    const b = (id: 'b', residual: 2000);
    const d = (id: 'd', residual: 4000);
    const e = (id: 'e', residual: 3000);

    test('without a movement the two sides close for the same amount', () {
      final plan = settlePlan(advances: [a], debts: [d, e])!;
      expect(plan.advances, {'a': 7000});
      expect(plan.debts, {'d': 4000, 'e': 3000});
      expect(plan.offsetCents, 7000);
      expect(plan.paidCents, 0);
      expect(settlePlan(advances: [a], debts: []), isNull);
      expect(settlePlan(advances: [], debts: []), isNull);
    });

    test('a movement of the difference closes everything', () {
      final plan = settlePlan(advances: [a], debts: [d], movementCents: 6000)!;
      expect(plan.advances, {'a': 10000});
      expect(plan.debts, {'d': 4000});
      expect(plan.offsetCents, 4000);
      expect(plan.paidCents, 6000);
      expect(plan.restCents, 0);
    });

    test('less: the last item stays open; more: the rest is over', () {
      final less = settlePlan(
        advances: [a, b],
        debts: [d],
        movementCents: 7000,
      )!;
      expect(less.advances, {'a': 10000, 'b': 1000});
      expect(less.debts, {'d': 4000});
      final more = settlePlan(advances: [a], debts: [d], movementCents: 7000)!;
      expect(more.paidCents, 6000);
      expect(more.restCents, 1000);
      expect(more.toJson(), {
        'advances': [
          {'id': 'a', 'amount_cents': 10000},
        ],
        'debts': [
          {'id': 'd', 'amount_cents': 4000},
        ],
      });
    });

    test('an outflow pays when the own member owes more', () {
      final plan = settlePlan(
        advances: [b],
        debts: [d, e],
        movementCents: -5000,
      )!;
      expect(plan.advances, {'b': 2000});
      expect(plan.debts, {'d': 4000, 'e': 3000});
      expect(plan.paidCents, 5000);
    });

    test('a movement in the wrong direction settles nothing', () {
      expect(
        settlePlan(advances: [a], debts: [d], movementCents: -6000),
        isNull,
      );
      expect(settlePlan(advances: [b], debts: [d], movementCents: 100), isNull);
      expect(
        settlePlan(
          advances: [(id: 'a', residual: 4000)],
          debts: [d],
          movementCents: 4000,
        ),
        isNull,
      );
    });
  });

  test('what is left of the debts, open and closed', () {
    final snapshot = snapshotOf(
      transactions: [
        for (final (id, day) in [('t1', '01'), ('t2', '02')])
          transactionOf(
            id,
            cents: -4000,
            date: '2031-12-$day',
            accountId: null,
          ),
      ],
      lines: [
        for (final (id, day) in [('t1', '01'), ('t2', '02')])
          lineOf(
            'l$id',
            transactionId: id,
            cents: -4000,
            date: '2031-12-$day',
            kind: 'expense',
          ),
        for (final id in ['r1', 'r2'])
          lineOf(
            id,
            transactionId: 't$id',
            cents: -2000,
            date: '2031-12-05',
            kind: 'repayment',
          ),
      ],
      contacts: const [_marta],
      debts: const [
        CachedDebt(
          id: 'd1',
          transactionId: 't1',
          contactId: 'marta',
          version: 1,
        ),
        CachedDebt(
          id: 'd2',
          transactionId: 't2',
          contactId: 'gone',
          version: 1,
        ),
      ],
      debtRepayments: const [
        CachedDebtRepayment(debtId: 'd1', lineId: 'r1', amountCents: 2000),
        CachedDebtRepayment(debtId: 'd1', lineId: 'r2', amountCents: 2000),
      ],
    );
    expect(
      [for (final one in owedDebts(snapshot)) (one.debt.id, one.residual)],
      [('d2', 4000), ('d1', 0)],
    );
    expect(openDebts(snapshot).single.name, 'Persona');
    expect(debtOf(snapshot, 't1')!.repaidOn, '2031-12-05');
    expect(debtOf(snapshot, 'other'), isNull);
    expect(owedDebts(null), isEmpty);
  });

  test('only a free outflow of an own account, in euro, gives back', () {
    CachedLine line(
      String id, {
      int cents = -4000,
      String? kind,
      String paidBy = annaId,
      String date = '2031-12-05',
    }) => lineOf(
      id,
      transactionId: 't-$id',
      cents: cents,
      date: date,
      kind: kind,
      paidBy: paidBy,
    );
    final lines = [
      line('debt', date: '2031-12-03', kind: 'expense'),
      line('new'),
      line('spent', kind: 'expense'),
      line('in', cents: 4000),
      line('linked', kind: 'repayment'),
      line('bruno', paidBy: brunoId),
      line('early', date: '2031-12-02'),
      line('nowhere'),
    ];
    final snapshot = snapshotOf(
      lines: lines,
      transactions: [
        for (final one in lines)
          transactionOf(
            one.transactionId,
            cents: one.amountCents,
            date: one.movementDate,
            accountId: one.id == 'nowhere' || one.id == 'debt' ? null : bankId,
          ),
      ],
      contacts: const [_marta],
      debts: const [
        CachedDebt(
          id: 'd',
          transactionId: 't-debt',
          contactId: 'marta',
          version: 1,
        ),
      ],
    );
    final owed = owedDebts(snapshot).single;
    expect(
      [for (final one in repaymentCandidates(snapshot, owed)) one.id],
      ['new', 'spent'],
    );
  });

  group('F2', () {
    testWidgets('"Pagato da" a person, also alone in the household', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, '/finance/new/expense', finance, server: server);
      await typeAmount(tester, '24');
      await _tap(tester, 'Categoria');
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Alimentari');
      await _tap(tester, payerTitle);
      expect(find.text(payerPeopleTitle), findsOneWidget);
      expect(find.text(payerPeopleNote), findsOneWidget);
      // An archived person is not offered.
      expect(find.text('Luca'), findsNothing);
      await _tap(tester, 'Marta');

      expect(find.text(noAccountValue), findsOneWidget);
      expect(find.text(creditorNote('Marta', _euro(2400))), findsOneWidget);
      await _tap(tester, saveLabel);
      final call = server.movementCalls.single;
      expect(call['creditor_contact_id'], 'marta');
      expect(call['account_id'], isNull);
      expect(call['paid_by_member_id'], isNull);
      expect(finance.debts.last.contactId, 'marta');
    });

    testWidgets('back to the own member the account is there again', (
      tester,
    ) async {
      final finance = _finances(alone: false);
      final server = FakeClassificationRemote(finance);
      await open(tester, '/finance/new/expense', finance, server: server);
      await _tap(tester, payerTitle);
      await _tap(tester, 'Marta');
      expect(find.text(noAccountValue), findsOneWidget);
      await _tap(tester, payerTitle);
      await _tap(tester, 'Tu');
      expect(find.text(noAccountValue), findsNothing);
      // An income has no payer: the person goes.
      await _tap(tester, payerTitle);
      await _tap(tester, 'Marta');
      await _tap(tester, 'Entrata');
      expect(find.text(noAccountValue), findsNothing);
      await _tap(tester, 'Spesa');
      expect(find.text('Marta'), findsNothing);
    });

    testWidgets('"Nuova persona" goes in the address book and is chosen', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, '/finance/new/expense', finance, server: server);
      await _tap(tester, payerTitle);
      await _tap(tester, newPersonOption);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Livia',
      );
      await tester.pump();
      await _tap(tester, 'Aggiungi');
      expect(server.directCalls.single.$1, 'insert_contact');
      expect(find.text('Livia'), findsOneWidget);
      expect(find.text(noAccountValue), findsOneWidget);
    });
  });

  group('E5, Restituzione', () {
    testWidgets('a larger outflow is split, the rest an expense', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/out', finance, server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Restituzione');
      expect(button(tester, 'Abbina').onPressed, isNull);
      await _tap(tester, 'Marta · Pizzeria di prova');
      expect(find.textContaining('restano da classificare'), findsOneWidget);
      // One item only: nothing to settle.
      expect(find.text('Pareggia con Marta'), findsNothing);
      await _tap(tester, 'Categoria del resto');
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Alimentari');
      await _tap(tester, 'Abbina');

      final (name, args) = server.directCalls.single;
      expect(name, 'link_repayment');
      expect(args['line_id'], 'line-out');
      expect(args['debt_id'], 'debt-d1');
      expect(args['amount_cents'], 4000);
      expect(args['repayment_line_id'], isNotNull);
      expect((args['rest']! as Map)['category_id'], groceryId);
      expect(find.text('Restituzione abbinata'), findsOneWidget);
      expect(find.text('2 righe'), findsOneWidget);
      expect(finance.debtRepayments.single.amountCents, 4000);
    });

    testWidgets('a smaller one leaves the debt open, then "Annulla la '
        'restituzione"', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/small', finance, server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Restituzione');
      await _tap(tester, 'Marta · Pizzeria di prova');
      expect(find.text('Resta da restituire ${_euro(2500)}.'), findsOneWidget);
      await _tap(tester, 'Abbina');
      expect(server.directCalls.single.$2['repayment_line_id'], isNull);
      const link = 'Per la spesa pagata da Marta · 1° dic · Pizzeria di prova';
      expect(find.text(link), findsOneWidget);

      await menu(tester);
      await _tap(tester, repaymentCancelLabel);
      await _tap(tester, repaymentCancelAction);
      expect(server.directCalls.last.$1, 'cancel_repayment');
      expect(find.text(repaymentCancelledSnack), findsOneWidget);
      expect(find.text(link), findsNothing);
    });

    testWidgets('a refusal stays in the sheet', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..directAnswers['link_repayment'] = [
          const OpResult(status: 'error', error: 'not_found'),
        ];
      await open(tester, '$transactionsPath/small', finance, server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Restituzione');
      await _tap(tester, 'Marta · Pizzeria di prova');
      await _tap(tester, 'Abbina');
      expect(find.text("Il movimento non c'è più"), findsOneWidget);
      expect(button(tester, 'Abbina').onPressed, isNotNull);
    });

    testWidgets('off without debts, and on the debt itself', (tester) async {
      final finance = _finances();
      await open(tester, '$transactionsPath/d1', finance);
      await _tap(tester, 'Tipo');
      expect(find.text('L’ha pagata una persona esterna'), findsNWidgets(3));
    });
  });

  group('E1 of the debt', () {
    testWidgets('who paid, what is left, another person', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/d1', finance, server: server);
      expect(find.textContaining('Pagata da Marta'), findsOneWidget);
      expect(find.text('Devi ${_euro(4000)}'), findsOneWidget);
      await _tap(tester, 'Pagato da');
      await _tap(tester, 'Dario');
      final (name, args) = server.directCalls.single;
      expect(name, 'set_debt_contact');
      expect(args, {'debt_id': 'debt-d1', 'version': 1, 'contact_id': 'dario'});
      expect(find.text('Persona cambiata'), findsOneWidget);
      expect(find.textContaining('Pagata da Dario'), findsOneWidget);
      await _tap(tester, 'Saldi con Dario');
      expect(find.byType(ExternalPersonScreen), findsOneWidget);
    });

    testWidgets('shared with the household: the shares say that Marta paid', (
      tester,
    ) async {
      final finance = _finances(alone: false);
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/d1', finance, server: server);
      expect(find.text(paidByNote('Marta')), findsOneWidget);
      expect(find.text(paidNote), findsNothing);
      await _tap(tester, 'Ripartizione');
      expect(find.text(paidByNote('Marta')), findsNWidgets(2));
    });

    testWidgets('after a repayment: the person and "Elimina" are locked', (
      tester,
    ) async {
      final finance = _finances();
      _givenBack(finance, 1000);
      final router = await open(tester, '$transactionsPath/d1', finance);
      expect(
        find.text('Devi ${_euro(3000)} di ${_euro(4000)}'),
        findsOneWidget,
      );
      await _tap(tester, 'Pagato da');
      expect(find.text('Dario'), findsNothing);
      await menu(tester);
      // In the menu and at the end of the page.
      expect(find.text('Annulla prima le restituzioni'), findsNWidgets(2));
      expect(find.text(moveToCashLabel), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await _tap(tester, 'Restituzione · 3 dic · ${_euro(1000)}');
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '$transactionsPath/r1',
      );
    });

    testWidgets('deleted: nothing is owed any more', (tester) async {
      final finance = _finances();
      await open(tester, '$transactionsPath/d1', finance);
      await menu(tester);
      await _tap(tester, deleteLabel);
      expect(find.text(deleteDebtText), findsOneWidget);
      await _tap(tester, deleteLabel);
      expect(finance.debts, isEmpty);
    });
  });

  group('Saldi', () {
    testWidgets('C2 has a row for the debt, to C3', (tester) async {
      await open(tester, balancesPath, _finances());
      expect(find.text(externalPeopleTitle), findsOneWidget);
      expect(find.textContaining('Devi ${_euro(4000)}'), findsOneWidget);
      expect(
        find.textContaining('Pizzeria di prova · da 5 giorni'),
        findsOneWidget,
      );
      await _tap(tester, 'Marta');
      expect(find.byType(ExternalPersonScreen), findsOneWidget);
    });

    testWidgets('C1: the row and the notice after 30 days', (tester) async {
      await open(tester, summaryPath, _finances(date: '2031-11-05'));
      expect(find.text('Devi ${_euro(4000)} a Marta'), findsOneWidget);
      await _tap(tester, oldDebtsTitle(1));
      expect(find.text(externalPeopleTitle), findsOneWidget);
    });

    testWidgets('no notice at 30 days', (tester) async {
      await open(tester, summaryPath, _finances(date: '2031-11-06'));
      expect(find.text(oldDebtsTitle(1)), findsNothing);
    });

    testWidgets('"Segna come restituito" with an outflow', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, givenBackLabel);
      expect(find.text('Uscita di prova · ${_euro(1500)}'), findsOneWidget);
      await _tap(tester, 'Uscita di prova · ${_euro(1500)}');
      await _tap(tester, 'Conferma');
      final (name, args) = server.directCalls.single;
      expect(name, 'link_repayment');
      expect(args['line_id'], 'line-small');
      expect(args['amount_cents'], 1500);
      expect(args['repayment_line_id'], isNull);
      expect(find.text(givenBackSnack), findsOneWidget);
      expect(find.textContaining('restituiti ${_euro(1500)}'), findsOneWidget);
    });

    testWidgets('"Pagato in contanti", then the debt is closed', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, givenBackLabel);
      await _tap(tester, cashPaidTitle);
      await _tap(tester, 'Conferma');
      final (name, args) = server.directCalls.single;
      expect(name, 'save_cash_repayment');
      expect(args['debt_id'], 'debt-d1');
      expect(args['amount_cents'], 4000);
      expect(args['movement_date'], '2031-12-06');
      expect(find.text(closedAdvancesTitle), findsOneWidget);
      expect(find.text('1° dic · restituito il 6 dic'), findsOneWidget);
      expect(find.text(openDebtsTitle), findsNothing);
    });

    testWidgets('"Non devo più restituirli"', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, waiveLabel);
      await _tap(tester, waiveAction);
      expect(server.directCalls.single.$1, 'waive_debt');
      expect(server.directCalls.single.$2['version'], 1);
      expect(find.text(waivedSnack), findsOneWidget);
      expect(find.text(openDebtsTitle), findsNothing);
    });

    testWidgets('large text on a small phone does not overflow', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final finance = _finances(advance: true);
      _givenBack(finance, 1000);
      await pumpApp(
        tester,
        location: personPath('marta'),
        now: _now,
        window: const Size(360, 640),
        finance: finance,
        classification: FakeClassificationRemote(finance),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in [settleLabel, givenBackLabel]) {
        await _tap(tester, label);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byType(BottomSheet))).pop();
        await tester.pumpAndSettle();
      }
    });
  });

  group('Pareggia', () {
    testWidgets('from the inflow: the difference, and the rest an income', (
      tester,
    ) async {
      final finance = _finances(advance: true);
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/in', finance, server: server);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Per un anticipo');
      await _tap(tester, 'Marta · Cinema Esempio');
      await _tap(tester, 'Pareggia con Marta');
      expect(find.text('Marta deve a te'), findsOneWidget);
      expect(find.text('Tu devi a Marta'), findsOneWidget);
      expect(
        find.text('${_euro(4000)} si compensano tra voi.'),
        findsOneWidget,
      );
      expect(
        find.text('${_euro(6000)} li ha pagati Marta con questo movimento.'),
        findsOneWidget,
      );
      await _tap(tester, 'Categoria del resto');
      await _tap(tester, 'Stipendio');
      await _tap(tester, settleLabel);

      final (name, args) = server.directCalls.single;
      expect(name, 'settle_person');
      expect(args['contact_id'], 'marta');
      expect(args['line_id'], 'line-in');
      expect(args['version'], 1);
      expect(args['movement_date'], '2031-12-05');
      expect(args['advances'], [
        {'id': 'advance-a1', 'amount_cents': 10000},
      ]);
      expect(args['debts'], [
        {'id': 'debt-d1', 'amount_cents': 4000},
      ]);
      expect((args['rest']! as Map)['category_id'], salaryId);
      expect(find.text(settledSnack), findsOneWidget);
      expect(find.byType(SettleSheet), findsNothing);
    });

    testWidgets('from C3 without a movement: the larger side stays open', (
      tester,
    ) async {
      final finance = _finances(advance: true);
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, settleLabel);
      expect(
        find.textContaining('resta aperto per ${_euro(6000)}'),
        findsOneWidget,
      );
      // Without the only debt nothing can be set against the advance.
      await tester.tap(find.byKey(const ValueKey('settle-debt-d1')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: find.byType(SettleSheet),
                matching: find.widgetWithText(FilledButton, settleLabel),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('settle-debt-d1')));
      await tester.pumpAndSettle();
      await _tap(tester, settleLabel);
      final args = server.directCalls.single.$2;
      expect(args.containsKey('line_id'), isFalse);
      expect(args['movement_date'], '2031-12-06');
      expect(args['advances'], [
        {'id': 'advance-a1', 'amount_cents': 4000},
      ]);
      expect(find.text(settledSnack), findsOneWidget);
    });

    testWidgets('a refusal stays in the sheet, the same id goes again', (
      tester,
    ) async {
      final finance = _finances(advance: true);
      final server = FakeClassificationRemote(finance)
        ..directAnswers['settle_person'] = [
          const OpResult(status: 'error', error: 'not_balanced'),
        ];
      await open(tester, personPath('marta'), finance, server: server);
      await _tap(tester, settleLabel);
      await _tap(tester, settleLabel);
      expect(
        find.text(capitalized(debtRefusal('not_balanced'))),
        findsOneWidget,
      );
      await _tap(tester, settleLabel);
      expect(server.directCalls, hasLength(2));
      expect(server.directCalls[0].$2['id'], server.directCalls[1].$2['id']);
    });

    testWidgets('C3 lists it, and undoes it', (tester) async {
      final finance = _finances(advance: true);
      _settled(finance);
      final server = FakeClassificationRemote(finance);
      await open(tester, personPath('marta'), finance, server: server);
      expect(find.text('Pareggio del 5 dic'), findsOneWidget);
      expect(
        find.text('${_euro(4000)} compensati · ${_euro(6000)} pagati da Marta'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(settleUndoLabel));
      await tester.pumpAndSettle();
      await _tap(tester, settleUndoAction);
      expect(server.directCalls.single.$1, 'cancel_person_settlement');
      expect(server.directCalls.single.$2, {'settlement_id': 's1'});
      expect(find.text(settleUndoneSnack), findsOneWidget);
    });

    testWidgets('its movement is undone only whole', (tester) async {
      final finance = _finances(advance: true);
      _settled(finance);
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/paid', finance, server: server);
      expect(find.text('Pareggio con Marta'), findsOneWidget);
      await menu(tester);
      expect(find.text(refundCancelLabel), findsNothing);
      await _tap(tester, settleUndoLabel);
      await _tap(tester, settleUndoAction);
      expect(server.directCalls.single.$1, 'cancel_person_settlement');
    });

    testWidgets('two on one movement: which one', (tester) async {
      final finance = _finances(advance: true);
      _settled(finance);
      finance
        ..personSettlements.add(
          CachedPersonSettlement(
            id: 's2',
            contactId: 'dario',
            createdAt: serverTime(1),
          ),
        )
        ..lines['line-more'] = lineOf(
          'line-more',
          transactionId: 'paid',
          cents: 1000,
          date: '2031-12-05',
          kind: 'refund',
          position: 2,
        )
        ..personSettlementLines.add(
          const CachedPersonSettlementLine(
            lineId: 'line-more',
            settlementId: 's2',
          ),
        );
      final server = FakeClassificationRemote(finance);
      await open(tester, '$transactionsPath/paid', finance, server: server);
      await menu(tester);
      await _tap(tester, settleUndoLabel);
      await _tap(tester, 'Dario · ${_euro(1000)}');
      await _tap(tester, settleUndoAction);
      expect(server.directCalls.single.$2, {'settlement_id': 's2'});
    });

    testWidgets('not for a person of another member', (tester) async {
      final finance = _finances(advance: true, alone: false)
        ..advances.clear()
        ..advances.add(
          const CachedAdvance(
            id: 'advance-a1',
            lineId: 'line-a1',
            contactId: 'of-bruno',
            contactName: 'Livia',
            expectedCents: 10000,
            writtenOff: false,
            version: 1,
          ),
        )
        ..addMovement(
          transactionOf(
            'a2',
            cents: -2000,
            date: '2031-12-02',
            counterparty: 'Teatro Esempio',
          ),
          kind: 'advance',
        )
        ..advances.add(
          const CachedAdvance(
            id: 'advance-a2',
            lineId: 'line-a2',
            contactId: 'of-bruno',
            contactName: 'Livia',
            expectedCents: 2000,
            writtenOff: false,
            version: 1,
          ),
        );
      await open(tester, '$transactionsPath/in', finance);
      await _tap(tester, 'Tipo');
      await _tap(tester, 'Rimborso');
      await _tap(tester, 'Per un anticipo');
      await _tap(tester, 'Livia · Cinema Esempio');
      expect(find.textContaining('Pareggia con'), findsNothing);
    });

    testWidgets('the debt shows the offset, which opens nothing', (
      tester,
    ) async {
      final finance = _finances(advance: true);
      _settled(finance);
      final router = await open(tester, '$transactionsPath/d1', finance);
      expect(find.text('Restituito: ${_euro(4000)}'), findsOneWidget);
      await _tap(tester, 'Pareggio · 5 dic · ${_euro(4000)}');
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '$transactionsPath/d1',
      );
    });

    testWidgets('the offsets are not in the list of the movements', (
      tester,
    ) async {
      final finance = _finances(advance: true);
      _settled(finance);
      await open(tester, transactionsPath, finance);
      expect(find.textContaining('Marta Esempio'), findsWidgets);
      expect(find.text(_euro(4000)), findsNothing);
      expect(
        find.text(const Money(4000).format(sign: MoneySign.always)),
        findsNothing,
      );
    });
  });

  testWidgets('"Unisci doppioni": the debts go to who stays', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    await open(tester, '/settings/finance/people', finance, server: server);
    await _tap(tester, 'Marta');
    await _tap(tester, 'Unisci doppioni');
    await _tap(tester, 'Dario');
    await _tap(tester, 'Unisci');
    expect(
      [for (final (name, _) in server.directCalls) name],
      ['move_advances', 'move_debts', 'update_contact'],
    );
    expect(finance.debts.single.contactId, 'dario');
  });
}
