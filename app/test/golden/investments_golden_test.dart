@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart';
import 'package:homemade/features/finance/investments/investment_form_screen.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/bank_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/investment_fakes.dart';
import '../helpers/pump_app.dart';

/// A phone tall enough for the whole of each screen, in dp.
const _phone = Size(390, 1000);

/// An invented today.
final _now = DateTime(2031, 2, 12, 12);

void _window(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  setWindow(tester, _phone);
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

FakeBankLinkRepository _banks() => FakeBankLinkRepository()
  ..accounts = const [
    OwnAccount(
      id: 'cash',
      kind: 'cash',
      name: 'Contanti',
      version: 1,
      openingBalanceCents: 640000,
      balance: AccountBalance(currency: 'EUR', type: '', cents: 640000),
    ),
  ];

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, String location) async {
    _window(tester);
    await pumpApp(
      tester,
      location: location,
      now: _now,
      banks: _banks(),
      investments: FakeInvestmentsRepository(twoFunds()),
    );
  }

  testWidgets('H1 with two investments', (tester) async {
    await open(tester, accountsPath);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/accounts_investments_phone_dark.png'),
    );
  });

  testWidgets('H7', (tester) async {
    await open(tester, investmentPath('f1'));
    await expectLater(
      find.byType(InvestmentDetailScreen),
      matchesGoldenFile('goldens/investment_detail_phone_dark.png'),
    );
  });

  testWidgets('H8', (tester) async {
    await open(tester, newInvestmentPath);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Fondo Azionario Esempio');
    await tester.enterText(fields.at(2), '250');
    await tester.enterText(fields.at(3), '8');
    await tester.enterText(fields.at(4), '8,4');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(InvestmentFormScreen),
      matchesGoldenFile('goldens/investment_new_phone_dark.png'),
    );
  });

  testWidgets('the sheet of the prices', (tester) async {
    await open(tester, accountsPath);
    await tester.tap(find.text(updatePricesLabel));
    await tester.pumpAndSettle();
    for (final key in ['8', ',', '4', '3']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NumericKeypad),
          matching: find.text(key),
        ),
      );
    }
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(BottomSheet),
      matchesGoldenFile('goldens/investment_prices_phone_dark.png'),
    );
  });

  testWidgets('the sheet of a purchase', (tester) async {
    await open(tester, investmentPath('f1'));
    await tester.tap(find.text(buyTitle));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '100');
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tester.enterText(find.byType(TextField).at(2), '8,4');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(BottomSheet),
      matchesGoldenFile('goldens/investment_buy_phone_dark.png'),
    );
  });
}
