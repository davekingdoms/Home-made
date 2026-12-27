import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart';
import 'package:homemade/features/finance/accounts/account_notes.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/amount_sheet.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart';
import 'package:homemade/features/finance/accounts/manual_account_screen.dart';
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart'
    show deleteLabel;
import 'package:material_ui/material_ui.dart';

import 'helpers/bank_fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// A phone window tall enough for the whole screen.
const _tall = Size(400, 1400);

/// The time of the device in these tests.
final _now = DateTime(2031, 3, 10, 12);

OwnConnection _connection({
  String id = 'c1',
  String bank = 'Banca Alfa',
  String status = 'active',
  DateTime? lastSyncAt,
  DateTime? lastSuccessAt,
  String? lastError,
}) => OwnConnection(
  id: id,
  bankName: bank,
  country: 'IT',
  status: status,
  updatedAt: DateTime(2031, 3),
  validUntil: DateTime(2031, 8, 28),
  lastSyncAt: lastSyncAt ?? DateTime(2031, 3, 10, 9, 5),
  lastSuccessAt: lastSuccessAt ?? DateTime(2031, 3, 10, 9, 5),
  lastError: lastError,
);

AccountBalance _eur(String type, int cents) => AccountBalance(
  currency: 'EUR',
  type: type,
  cents: cents,
  fetchedAt: DateTime(2031, 3, 10, 9, 5),
);

/// Anna's accounts: a bank account with two types, a PayPal account with
/// dollars, cash without an opening balance, a manual card, an archived
/// account.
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
    kind: 'paypal',
    name: 'PayPal',
    version: 1,
    connectionId: 'c2',
    identifier: 'anna@example.com',
    excludedFromTotal: true,
    balance: _eur('XPCD', 2000),
    balances: [
      _eur('XPCD', 2000),
      const AccountBalance(currency: 'USD', type: 'XPCD', cents: 1240),
    ],
    lastRunOk: false,
  ),
  const OwnAccount(
    id: 'cash',
    kind: 'cash',
    name: 'Contanti',
    version: 1,
    balance: AccountBalance(currency: 'EUR', type: '', cents: -500),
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
  const OwnAccount(
    id: 'old',
    kind: 'bank',
    name: 'Conto vecchio',
    version: 1,
    connectionId: 'c1',
    archived: true,
    archivedByServer: true,
  ),
];

FakeBankLinkRepository _banks() => FakeBankLinkRepository(
  connections: [
    _connection(),
    _connection(
      id: 'c2',
      bank: 'PayPal',
      lastSyncAt: DateTime(2031, 3, 10, 9),
      lastSuccessAt: DateTime(2031, 3, 9, 20),
      lastError: 'bank_unavailable',
    ),
  ],
)..accounts = _accounts();

