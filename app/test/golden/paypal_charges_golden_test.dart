@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

final _now = DateTime(2031, 3, 20, 9, 40);

class _Charges implements TransferSuggestionRepository {
  const new();

  @override
  Future<List<TransferSuggestion>> read(DateTime today) async => [
    _charge('t1', 11, 3200, merchant: 'Negozio di prova', paid: 8),
    _charge('t2', 9, 1299, merchant: 'Libreria Esempio', paid: 9),
    _charge('t3', 5, 5500),
  ];

  @override
  Future<bool> dismiss(String transactionId) async => true;
}

TransferSuggestion _charge(
  String id,
  int day,
  int cents, {
  String? merchant,
  int? paid,
}) => TransferSuggestion(
  transactionId: id,
  lineId: 'line-$id',
  lineVersion: 1,
  chargeDate: DateTime(2031, 3, day),
  chargeAmountCents: -cents,
  currency: 'EUR',
  paypalAccountId: paypalId,
  fundedTransactionId: paid == null ? null : 'p-$id',
  fundedCounterparty: merchant,
  fundedDate: paid == null ? null : DateTime(2031, 3, paid),
);

/// The charges to PayPal already classified (C1.2): the notice of the
/// Summary, the sheet and its confirmation, in Teal dark.
void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(
      tester,
      location: '/finance/summary',
      now: _now,
      window: const Size(390, 844),
      finance: FakeFinanceRemote(),
      transferSuggestions: const _Charges(),
      summary: FakeSummaryRepository(summaryData(today: DateTime(2031, 3, 20))),
    );
    await tester.pumpAndSettle();
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/${name}_phone_dark.png'),
  );

  testWidgets('C1: the notice, the sheet and the confirmation', (tester) async {
    await pump(tester);
    await golden('paypal_charges_notice');
    await tester.tap(find.text(suggestionsTitle(2)));
    await tester.pumpAndSettle();
    await golden('paypal_charges_sheet');
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Trasforma 3 addebiti'));
    await tester.pumpAndSettle();
    await golden('paypal_charges_confirm');
  });
}
