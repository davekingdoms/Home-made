@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/amount_input.dart';
import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

/// F2 "Nuovo movimento" and C5 "Pagamento" with the keyboard of the phone
/// open. Invented numbers, Teal dark.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester,
    String location, {
    Size window = const Size(390, 844),
    double keyboard = 300,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, window);
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.resetViewInsets);
    tester.platformDispatcher
      ..platformBrightnessTestValue = Brightness.dark
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(
      tester,
      location: location,
      now: DateTime(2031, 11, 21, 12),
      finance: FakeFinanceRemote(),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an income with the keyboard', (tester) async {
    await open(tester, '/finance/new/income');
    await typeAmount(tester, '1234,50');
    await expectLater(
      find.byType(NewMovementScreen),
      matchesGoldenFile('goldens/new_movement_phone_dark.png'),
    );
  });

  testWidgets('a small phone with the text at 200%', (tester) async {
    await open(
      tester,
      '/finance/new/expense',
      window: const Size(360, 640),
      textScale: 2,
    );
    await typeAmount(tester, '1234,50');
    await expectLater(
      find.byType(NewMovementScreen),
      matchesGoldenFile('goldens/new_movement_small_text_200_dark.png'),
    );
  });

  testWidgets('a payment, its amount above the keyboard', (tester) async {
    await open(tester, paymentPath(memberBruno.id));
    await tester.tap(amountInput());
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/payment_phone_dark.png'),
    );
  });
}