void main() {
  group('the outcome of a sync by hand', () {
    BankSyncResult result(
      String status, {
      String? code,
      int created = 0,
      int failed = 0,
      String bank = 'Banca Alfa',
    }) => BankSyncResult(
      connectionId: 'id-$bank',
      bankName: bank,
      status: status,
      errorCode: code,
      transactionsCreated: created,
      accountsFailed: failed,
    );

    test('says how many movements came', () {
      expect(syncOutcome([result('ok')]).text, syncDoneText);
      expect(
        syncOutcome([
          result('ok', created: 2),
          result('ok', created: 1, bank: 'B'),
        ]).text,
        'Conti aggiornati · 3 movimenti nuovi',
      );
      expect(
        syncOutcome([result('ok', created: 1)]).text,
        'Conti aggiornati · 1 movimento nuovo',
      );
    });

    test('names the bank of a problem, with its action', () {
      expect(
        syncOutcome([result('partial', code: 'bank_error', failed: 1)]).text,
        'Banca Alfa: 1 conto non aggiornato',
      );
      final consent = syncOutcome([result('error', code: 'consent_expired')]);
      expect(consent.text, 'Consenso di Banca Alfa scaduto');
      expect(consent.action, SyncAction.renew);
      expect(consent.connectionId, 'id-Banca Alfa');
      expect(
        syncOutcome([result('error', code: 'rate_limited')]).text,
        'Banca Alfa non accetta altri aggiornamenti per ora: riprova più '
        'tardi',
      );
      final failed = syncOutcome([result('error', code: 'bank_error')]);
      expect(failed.text, 'Aggiornamento di Banca Alfa non riuscito');
      expect(failed.action, SyncAction.retry);
    });

    test('counts the banks with a problem, else running and slow', () {
      final several = syncOutcome([
        result('error', code: 'bank_error'),
        result('partial', code: 'rate_limited', bank: 'B'),
        result('ok', bank: 'C'),
      ]);
      expect(several.text, '2 banche non aggiornate');
      expect(several.action, SyncAction.see);
      expect(syncOutcome([result('skipped')]).text, syncAlreadyRunningText);
      expect(
        syncOutcome([result('slow'), result('ok', bank: 'B')]).text,
        syncSlowText,
      );
    });
  });

  group('the notes of the syncs', () {
    final start = DateTime(2031);
    SyncRunRow row({
      required DateTime at,
      String? account,
      String status = 'ok',
      String trigger = 'schedule',
      String? code,
      bool incomplete = false,
      DateTime? from,
      int invalid = 0,
      int purchases = 0,
    }) => SyncRunRow(
      connectionId: 'c1',
      accountId: account,
      status: status,
      trigger: trigger,
      startedAt: at,
      errorCode: code,
      historyIncomplete: incomplete,
      historyFrom: from,
      rowsInvalid: invalid,
      purchaseAlreadyClassified: purchases,
    );

    test('keep what is recent, and the history of the first sync', () {
      final notes = syncNotes(
        rows: [
          row(
            account: 'a1',
            at: DateTime(2031, 1, 5),
            incomplete: true,
            from: DateTime(2031, 1, 3),
          ),
          row(account: 'a1', at: DateTime(2031, 3, 9), invalid: 2),
          row(account: 'a1', at: DateTime(2031, 2), invalid: 5),
          row(account: 'a2', at: DateTime(2031, 3, 10), status: 'skipped'),
          row(at: DateTime(2031, 3, 8), purchases: 1),
          row(at: DateTime(2031, 2, 8), purchases: 4),
        ],
        memberStart: start,
        now: _now,
      );
      expect(notes.accounts['a1'], [
        historyNote(DateTime(2031, 1, 3)),
        rowsInvalidNote(2),
      ]);
      expect(notes.connections['c1'], [purchaseNote(1)]);
      expect(notes.lastOk, {'a1': true, 'a2': false});
    });

    test('warn of a PayPal email of someone else until it is own', () {
      List<String>? note(Set<String> emails) => syncNotes(
        rows: [
          row(
            at: DateTime(2031, 1, 5),
            trigger: 'link',
            code: 'paypal_email_taken',
          ),
        ],
        memberStart: start,
        now: _now,
        paypalAccounts: [(id: 'p1', connectionId: 'c1', email: 'A@x.it')],
        ownEmails: emails,
      ).accounts['p1'];
      expect(note({}), [paypalEmailTakenNote]);
      expect(note({'a@x.it'}), isNull);
    });
  });

  group('the balances', () {
    test('follow the default order of the types', () {
      expect(defaultBalanceType(['CLBD', 'XPCD']), 'XPCD');
      expect(defaultBalanceType(['OTHR', 'ABCD']), 'ABCD');
      expect(defaultBalanceType([]), isNull);
      expect(balanceTypeName('CLAV'), 'Disponibile');
      expect(balanceTypeName('OTHR'), 'Altro');
      expect(balanceTypeName('OTHR', card: true), 'Disponibilità residua');
      expect(balanceTypeName('CLBD', card: true), 'Contabile');
    });

    test('show only the last digits of the identifier', () {
      expect(maskedIdentifier('IT00X0000000000000000001234'), 'IT…1234');
      expect(maskedIdentifier('anna@example.com'), 'anna@example.com');
      expect(otherCurrenciesText(_accounts()[1]), 'Anche 12,40\u00a0USD');
    });
  });

  group('H1', () {
    testWidgets('shows the total, the banks, cash and the manual accounts', (
      tester,
    ) async {
      final banks = _banks()
        ..otherMembers = true
        ..connectionNotes = {
          'c2': [purchaseNote(1)],
        };
      await pumpApp(
        tester,
        location: accountsPath,
        banks: banks,
        now: _now,
        window: _tall,
      );
      expect(find.text('1.184,56\u00a0€'), findsOneWidget);
      expect(find.text('Aggiornato alle 09:05'), findsOneWidget);
      // The total is in a card, as in the Summary.
      expect(
        find.ancestor(
          of: find.text(accountsTitle),
          matching: find.byType(Card),
        ),
        findsOneWidget,
      );
      expect(find.text(othersSeeTheirsText), findsOneWidget);
      expect(find.text('Conto corrente · 0001'), findsOneWidget);
      expect(find.text('1.234,56\u00a0€'), findsOneWidget);
      expect(find.text('Anche 12,40\u00a0USD'), findsOneWidget);
      expect(find.text(excludedLabel), findsOneWidget);
      expect(find.text(notUpdatedLabel), findsOneWidget);
      expect(find.text(purchaseNote(1)), findsOneWidget);
      expect(find.text(openingMissingText), findsOneWidget);
      expect(find.text('Carta di prova'), findsOneWidget);
      expect(find.text('−45,00\u00a0€'), findsOneWidget);
      expect(find.text(syncRetryLabel), findsOneWidget);

      // The archived accounts stay closed until asked.
      expect(find.text('Conto vecchio'), findsNothing);
      await tester.ensureVisible(find.text(archivedText(1)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(archivedText(1)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Conto vecchio'));
      expect(find.text('Conto vecchio'), findsOneWidget);
    });

    testWidgets('retries a bank and says how it went', (tester) async {
      final banks = _banks()
        ..runs['c2'] = const SyncRunState(status: 'ok', transactionsCreated: 2);
      await pumpApp(
        tester,
        location: accountsPath,
        banks: banks,
        now: _now,
        window: _tall,
      );
      await tester.tap(find.text(syncRetryLabel));
      await tester.pump();
      expect(find.text(updatingText), findsOneWidget);
      await tester.pump(syncPollInterval);
      await tester.pumpAndSettle();
      expect(banks.syncs, ['c2']);
      expect(find.text('Conti aggiornati · 2 movimenti nuovi'), findsOneWidget);
    });

    testWidgets('pulling down syncs every active bank', (tester) async {
      final banks = _banks()
        ..runs['c1'] = const SyncRunState(
          status: 'error',
          errorCode: 'consent_revoked',
        );
      final router = await pumpApp(
        tester,
        location: accountsPath,
        banks: banks,
        now: _now,
        window: _tall,
      );
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 500),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(syncPollInterval);
      await tester.pumpAndSettle();
      expect(banks.syncs.toSet(), {'c1', 'c2'});
      expect(find.text('Consenso di Banca Alfa scaduto'), findsOneWidget);
      await tester.tap(find.text(syncRenewLabel));
      await tester.pumpAndSettle();
      expect(router.location, bankLinkPath);
    });

    testWidgets('says when the network is missing', (tester) async {
      final banks = _banks();
      await pumpApp(
        tester,
        location: accountsPath,
        banks: banks,
        now: _now,
        window: _tall,
      );
      banks.errors['startSync'] = noAnswer;
      await tester.tap(find.text(syncRetryLabel));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text(syncOfflineText), findsOneWidget);
    });
  });

  group('H2', () {
    testWidgets('shows the balances of a bank account and changes it', (
      tester,
    ) async {
      final banks = _banks();
      await pumpApp(
        tester,
        location: accountPath('a1'),
        banks: banks,
        now: _now,
        window: _tall,
      );
      expect(
        find.text('Banca Alfa · Conto corrente · IT…0001'),
        findsOneWidget,
      );
      expect(find.text('1.234,56\u00a0€'), findsOneWidget);
      expect(find.text('Disponibile · al 10 mar, 09:05'), findsOneWidget);
      expect(find.text('Contabile'), findsOneWidget);
      expect(find.text('Disponibile · $defaultLabel'), findsOneWidget);
      expect(find.text('Consenso fino al 28 ago 2031'), findsOneWidget);

      // The balance shown.
      await tester.tap(find.text(shownBalanceTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contabile · 1.200,00\u00a0€'));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.preferredBalanceType, 'CLBD');

      // Out of the total.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.excludedFromTotal, isTrue);
      expect(find.text(excludedNote), findsOneWidget);

      // Renamed, then back to the default name.
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(renameLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Conto di casa');
      await tester.tap(find.text(saveLabel));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.name, 'Conto di casa');
      expect(find.text('Conto di casa'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(renameLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text(saveLabel));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.name, 'Banca Alfa 0001');
    });

    /// Movements on the manual card: two, one of them shared with Bruno.
    FakeFinanceRemote cardMovements() {
      final finance = FakeFinanceRemote();
      for (final id in ['t1', 't2']) {
        finance.addMovement(
          transactionOf(
            id,
            cents: -1000,
            date: '2031-03-02',
            accountId: 'm1',
            source: 'manual',
          ),
          kind: 'expense',
          categoryId: groceryId,
        );
      }
      finance.shares.add(shareOf('line-t1', brunoId, -500));
      return finance;
    }

    Future<void> askToDelete(WidgetTester tester) async {
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(deleteLabel));
      await tester.pumpAndSettle();
    }

    testWidgets('deletes a manual account, saying what goes with it', (
      tester,
    ) async {
      final banks = _banks();
      final router = await pumpApp(
        tester,
        location: accountPath('m1'),
        banks: banks,
        finance: cardMovements(),
        now: _now,
        window: _tall,
      );
      await askToDelete(tester);
      expect(find.text(deleteAccountTitle), findsOneWidget);
      expect(
        find.text(deleteAccountText(movements: 2, shared: 1)),
        findsOneWidget,
      );
      await tester.tap(find.text(cancelLabel));
      await tester.pumpAndSettle();
      expect(banks.deletedAccounts, isEmpty);

      await askToDelete(tester);
      await tester.tap(find.widgetWithText(FilledButton, deleteLabel));
      await tester.pumpAndSettle();
      expect(banks.deletedAccounts, [('m1', 1)]);
      expect(router.location, accountsPath);
      expect(find.text(deletedAccountSnack), findsOneWidget);
      expect(find.text('Carta di prova'), findsNothing);
    });

    testWidgets('stays on the account when it is not deleted', (tester) async {
      final banks = _banks()
        ..deleteAnswer = const OpResult(
          status: 'error',
          error: 'account_has_advances',
        );
      final router = await pumpApp(
        tester,
        location: accountPath('m1'),
        banks: banks,
        finance: cardMovements(),
        now: _now,
        window: _tall,
      );
      Future<void> tryAgain() async {
        await askToDelete(tester);
        await tester.tap(find.widgetWithText(FilledButton, deleteLabel));
        await tester.pumpAndSettle();
      }

      await tryAgain();
      expect(
        find.text(
          'Togli prima gli anticipi dei suoi movimenti e i loro rimborsi',
        ),
        findsOneWidget,
      );
      expect(find.text('Carta di prova'), findsOneWidget);

      // Changed elsewhere: one try only.
      banks
        ..deletedAccounts.clear()
        ..deleteAnswer = const OpResult(status: 'conflict', version: 2);
      await tryAgain();
      expect(find.text('Modificato altrove: riprova'), findsOneWidget);
      expect(banks.deletedAccounts, hasLength(1));

      banks.errors['deleteManualAccount'] = noAnswer;
      await tryAgain();
      expect(find.text(needsConnectionText), findsOneWidget);
      expect(router.location, accountPath('m1'));
    });

    testWidgets('a bank account and the cash are not deleted', (tester) async {
      final router = await pumpApp(
        tester,
        location: accountPath('a1'),
        banks: _banks(),
        now: _now,
        window: _tall,
      );
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      expect(find.text(archiveLabel), findsOneWidget);
      expect(find.text(deleteLabel), findsNothing);
      await tester.tapAt(const Offset(5, 700));
      await tester.pumpAndSettle();
      router.go(accountPath('cash'));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuButton<VoidCallback>), findsNothing);
    });

    test('the text of the confirmation follows the movements', () {
      expect(
        deleteAccountText(movements: 0),
        'Il conto non ha movimenti. Non si può tornare indietro.',
      );
      expect(
        deleteAccountText(movements: 12, shared: 4),
        'Spariscono il conto e i suoi 12 movimenti. 4 sono condivisi: cambia '
        'anche il saldo tra i membri. I suoi giroconti si annullano. Non si '
        'può tornare indietro: per tenere lo storico usa «Archivia».',
      );
      expect(
        deleteAccountText(archived: true),
        contains('tutti i suoi movimenti'),
      );
      expect(deleteAccountText(archived: true), endsWith('archiviato.'));
    });

    testWidgets('archives an account and takes it back', (tester) async {
      final banks = _banks();
      await pumpApp(
        tester,
        location: accountPath('m1'),
        banks: banks,
        now: _now,
        window: _tall,
      );
      expect(find.text('Carta di credito · conto manuale'), findsOneWidget);
      expect(find.text(computedNote), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(archiveLabel));
      await tester.pumpAndSettle();
      expect(find.text(archiveQuestion), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, archiveLabel));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.archived, isTrue);
      expect(find.text(archivedTitle), findsOneWidget);

      await tester.tap(find.text(undoLabel));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.archived, isFalse);
      expect(find.text(archivedTitle), findsNothing);
    });

    testWidgets('sets the opening balance of cash', (tester) async {
      final banks = _banks();
      await pumpApp(
        tester,
        location: accountPath('cash'),
        banks: banks,
        now: _now,
        window: _tall,
      );
      expect(find.byType(PopupMenuButton<VoidCallback>), findsNothing);
      await tester.tap(find.text(openingTitleOn(DateTime(2000))));
      await tester.pumpAndSettle();
      expect(find.text(dontKnowLabel), findsOneWidget);
      for (final key in ['8', '0']) {
        await tester.tap(find.bySemanticsLabel(key));
        await tester.pump();
      }
      await tester.tap(find.widgetWithText(FilledButton, saveLabel));
      await tester.pumpAndSettle();
      expect(banks.changes.last.$2.openingBalanceCents, 8000);
    });

    testWidgets('sends an account no longer authorized to the link', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        location: accountPath('old'),
        banks: _banks(),
        now: _now,
        window: _tall,
      );
      expect(find.text(notAuthorizedText), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      expect(find.text(restoreLabel), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.text(linkAgainLabel));
      await tester.pumpAndSettle();
      expect(router.location, bankLinkPath);
    });

    testWidgets('says why a change was not saved', (tester) async {
      final banks = _banks();
      await pumpApp(
        tester,
        location: accountPath('a1'),
        banks: banks,
        now: _now,
        window: _tall,
      );
      banks.errors['updateAccount'] = noAnswer;
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text(needsConnectionText), findsOneWidget);
    });
  });

  group('H5', () {
    testWidgets('creates a manual card with its debt', (tester) async {
      final banks = _banks();
      await pumpApp(
        tester,
        location: manualAccountPath,
        banks: banks,
        now: _now,
        window: _tall,
      );
      final save = find.widgetWithText(TextButton, saveLabel);
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Carta Gamma');
      await tester.tap(find.text('Carta di credito'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(todayDebtTitle));
      await tester.pumpAndSettle();
      for (final key in ['1', '2']) {
        await tester.tap(find.bySemanticsLabel(key));
        await tester.pump();
      }
      await tester.tap(find.widgetWithText(FilledButton, saveLabel));
      await tester.pumpAndSettle();
      expect(find.text('−12,00\u00a0€'), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final created = banks.allAccounts.last;
      expect(created.name, 'Carta Gamma');
      expect(created.cashAccountType, 'CARD');
      expect(created.openingBalanceCents, -1200);
      expect(find.byType(AccountDetailScreen), findsOneWidget);
      expect(find.text('Carta di credito · conto manuale'), findsOneWidget);
    });
  });

  group('H4', () {
    testWidgets('marks the banks in trial', (tester) async {
      await pumpApp(
        tester,
        location: bankLinkPath,
        window: _tall,
        banks: FakeBankLinkRepository(
          banks: [
            const LinkableBank(
              name: 'UniCredit',
              country: 'IT',
              maximumConsentValidity: Duration(days: 180),
              beta: true,
            ),
            testBank('Intesa Sanpaolo'),
          ],
        ),
      );
      expect(find.text(betaLabel), findsOneWidget);
    });
  });
}
