@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/settle_sheet.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

final _now = DateTime(2031, 11, 21, 9, 40);

/// Marta owes for a pizza shared with Bruno, half of it back, and gave
/// back a cinema; two inflows can be the rest.
FakeFinanceRemote _finances() {
  final finance = FakeFinanceRemote();
  void add(
    String id,
    int cents,
    String date,
    String counterparty, {
    String? kind,
    bool shared = false,
  }) {
    finance
      ..addMovement(
        transactionOf(id, cents: cents, date: date, counterparty: counterparty),
        kind: kind,
        categoryId: kind == 'advance' ? groceryId : null,
      )
      ..shares.removeWhere((share) => share.lineId == 'line-$id')
      ..shares.addAll([
        if (shared) ...[
          shareOf('line-$id', annaId, cents ~/ 2),
          shareOf('line-$id', brunoId, cents ~/ 2),
        ] else
          shareOf('line-$id', annaId, cents),
      ]);
  }

  add(
    'pizza',
    -8000,
    '2031-11-12',
    'Pizzeria di prova',
    kind: 'advance',
    shared: true,
  );
  add(
    'back',
    4000,
    '2031-11-14',
    'Marta Esempio',
    kind: 'refund',
    shared: true,
  );
  add('cinema', -1200, '2031-11-03', 'Cinema Esempio', kind: 'advance');
  add('cinema-back', 1200, '2031-11-06', 'Marta Esempio', kind: 'refund');
  add('in-1', 1500, '2031-11-19', 'Marta Esempio');
  add('in-2', 9000, '2031-11-16', 'Bonifico di prova');
  finance.contacts.addAll(const [
    CachedContact(id: 'marta', name: 'Marta', archived: false),
    CachedContact(id: 'dario', name: 'Dario', archived: false),
    CachedContact(id: 'livia', name: 'Livia', archived: true),
  ]);
  for (final (id, cents) in [('pizza', 8000), ('cinema', 1200)]) {
    finance.advances.add(
      CachedAdvance(
        id: 'advance-$id',
        lineId: 'line-$id',
        contactId: 'marta',
        contactName: 'Marta',
        expectedCents: cents,
        writtenOff: false,
        version: 1,
      ),
    );
  }
  finance.repayments.addAll(const [
    CachedRepayment(
      advanceId: 'advance-pizza',
      lineId: 'line-back',
      amountCents: 4000,
    ),
    CachedRepayment(
      advanceId: 'advance-cinema',
      lineId: 'line-cinema-back',
      amountCents: 1200,
    ),
  ]);
  return finance;
}

/// Marta also paid a bakery for Anna, 15,00 € of 45,00 € already back.
FakeFinanceRemote _bothWays() {
  final finance = _finances()
    ..addMovement(
      transactionOf(
        'bakery',
        cents: -4500,
        date: '2031-11-15',
        counterparty: 'Forno di prova',
        accountId: null,
        source: 'manual',
      ),
      kind: 'expense',
      categoryId: groceryId,
    )
    ..addMovement(
      transactionOf(
        'given',
        cents: -1500,
        date: '2031-11-17',
        counterparty: 'Marta Esempio',
      ),
      kind: 'repayment',
    );
  finance.debts.add(
    const CachedDebt(
      id: 'debt-bakery',
      transactionId: 'bakery',
      contactId: 'marta',
      version: 2,
    ),
  );
  finance.debtRepayments.add(
    const CachedDebtRepayment(
      debtId: 'debt-bakery',
      lineId: 'line-given',
      amountCents: 1500,
    ),
  );
  return finance;
}

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    String location, {
    Size window = const Size(390, 844),
    FakeFinanceRemote? data,
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final finance = data ?? _finances();
    await pumpApp(
      tester,
      location: location,
      now: _now,
      window: window,
      finance: finance,
      classification: FakeClassificationRemote(finance),
      summary: FakeSummaryRepository(
        summaryData(today: DateTime(2031, 11, 21)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/${name}_phone_dark.png'),
  );

  testWidgets('C2: the external people', (tester) async {
    await pump(tester, balancesPath, window: const Size(390, 900));
    await golden('balances_external');
  });

  testWidgets('C3: an external person', (tester) async {
    await pump(tester, personPath('marta'));
    await golden('external_person');
  });

  testWidgets('C3: "Segna come rimborsato", a part', (tester) async {
    await pump(tester, personPath('marta'));
    await tester.tap(find.text(repaidLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('arrived-line-in-1')));
    await tester.pumpAndSettle();
    await golden('repaid_sheet');
  });

  testWidgets('C3: a debt and an advance with the same person', (tester) async {
    await pump(
      tester,
      personPath('marta'),
      window: const Size(390, 1000),
      data: _bothWays(),
    );
    await golden('external_person_debt');
  });

  testWidgets('"Pareggia" without a movement', (tester) async {
    await pump(tester, personPath('marta'), data: _bothWays());
    await tester.tap(find.text(settleLabel));
    await tester.pumpAndSettle();
    await golden('settle_sheet');
  });

  testWidgets('E1 of an expense that Marta paid', (tester) async {
    await pump(tester, '$transactionsPath/bakery', data: _bothWays());
    await golden('detail_debt');
  });

  testWidgets('E5: "Restituzione"', (tester) async {
    final finance = _bothWays()
      ..addMovement(
        transactionOf(
          'out',
          cents: -5000,
          date: '2031-11-20',
          counterparty: 'Bonifico di prova',
        ),
      );
    await pump(tester, '$transactionsPath/out', data: finance);
    await tester.tap(find.text('Tipo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restituzione'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('debt-debt-bakery')));
    await tester.pumpAndSettle();
    await golden('repayment_step');
  });

  testWidgets('F2: "Pagato da" with the people', (tester) async {
    await pump(tester, '/finance/new/expense');
    await tester.tap(find.text(payerTitle));
    await tester.pumpAndSettle();
    await golden('payer_sheet');
  });

  testWidgets('I8: Rubrica', (tester) async {
    await pump(tester, '/settings/finance/people');
    await golden('people');
  });
}
