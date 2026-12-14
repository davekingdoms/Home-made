import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/quick_tiles.dart';
import 'package:homemade/design/section_rail.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/plans/plan_detail_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The device time of the tests: a Saturday of December.
final _now = DateTime(2031, 12, 6, 9, 40);

/// An expanded window, below 1200 dp: the list is 360 dp wide.
const _tablet = Size(1000, 800);

/// Invented finances of Anna and Bruno: two movements to classify, a plan
/// to classify bought before the start date, and a shared expense of the
/// month before.
FakeFinanceRemote _finances({int unclassified = 3}) {
  final remote = FakeFinanceRemote(unclassified: unclassified)
    ..addMovement(
      transactionOf(
        't1',
        cents: -8240,
        date: '2031-12-06',
        counterparty: 'Alimentari Uno',
        minute: 2,
      ),
    )
    ..addMovement(
      transactionOf(
        't2',
        cents: 4500,
        date: '2031-12-05',
        counterparty: 'Bonifico di prova',
        minute: 1,
      ),
    )
    ..addMovement(
      transactionOf(
        't3',
        cents: -12900,
        date: '2031-11-14',
        counterparty: 'Arredi Esempio',
        accountId: cardId,
      ),
      kind: 'expense',
      categoryId: groceryId,
    )
    ..shares.removeWhere((share) => share.lineId == 'line-t3')
    ..shares.addAll([
      shareOf('line-t3', annaId, -6450),
      shareOf('line-t3', brunoId, -6450),
    ])
    ..plans = [
      planOf(
        'p1',
        merchant: 'Abbigliamento Esempio',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-02-18',
        beforeStart: 2,
      ),
    ];
  return remote;
}

/// The rows of the list, by title, in order.
List<String> _titles(WidgetTester tester) => [
  for (final row in tester.widgetList<TransactionRow>(
    find.byType(TransactionRow),
  ))
    row.title,
];

Finder get _rail => find.byType(SectionRail);

