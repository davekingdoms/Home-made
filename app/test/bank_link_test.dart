import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart';
import 'package:homemade/features/finance/accounts/key_file.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/bank_fakes.dart';
import 'helpers/pump_app.dart';

const _prod = BankLinkReturns(flavor: null);
const _dev = BankLinkReturns(flavor: 'dev');

/// A phone window tall enough for the whole form.
const _tall = Size(400, 1000);

/// The time of the device in these tests.
final _now = DateTime(2031, 3, 10, 12);

OwnConnection _connection({
  String id = 'c1',
  String bank = 'Banca Alfa',
  String status = 'active',
  DateTime? validUntil,
  DateTime? lastSyncAt,
  DateTime? lastSuccessAt,
  String? lastError,
  List<LinkedAccount> accounts = const [],
}) => OwnConnection(
  id: id,
  bankName: bank,
  country: 'IT',
  status: status,
  updatedAt: DateTime(2031, 3),
  validUntil: validUntil,
  lastSyncAt: lastSyncAt,
  lastSuccessAt: lastSuccessAt,
  lastError: lastError,
  accounts: accounts,
);

/// The middle word of the header of a private key, apart: a scanner of
/// secrets would take the whole header in a test for a real key.
const _private = 'PRIVATE';

void main() {
  group('the return link', () {
    test('has the scheme of its flavor', () {
      expect(_prod.scheme, 'io.github.davekingdoms.homemade');
      expect(_dev.scheme, 'io.github.davekingdoms.homemade.dev');
      const prod = 'io.github.davekingdoms.homemade';
      const dev = 'io.github.davekingdoms.homemade.dev';
      expect(_prod.matches(Uri.parse('$prod://bank-link/app/')), isTrue);
      expect(
        _prod.matches(Uri.parse('$prod://bank-link/app?esito=ok')),
        isTrue,
      );
      expect(_prod.matches(Uri.parse('$dev://bank-link/app/')), isFalse);
      expect(_dev.matches(Uri.parse('$dev://bank-link/app/')), isTrue);
      expect(_prod.matches(Uri.parse('$prod://other/app/')), isFalse);
      expect(_prod.matches(Uri.parse('$prod://bank-link/')), isFalse);
      expect(
        _prod.matches(Uri.parse('https://example.pages.dev/bank-link/app/')),
        isFalse,
      );
      expect(_prod.matches(Uri.parse('/bank-link/app/')), isFalse);
      expect(
        _prod.link('esito=ok'),
        Uri.parse('$prod://bank-link/app/?esito=ok'),
      );
    });

    test('reads the outcomes of the return page', () {
      BankLinkOutcome read(String query) => _prod.read(_prod.link(query));
      expect(
        read('esito=ok'),
        const BankLinkOutcome(BankLinkOutcomeKind.linked),
      );
      expect(
        read('esito=annullato&codice=link_cancelled'),
        const BankLinkOutcome(
          BankLinkOutcomeKind.cancelled,
          code: 'link_cancelled',
        ),
      );
      expect(
        read('esito=errore&codice=link_no_accounts'),
        const BankLinkOutcome(
          BankLinkOutcomeKind.failed,
          code: 'link_no_accounts',
        ),
      );
    });

    test('reads an error whose code the page dropped', () {
      expect(
        _prod.read(_prod.link('esito=errore')),
        const BankLinkOutcome(BankLinkOutcomeKind.failed),
      );
    });

    test('takes nothing it does not know', () {
      for (final query in [
        '',
        'esito=ok&codice=link_failed',
        'esito=errore&codice=altro',
        'esito=ok&esito=ok',
        'esito=ok&id=1',
        'esito=boh',
      ]) {
        expect(
          _prod.read(_prod.link(query)),
          BankLinkOutcome.unknown,
          reason: query,
        );
      }
    });
  });

  group('the errors of the functions', () {
    test('are read from their code', () {
      expect(
        BankLinkError.of(functionError('no_credentials')),
        BankLinkError.noCredentials,
      );
      expect(
        BankLinkError.of(functionError('invalid_credentials')),
        BankLinkError.invalidCredentials,
      );
      expect(
        BankLinkError.of(functionError('bank_error', status: 502)),
        BankLinkError.server,
      );
      expect(
        BankLinkError.of(functionError('connection', status: 500)),
        BankLinkError.server,
      );
      expect(BankLinkError.of(noAnswer), BankLinkError.connection);
      expect(BankLinkError.of(StateError('no url')), BankLinkError.server);
      expect(
        BankLinkError.of(
          const FunctionException(status: 500, details: 'testo'),
        ),
        BankLinkError.server,
      );
    });
  });

  group('the key file', () {
    Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

    test('is a private key in PEM', () {
      expect(privateKeyOf(bytes(testPem)), testPem);
      expect(privateKeyOf(bytes(pemOf('RSA $_private', 'AAA'))), isNotNull);
    });

    test('is refused when it is something else', () {
      expect(privateKeyOf(Uint8List(0)), isNull);
      expect(privateKeyOf(bytes('Application ID')), isNull);
      expect(privateKeyOf(bytes(pemOf('PUBLIC', 'AAA'))), isNull);
      expect(privateKeyOf(Uint8List.fromList([0xff, 0xfe, 0x00])), isNull);
      expect(privateKeyOf(bytes(testPem + 'A' * maxPrivateKeyBytes)), isNull);
    });

    test('never shows in a log', () {
      expect(
        PickedKey(fileName: 'chiave.pem', pem: testPem).toString(),
        isNot(contains('PRIVATE')),
      );
    });
  });

  group('the status of a bank', () {
    BankStatus? status(OwnConnection connection, {bool credentials = true}) =>
        bankStatusOf(connection, _now, hasCredentials: credentials);

    test('is hidden while pending or closed without a code', () {
      expect(status(_connection(status: 'pending')), isNull);
      expect(status(_connection(status: 'revoked')), isNull);
    });

    test('says when it was updated and how long the consent lasts', () {
      expect(
        status(
          _connection(
            lastSyncAt: DateTime(2031, 3, 10, 9, 5),
            lastSuccessAt: DateTime(2031, 3, 10, 9, 5),
            validUntil: DateTime(2031, 9),
          ),
        ),
        const BankStatus(
          BankStatusKind.ok,
          'Aggiornata alle 09:05 · consenso fino al 1 set 2031',
        ),
      );
      expect(
        status(_connection(validUntil: DateTime(2031, 9))),
        const BankStatus(BankStatusKind.ok, 'Consenso fino al 1 set 2031'),
      );
      expect(
        updatedText(DateTime(2031, 3, 9, 20, 10), _now),
        'ieri alle 20:10',
      );
      expect(updatedText(DateTime(2031, 3, 3, 20, 10), _now), 'il 3 mar');
    });

    test('asks to renew a consent that ends or is over', () {
      final expiring = status(
        _connection(validUntil: DateTime(2031, 3, 15, 8)),
      )!;
      expect(expiring.kind, BankStatusKind.consentExpiring);
      expect(expiring.text, 'Consenso in scadenza tra 5 giorni');
      expect(expiring.kind.renews, isTrue);
      expect(
        status(_connection(validUntil: DateTime(2031, 3, 11, 8)))!.text,
        'Consenso in scadenza domani',
      );
      final over = status(
        _connection(status: 'expired', validUntil: DateTime(2031, 3)),
      )!;
      expect(over.kind, BankStatusKind.consentOver);
      expect(over.text, 'Consenso scaduto il 1 mar');
      expect(
        status(_connection(status: 'revoked', lastError: 'consent_revoked')),
        const BankStatus(BankStatusKind.consentOver, consentRevokedText),
      );
      expect(
        status(
          _connection(status: 'revoked', lastError: 'credentials_deleted'),
        ),
        const BankStatus(BankStatusKind.consentOver, linkClosedText),
      );
    });

    test('opens the application when the credentials are the problem', () {
      expect(
        status(_connection(status: 'error', lastError: 'invalid_credentials')),
        const BankStatus(BankStatusKind.credentials, credentialsStatusText),
      );
      expect(
        status(
          _connection(status: 'revoked', lastError: 'credentials_deleted'),
          credentials: false,
        ),
        const BankStatus(BankStatusKind.credentials, credentialsStatusText),
      );
    });

    test('says why the last update failed', () {
      expect(
        status(_connection(status: 'error', lastError: 'rate_limited'))!.text,
        rateLimitedText,
      );
      expect(
        status(
          _connection(
            lastSyncAt: DateTime(2031, 3, 10, 9),
            lastSuccessAt: DateTime(2031, 3, 9, 9),
            lastError: 'partial',
          ),
        ),
        const BankStatus(BankStatusKind.syncFailed, partialText),
      );
    });
  });

  group('H6', () {
    testWidgets('saves the application and drops the key', (tester) async {
      final banks = FakeBankLinkRepository();
      final router = await pumpApp(
        tester,
        location: credentialsPath,
        window: _tall,
        banks: banks,
      );
      expect(find.text(returnAddressTitle), findsOneWidget);
      expect(
        find.text('https://example.supabase.co/functions/v1/eb-callback'),
        findsOneWidget,
      );
      final save = find.widgetWithText(FilledButton, saveCredentialsLabel);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.enterText(find.byType(TextField), ' app-id-di-prova ');
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      expect(find.text('chiave.pem'), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(banks.savedAppIds, ['app-id-di-prova']);
      expect(banks.savedKeys, [testPem]);
      expect(find.text(credentialsSavedMessage), findsOneWidget);
      expect(router.location, accountsPath);
    });

    testWidgets('says when Enable Banking refuses the key', (tester) async {
      final banks = FakeBankLinkRepository();
      banks.errors['saveCredentials'] = functionError('invalid_credentials');
      await pumpApp(
        tester,
        location: credentialsPath,
        window: _tall,
        banks: banks,
      );
      await tester.enterText(find.byType(TextField), 'app-id');
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveCredentialsLabel));
      await tester.pumpAndSettle();

      expect(find.text(invalidCredentialsMessage), findsOneWidget);
      // The key is gone: a new try asks for the file again.
      expect(find.text(pickKeyLabel), findsOneWidget);
    });

    testWidgets('refuses a file that is not a key', (tester) async {
      await pumpApp(
        tester,
        location: credentialsPath,
        window: _tall,
        keyPicker: fakeKeyPicker(rejected: true),
      );
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      expect(find.text(keyFileRejectedMessage), findsOneWidget);
    });

    testWidgets('warns before changing application, not for a new key', (
      tester,
    ) async {
      final banks = FakeBankLinkRepository(
        credentials: EbCredentials(
          appId: 'aaaabbbbcccc',
          updatedAt: DateTime(2031, 2, 16),
        ),
      );
      await pumpApp(
        tester,
        location: credentialsPath,
        window: _tall,
        banks: banks,
      );
      expect(find.text('Impostata il 16 feb 2031'), findsOneWidget);
      expect(find.text('Application ID: aaaabbbb…'), findsOneWidget);

      await tester.tap(find.text(replaceLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveCredentialsLabel));
      await tester.pumpAndSettle();
      expect(find.text(changeAppTitle), findsNothing);
      expect(banks.savedAppIds, ['aaaabbbbcccc']);

      await tester.tap(find.text(credentialsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(replaceLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'altra-app');
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveCredentialsLabel));
      await tester.pumpAndSettle();
      expect(find.text(changeAppTitle), findsOneWidget);
      await tester.tap(find.text(changeAppAction));
      await tester.pumpAndSettle();
      expect(banks.savedAppIds, ['aaaabbbbcccc', 'altra-app']);
    });

    testWidgets('deletes the application after the confirmation', (
      tester,
    ) async {
      final banks = FakeBankLinkRepository(
        credentials: EbCredentials(
          appId: 'app-id',
          updatedAt: DateTime(2031, 2, 16),
        ),
      );
      await pumpApp(
        tester,
        location: credentialsPath,
        window: _tall,
        banks: banks,
      );
      await tester.tap(find.text(deleteLabel));
      await tester.pumpAndSettle();
      expect(find.text(deleteAppTitle), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(banks.deletes, 0);

      await tester.tap(find.text(deleteLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, deleteAppAction));
      await tester.pumpAndSettle();
      expect(banks.deletes, 1);
      expect(find.text(credentialsDeletedMessage), findsOneWidget);
      expect(find.text(appIdLabel), findsOneWidget);
    });
  });

  group('H4', () {
    testWidgets('opens the bank in the browser, then shows the return', (
      tester,
    ) async {
      final opened = <Uri>[];
      final banks = FakeBankLinkRepository();
      final router = await pumpApp(
        tester,
        location: bankLinkPath,
        banks: banks,
        openedLinks: opened,
        now: _now,
      );
      await tester.enterText(find.byType(TextField), 'beta');
      await tester.pumpAndSettle();
      expect(find.text('Banca Alfa'), findsNothing);
      await tester.tap(find.text('Banca Beta'));
      await tester.pumpAndSettle();
      expect(find.text(linkSheetTitle('Banca Beta')), findsOneWidget);
      expect(find.textContaining('6 set 2031'), findsOneWidget);
      await tester.tap(find.text(openBankLabel));
      // The waiting spins until the return.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(banks.started.single.name, 'Banca Beta');
      expect(opened, [banks.bankUrl]);
      expect(find.text(waitingTitle), findsOneWidget);

      banks.connections = [
        _connection(
          bank: 'Banca Beta',
          accounts: const [
            LinkedAccount(id: 'a1', name: 'Banca Beta …0001', kind: 'bank'),
          ],
        ),
      ];
      router.go(_prod.link('esito=ok').toString());
      await tester.pumpAndSettle();
      expect(router.location, bankLinkPath);
      expect(find.text(linkedTitle('Banca Beta')), findsOneWidget);
      expect(find.text('Banca Beta …0001'), findsOneWidget);

      await tester.tap(find.text(doneLabel));
      await tester.pumpAndSettle();
      expect(router.location, accountsPath);
    });

    testWidgets('shows a failed return with its code', (tester) async {
      final router = await pumpApp(tester);
      router.go(_prod.link('esito=errore&codice=link_no_accounts').toString());
      await tester.pumpAndSettle();
      expect(find.text('Nessun conto autorizzato'), findsOneWidget);
      expect(find.text(codeText('link_no_accounts')), findsOneWidget);
      await tester.tap(find.text(closeLabel));
      await tester.pumpAndSettle();
      expect(router.location, accountsPath);
    });

    testWidgets('opens the application when there is none', (tester) async {
      final banks = FakeBankLinkRepository();
      banks.errors['listBanks'] = functionError('no_credentials');
      await pumpApp(
        tester,
        location: bankLinkPath,
        window: _tall,
        banks: banks,
      );
      expect(find.byType(CredentialsScreen), findsOneWidget);

      banks.errors.clear();
      await tester.enterText(find.byType(TextField), 'app-id');
      await tester.tap(find.text(pickKeyLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(saveCredentialsLabel));
      await tester.pumpAndSettle();
      expect(find.byType(BankLinkScreen), findsOneWidget);
      expect(find.text(allBanksLabel(2)), findsOneWidget);
    });

    test('knows the main banks by the words of their name', () {
      expect(isMainBank(testBank('Intesa Sanpaolo')), isTrue);
      expect(isMainBank(testBank('Crédit Agricole Italia')), isTrue);
      expect(isMainBank(testBank('ING')), isTrue);
      expect(isMainBank(testBank('Banca Ingegnosa')), isFalse);
      expect(isMainBank(testBank('Banca Alfa')), isFalse);
    });

    testWidgets('shows the own and the main banks, then all of them', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: bankLinkPath,
        window: _tall,
        banks: FakeBankLinkRepository(
          banks: [
            testBank('Banca Alfa'),
            testBank('Banca Beta'),
            testBank('UniCredit'),
          ],
          connections: [_connection(bank: 'Banca Beta')],
        ),
      );
      expect(find.text('Banca Beta'), findsOneWidget);
      expect(find.text('UniCredit'), findsOneWidget);
      expect(find.text('Banca Alfa'), findsNothing);

      await tester.tap(find.text(allBanksLabel(3)));
      await tester.pumpAndSettle();
      expect(find.text('Banca Alfa'), findsOneWidget);
      expect(find.text(allBanksLabel(3)), findsNothing);
    });

    testWidgets('says when the connection is missing', (tester) async {
      final banks = FakeBankLinkRepository();
      banks.errors['listBanks'] = noAnswer;
      await pumpApp(
        tester,
        location: bankLinkPath,
        window: _tall,
        banks: banks,
      );
      expect(find.text(needsConnectionMessage), findsOneWidget);
    });
  });

  group('H1', () {
    testWidgets('shows the banks with their status and accounts', (
      tester,
    ) async {
      final banks = FakeBankLinkRepository(
        credentials: EbCredentials(
          appId: 'app-id',
          updatedAt: DateTime(2031, 2, 16),
        ),
        connections: [
          _connection(
            status: 'revoked',
            lastError: 'consent_revoked',
            accounts: const [
              LinkedAccount(id: 'a1', name: 'Banca Alfa …0001', kind: 'bank'),
              LinkedAccount(id: 'a2', name: 'Carta …0002', kind: 'card'),
            ],
          ),
        ],
      );
      final router = await pumpApp(
        tester,
        location: accountsPath,
        banks: banks,
        now: _now,
      );
      expect(find.text('Banca Alfa'), findsOneWidget);
      expect(find.text(consentRevokedText), findsOneWidget);
      expect(find.text('Banca Alfa …0001'), findsOneWidget);
      expect(find.text('Carta di credito'), findsOneWidget);
      expect(find.text(credentialsSetLabel), findsOneWidget);

      // The logos come from the list of the banks, read once.
      expect(banks.bankLists, 1);
      expect(find.byType(CookieLogo), findsOneWidget);

      await tester.tap(find.text(renewLabel));
      await tester.pumpAndSettle();
      expect(router.location, bankLinkPath);
      expect(find.text(linkSheetTitle('Banca Alfa')), findsOneWidget);
    });

    testWidgets('waits for the start date to link a bank', (tester) async {
      await pumpApp(
        tester,
        location: accountsPath,
        banks: FakeBankLinkRepository(memberStartDate: DateTime(2031, 4)),
        now: _now,
      );
      expect(find.text(firstBankTitle), findsOneWidget);
      expect(
        find.text('Potrai collegare le banche dal 1° apr.'),
        findsOneWidget,
      );
      final link = find.widgetWithText(FilledButton, linkBankLabel);
      expect(tester.widget<FilledButton>(link).onPressed, isNull);
      expect(find.text(credentialsMissingLabel), findsOneWidget);
    });
  });
}
