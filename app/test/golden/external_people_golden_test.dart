@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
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

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    String location, {
    Size window = const Size(390, 844),
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final finance = _finances();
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

  testWidgets('I8: Rubrica', (tester) async {
    await pump(tester, '/settings/finance/people');
    await golden('people');
  });
}