void main() {
  group('on a phone', () {
    usePhoneWindow();

    testWidgets('Da classificare: the rows, the number and the badge', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );

      expect(find.text('Movimenti'), findsWidgets);
      expect(_titles(tester), [
        'Alimentari Uno',
        'Bonifico di prova',
        'Abbigliamento Esempio',
      ]);
      expect(find.text('Oggi'), findsOneWidget);
      expect(find.text('Ieri'), findsOneWidget);
      expect(
        find.text('Piano in 3 rate · 2/3 pagate · PayPal'),
        findsOneWidget,
      );
      expect(
        find.text('Acquisto del 18 feb, prima dell’inizio'),
        findsOneWidget,
      );
      // The number of the server, in the segment and on the bar.
      expect(find.text('3'), findsNWidgets(2));
      // "Seleziona" only in "Da classificare"; Cerca in both views.
      expect(find.text('Seleziona'), findsOneWidget);
      expect(find.byTooltip('Cerca movimenti'), findsOneWidget);
    });

    testWidgets('the badge writes 99+ from 100, and hides at 0', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(unclassified: 100),
      );
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('99+'),
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is NavigationDestination &&
              widget.tooltip == 'Movimenti, 100 da classificare',
        ),
        findsOneWidget,
      );

      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: FakeFinanceRemote(unclassified: 0),
      );
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.byType(Badge),
        ),
        findsNothing,
      );
    });

    testWidgets('Tutti: the current month, then every day', (tester) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await tester.tap(find.text('Tutti').first);
      await tester.pumpAndSettle();

      expect(find.text('Dicembre'), findsOneWidget);
      expect(_titles(tester), ['Alimentari Uno', 'Bonifico di prova']);

      await tester.tap(find.text('Dicembre'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tutto il periodo').last);
      await tester.pumpAndSettle();
      expect(_titles(tester), [
        'Alimentari Uno',
        'Bonifico di prova',
        'Arredi Esempio',
      ]);
      // More months: their headers.
      expect(find.text('Dicembre 2031'), findsOneWidget);
      expect(find.text('Novembre 2031'), findsOneWidget);
      expect(find.text('Condivisa con Bruno'), findsOneWidget);
      expect(find.text('tua quota 64,50 €'), findsOneWidget);

      // Each view keeps its own filters.
      await tester.tap(find.text('Da classificare'));
      await tester.pumpAndSettle();
      expect(find.text('Tutto il periodo'), findsOneWidget);
      await tester.tap(find.text('Tutti').first);
      await tester.pumpAndSettle();
      expect(find.text('Tutto il periodo'), findsOneWidget);
    });

    testWidgets('the accounts chip keeps the own transactions of an account', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await tester.tap(find.text('Tutti i conti'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Carta Uno'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.text('Carta Uno'), findsOneWidget);
      expect(find.text('Nessun movimento con questi filtri'), findsOneWidget);
      await tester.tap(find.text('Togli i filtri'));
      await tester.pumpAndSettle();
      expect(_titles(tester), hasLength(3));
    });

    testWidgets('Tutto classificato', (tester) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: FakeFinanceRemote(unclassified: 0)
          ..addMovement(
            transactionOf('t1', cents: -100, date: '2031-12-01'),
            kind: 'expense',
            categoryId: groceryId,
          ),
      );
      expect(find.text('Tutto classificato'), findsOneWidget);
      expect(
        find.text(
          'I movimenti nuovi arrivano dalla banca tre volte al giorno.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('without a bank and without movements: link the bank', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: FakeFinanceRemote(
          unclassified: 0,
          accounts: const [
            CachedAccount(
              id: 'account-cash',
              kind: 'cash',
              displayName: 'Contanti',
              archived: false,
            ),
          ],
        ),
      );
      expect(find.text('Oppure aggiungi una spesa con +'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Collega la tua banca'),
      );
      await tester.pumpAndSettle();
      expect(router.location, '/finance/accounts');
    });

    testWidgets('without data, an error with "Riprova"', (tester) async {
      final finance = _finances()..error = offline;
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: finance,
      );
      expect(find.text('Movimenti non disponibili'), findsOneWidget);

      finance.error = null;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(_titles(tester), hasLength(3));
    });

    testWidgets('offline, the data saved and the chip', (tester) async {
      final finance = _finances();
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: finance,
      );
      finance.error = offline;
      await tester.drag(
        find.byType(TransactionRow).first,
        const Offset(0, 400),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(Chip, 'Offline'), findsOneWidget);
      expect(_titles(tester), hasLength(3));
    });

    testWidgets('a row opens E1 without the bar, and back returns', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await tester.tap(find.text('Alimentari Uno'));
      await tester.pumpAndSettle();

      expect(router.location, '$transactionsPath/t1');
      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);

      await systemBack(tester);
      expect(router.location, transactionsPath);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(_titles(tester), hasLength(3));
    });

    testWidgets('a plan opens E6, and back returns to the list', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await tester.tap(find.text('Abbigliamento Esempio'));
      await tester.pumpAndSettle();

      // Pushed on top of the list: the address stays the one of D1.
      expect(find.byType(PlanDetailScreen), findsOneWidget);
      expect(find.text('Classificazione del piano'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await systemBack(tester);
      expect(router.location, transactionsPath);
    });

    testWidgets('the cookie of the hub opens Da classificare', (tester) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await tester.tap(find.text('Tutti').first);
      await tester.pumpAndSettle();
      router.go('/');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(CookieTile));
      await tester.pumpAndSettle();
      expect(router.location, transactionsPath);
      expect(find.text('Tutto il periodo'), findsOneWidget);
      expect(_titles(tester).first, 'Alimentari Uno');
    });

    testWidgets('the cookie of the hub shows the number of the badge', (
      tester,
    ) async {
      // The hub reads the same function: the same number.
      await pumpApp(
        tester,
        now: _now,
        finance: _finances(unclassified: 5),
        hub: FakeHubRepository(hubData(unclassified: 5)),
      );
      expect(
        find.descendant(of: find.byType(CookieTile), matching: find.text('5')),
        findsOneWidget,
      );
    });
  });

  group('the cache', () {
    usePhoneWindow();

    late Directory dir;
    late FileDatabases databases;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('transactions_test');
      databases = FileDatabases(dir);
    });

    tearDown(() async {
      await databases.closeAll();
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // The temporary folder of the system cleans itself.
      }
    });

    testWidgets('the hub shows its snapshot without network', (tester) async {
      await pumpApp(tester, now: _now, financeDatabases: databases.opener);
      expect(find.text('Casa Esempio'), findsOneWidget);

      // Another run of the app, offline.
      final hub = FakeHubRepository()..error = offline;
      await pumpApp(
        tester,
        now: _now,
        hub: hub,
        finance: FakeFinanceRemote()..error = offline,
        financeDatabases: databases.opener,
      );
      expect(find.byType(HubScreen), findsOneWidget);
      expect(find.text('Casa Esempio'), findsOneWidget);
      expect(find.text('Offline · dati delle 9:40'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(CookieTile), matching: find.text('8')),
        findsOneWidget,
      );
    });

    testWidgets('"Esci" erases it', (tester) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
        financeDatabases: databases.opener,
      );
      expect(_titles(tester), hasLength(3));

      router.go('/settings/account');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Esci'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Esci'));
      await tester.pumpAndSettle();

      final cache = FinanceCache(databases.opener(anna.id));
      expect(await cache.read(), isNull);
      expect(await cache.readHub(), isNull);
    });
  });

  group('on an expanded window', () {
    testWidgets('the empty pane, then the detail next to the list', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        window: _tablet,
        finance: _finances(),
      );
      expect(
        find.text('Scegli un movimento per vederne il dettaglio.'),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(TransactionsList)).width, 360);
      // Nothing is chosen by itself.
      expect(
        tester
            .widgetList<TransactionRow>(find.byType(TransactionRow))
            .where((row) => row.selected),
        isEmpty,
      );

      await tester.tap(find.text('Bonifico di prova'));
      await tester.pumpAndSettle();
      expect(router.location, '$transactionsPath/t2');
      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(_rail, findsOneWidget);
      expect(find.byType(TransactionsList), findsOneWidget);
      expect(
        tester
            .widget<TransactionRow>(
              find.widgetWithText(TransactionRow, 'Bonifico di prova'),
            )
            .selected,
        isTrue,
      );

      // A plan replaces the detail in the pane.
      await tester.tap(find.text('Abbigliamento Esempio'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanDetailScreen), findsOneWidget);
      expect(find.byType(TransactionDetailScreen), findsNothing);

      // Back closes the detail first.
      await systemBack(tester);
      expect(router.location, transactionsPath);
      expect(
        find.text('Scegli un movimento per vederne il dettaglio.'),
        findsOneWidget,
      );
      await systemBack(tester);
      expect(router.location, '/finance/summary');
    });

    testWidgets('the list is 412 dp wide from 1200 dp', (tester) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        window: const Size(1280, 800),
        finance: _finances(),
      );
      expect(tester.getSize(find.byType(TransactionsList)).width, 412);
    });

    testWidgets('with nothing to classify the pane says so', (tester) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        window: _tablet,
        finance: FakeFinanceRemote(unclassified: 0),
      );
      expect(find.text('Tutto classificato'), findsWidgets);
    });

    testWidgets('the state stays when the window changes class', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        window: _tablet,
        finance: _finances(),
      );
      await tester.tap(find.text('Tutti').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alimentari Uno'));
      await tester.pumpAndSettle();

      setWindow(tester, const Size(400, 800));
      await tester.pumpAndSettle();
      expect(router.location, '$transactionsPath/t1');
      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await systemBack(tester);
      expect(find.text('Dicembre'), findsOneWidget);
    });
  });
}
