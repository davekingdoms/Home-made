@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/auth/unlock_shield.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/bank_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone and an expanded window, where the column is
/// centred.
const _phone = Size(390, 844);
const _expanded = Size(1280, 800);

/// An invented today.
final _now = DateTime(2031, 3, 10, 12);

/// A window [size] dp wide and high, one pixel per dp, in the dark theme.
void _window(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  setWindow(tester, size);
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

final _credentials = EbCredentials(
  appId: '1a2b3c4d-0000-4000-8000-000000000000',
  updatedAt: DateTime(2031, 2, 16),
);

/// Two invented banks: one up to date, one with the consent revoked.
List<OwnConnection> _connections() => [
  OwnConnection(
    id: 'c1',
    bankName: 'Banca Alfa',
    country: 'IT',
    status: 'active',
    updatedAt: DateTime(2031, 3),
    validUntil: DateTime(2031, 8, 28),
    lastSyncAt: DateTime(2031, 3, 10, 9, 5),
    lastSuccessAt: DateTime(2031, 3, 10, 9, 5),
    accounts: const [
      LinkedAccount(id: 'a1', name: 'Banca Alfa …0001', kind: 'bank'),
      LinkedAccount(id: 'a2', name: 'Carta Oro …0002', kind: 'card'),
    ],
  ),
  OwnConnection(
    id: 'c2',
    bankName: 'Banca Beta',
    country: 'IT',
    status: 'revoked',
    updatedAt: DateTime(2031, 3, 2),
    lastError: 'consent_revoked',
    accounts: const [
      LinkedAccount(id: 'a3', name: 'Banca Beta …0003', kind: 'bank'),
    ],
  ),
];

void main() {
  setUpAll(loadAppFonts);

  group('H1', () {
    testWidgets('with two banks, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        banks: FakeBankLinkRepository(
          credentials: _credentials,
          connections: _connections(),
        ),
      );
      await expectLater(
        find.byType(FinanceShell),
        matchesGoldenFile('goldens/accounts_banks_phone_dark.png'),
      );
    });

    testWidgets('before the start date, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        banks: FakeBankLinkRepository(memberStartDate: DateTime(2031, 4)),
      );
      await expectLater(
        find.byType(FinanceShell),
        matchesGoldenFile('goldens/accounts_first_phone_dark.png'),
      );
    });
  });

  group('H6', () {
    for (final MapEntry(key: name, value: window) in {
      'phone': _phone,
      'expanded': _expanded,
    }.entries) {
      testWidgets('without an application, $name window', (tester) async {
        _window(tester, window);
        await pumpApp(tester, location: credentialsPath, now: _now);
        await expectLater(
          find.byType(CredentialsScreen),
          matchesGoldenFile('goldens/credentials_new_${name}_dark.png'),
        );
      });
    }

    testWidgets('with the key chosen and an error, phone window', (
      tester,
    ) async {
      _window(tester, _phone);
      final banks = FakeBankLinkRepository();
      banks.errors['saveCredentials'] = functionError('invalid_credentials');
      await pumpApp(
        tester,
        location: credentialsPath,
        now: _now,
        banks: banks,
        window: const Size(390, 1100),
      );
      await tester.enterText(find.byType(TextField), 'app-id-di-prova');
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveCredentialsLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(CredentialsScreen),
        matchesGoldenFile('goldens/credentials_error_phone_dark.png'),
      );
    });

    testWidgets('with an application, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: credentialsPath,
        now: _now,
        banks: FakeBankLinkRepository(credentials: _credentials),
      );
      await expectLater(
        find.byType(CredentialsScreen),
        matchesGoldenFile('goldens/credentials_set_phone_dark.png'),
      );
    });

    testWidgets('the confirmation of the change, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: credentialsPath,
        now: _now,
        banks: FakeBankLinkRepository(credentials: _credentials),
        window: const Size(390, 1100),
      );
      await tester.tap(find.text(replaceLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'altra-applicazione');
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveCredentialsLabel));
      await tester.pumpAndSettle();
      setWindow(tester, _phone);
      await tester.pumpAndSettle();
      await expectLater(
        // The whole app: the dialog or the sheet is above the screen.
        find.byType(UnlockShield),
        matchesGoldenFile('goldens/credentials_change_dialog_phone_dark.png'),
      );
    });
  });

  group('H4', () {
    final banks = [
      testBank('Banca Alfa'),
      testBank('Banca Beta'),
      testBank('Banca Gamma'),
      testBank('Cassa di Prova'),
      testBank('UniCredit'),
    ];

    testWidgets('the list, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: bankLinkPath,
        now: _now,
        banks: FakeBankLinkRepository(
          banks: banks,
          credentials: _credentials,
          connections: _connections(),
        ),
      );
      await expectLater(
        find.byType(BankLinkScreen),
        matchesGoldenFile('goldens/bank_link_list_phone_dark.png'),
      );
    });

    testWidgets('the sheet before the bank, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: bankLinkPath,
        now: _now,
        banks: FakeBankLinkRepository(banks: banks),
      );
      await tester.tap(find.text('UniCredit'));
      await tester.pumpAndSettle();
      await expectLater(
        // The whole app: the dialog or the sheet is above the screen.
        find.byType(UnlockShield),
        matchesGoldenFile('goldens/bank_link_sheet_phone_dark.png'),
      );
    });

    testWidgets('the waiting, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: bankLinkPath,
        now: _now,
        banks: FakeBankLinkRepository(banks: banks),
      );
      await tester.tap(find.text('UniCredit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(openBankLabel));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
        find.byType(BankLinkScreen),
        matchesGoldenFile('goldens/bank_link_waiting_phone_dark.png'),
      );
    });

    testWidgets('linked, phone window', (tester) async {
      _window(tester, _phone);
      final router = await pumpApp(
        tester,
        now: _now,
        banks: FakeBankLinkRepository(
          banks: banks,
          connections: _connections().take(1).toList(),
        ),
      );
      router.go('/bank-link/app/?esito=ok');
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(BankLinkScreen),
        matchesGoldenFile('goldens/bank_link_linked_phone_dark.png'),
      );
    });

    testWidgets('not linked, phone window', (tester) async {
      _window(tester, _phone);
      final router = await pumpApp(tester, now: _now);
      router.go('/bank-link/app/?esito=errore&codice=link_no_accounts');
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(BankLinkScreen),
        matchesGoldenFile('goldens/bank_link_failed_phone_dark.png'),
      );
    });
  });
}
