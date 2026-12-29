@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/trend_chart.dart';
import 'package:homemade/features/auth/unlock_shield.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart';
import 'package:homemade/features/finance/accounts/manual_account_screen.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/bank_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/history_fakes.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone and an expanded window, where the column is
/// centred.
const _phone = Size(390, 844);
const _expanded = Size(1280, 800);

/// An invented today.
final _now = DateTime(2031, 3, 10, 12);

/// The return link of the bank link, with [query], as in the real app.
String _returnLink(String query) =>
    const BankLinkReturns(flavor: null).link(query).toString();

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
      LinkedAccount(id: 'a1', name: 'Banca Alfa 0001', kind: 'bank'),
      LinkedAccount(id: 'a2', name: 'Carta Oro 0002', kind: 'card'),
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
      LinkedAccount(id: 'a3', name: 'Banca Beta 0003', kind: 'bank'),
    ],
  ),
];

AccountBalance _eur(String type, int cents) => AccountBalance(
  currency: 'EUR',
  type: type,
  cents: cents,
  fetchedAt: DateTime(2031, 3, 10, 9, 5),
);

/// The accounts of [_connections], with invented balances, cash and a
/// manual card.
List<OwnAccount> _accounts() => [
  OwnAccount(
    id: 'a1',
    kind: 'bank',
    name: 'Banca Alfa 0001',
    version: 1,
    connectionId: 'c1',
    identifier: 'IT00X0000000000000000000001',
    balance: _eur('ITAV', 123456),
    balances: [_eur('ITAV', 123456), _eur('CLBD', 120000)],
  ),
  OwnAccount(
    id: 'a2',
    kind: 'card',
    name: 'Carta Oro 0002',
    version: 1,
    connectionId: 'c1',
    balance: _eur('XPCD', -32050),
    balances: [_eur('XPCD', -32050)],
  ),
  const OwnAccount(
    id: 'a3',
    kind: 'bank',
    name: 'Banca Beta 0003',
    version: 1,
    connectionId: 'c2',
  ),
  const OwnAccount(
    id: 'cash',
    kind: 'cash',
    name: 'Contanti',
    version: 1,
    balance: AccountBalance(currency: 'EUR', type: '', cents: 0),
  ),
  const OwnAccount(
    id: 'm1',
    kind: 'manual',
    name: 'Carta di prova',
    version: 1,
    cashAccountType: 'CARD',
    openingBalanceCents: -4500,
    balance: AccountBalance(currency: 'EUR', type: '', cents: -4500),
  ),
];

FakeBankLinkRepository _banks() => FakeBankLinkRepository(
  credentials: _credentials,
  connections: _connections(),
)..accounts = _accounts();

void main() {
  setUpAll(loadAppFonts);

  group('H1', () {
    testWidgets('with two banks, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(tester, location: accountsPath, now: _now, banks: _banks());
      await expectLater(
        find.byType(FinanceShell),
        matchesGoldenFile('goldens/accounts_banks_phone_dark.png'),
      );
    });

    for (final (name, brightness, scale) in const [
      ('dark', Brightness.dark, 1.0),
      ('light', Brightness.light, 1.0),
      ('text_200', Brightness.dark, 2.0),
    ]) {
      testWidgets('with the trend chart, $name', (tester) async {
        _window(tester, _phone);
        tester.platformDispatcher
          ..platformBrightnessTestValue = brightness
          ..textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          location: accountsPath,
          now: _now,
          banks: _banks(),
          history: FakeHistoryRepository(
            totals: {
              HistoryKind.accounts: accountLine(
                _now,
                cents: 86906,
                estimatedDays: 60,
              ),
            },
          ),
        );
        await expectLater(
          find.byType(FinanceShell),
          matchesGoldenFile('goldens/accounts_trend_$name.png'),
        );
      });
    }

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

  group('H2', () {
    for (final MapEntry(key: name, value: window) in {
      'phone': _phone,
      'expanded': _expanded,
    }.entries) {
      testWidgets('a bank account, $name window', (tester) async {
        _window(tester, window);
        await pumpApp(
          tester,
          location: accountPath('a1'),
          now: _now,
          banks: _banks(),
        );
        await expectLater(
          find.byType(AccountDetailScreen),
          matchesGoldenFile('goldens/account_bank_${name}_dark.png'),
        );
      });
    }

    testWidgets('a bank account with the trend chart under the finger', (
      tester,
    ) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: accountPath('a1'),
        now: _now,
        banks: _banks(),
        history: FakeHistoryRepository(
          lines: {'a1': accountLine(_now, cents: 123456, estimatedDays: 60)},
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(TrendChart)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await expectLater(
        find.byType(AccountDetailScreen),
        matchesGoldenFile('goldens/account_trend_phone_dark.png'),
      );
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a manual account being deleted, phone window', (tester) async {
      _window(tester, _phone);
      final finance = FakeFinanceRemote();
      for (final id in ['t1', 't2', 't3']) {
        finance.addMovement(
          transactionOf(
            id,
            cents: -1500,
            date: '2031-03-02',
            counterparty: 'Negozio di prova',
            accountId: 'm1',
            source: 'manual',
          ),
          kind: 'expense',
          categoryId: groceryId,
        );
      }
      finance.shares.add(shareOf('line-t1', brunoId, -750));
      await pumpApp(
        tester,
        location: accountPath('m1'),
        now: _now,
        banks: _banks(),
        finance: finance,
      );
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(deleteLabel));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/account_delete_phone_dark.png'),
      );
    });
  });

  group('H5', () {
    testWidgets('a new manual account, phone window', (tester) async {
      _window(tester, _phone);
      await pumpApp(
        tester,
        location: manualAccountPath,
        now: _now,
        banks: _banks(),
      );
      await expectLater(
        find.byType(ManualAccountScreen),
        matchesGoldenFile('goldens/account_manual_phone_dark.png'),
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
      router.go(_returnLink('esito=ok'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(BankLinkScreen),
        matchesGoldenFile('goldens/bank_link_linked_phone_dark.png'),
      );
    });

    testWidgets('not linked, phone window', (tester) async {
      _window(tester, _phone);
      final router = await pumpApp(tester, now: _now);
      router.go(_returnLink('esito=errore&codice=link_no_accounts'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(BankLinkScreen),
        matchesGoldenFile('goldens/bank_link_failed_phone_dark.png'),
      );
    });
  });
}
