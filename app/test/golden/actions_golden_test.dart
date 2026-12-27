@Tags(['golden'])
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/amount_input.dart';
import '../helpers/design_harness.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone and an expanded tablet in landscape.
const _phone = Size(390, 844);
const _expanded = Size(1280, 800);

/// An invented Friday: the movements are of the weeks before.
final _now = DateTime(2026, 11, 20, 9, 40);
const _start = '2026-10-01';

/// Invented categories of the initial list.
List<CachedCategory> _categories() => [
  categoryOf('home', 'Casa'),
  categoryOf('furniture', 'Arredo ed elettrodomestici', parent: 'home'),
  categoryOf('food', 'Cibo', position: 1),
  categoryOf('grocery', 'Spesa', parent: 'food'),
  categoryOf('restaurants', 'Ristoranti', parent: 'food', position: 1),
  categoryOf('person', 'Persona', position: 2),
  categoryOf('clothes', 'Abbigliamento', parent: 'person'),
  categoryOf('salary', 'Stipendio', kind: 'income'),
];

/// Anna and Bruno from [_start]; with [carla], Carla from 17 November.
FakeFinanceRemote _remote({bool carla = false, String start = _start}) {
  final members = [
    member(annaId, 'Anna', start: start),
    member(brunoId, 'Bruno', start: start),
    if (carla) member(carlaId, 'Carla', start: '2026-11-17'),
  ];
  return FakeFinanceRemote(
      unclassified: 0,
      members: members,
      categories: _categories(),
    )
    ..householdStartDate = start
    ..shareSets = [
      CachedShareSet(id: 'set-1', validFrom: start),
      if (carla) const CachedShareSet(id: 'set-2', validFrom: '2026-11-17'),
    ]
    ..shareWeights = [
      const CachedShareWeight(setId: 'set-1', memberId: annaId, weight: '1'),
      const CachedShareWeight(setId: 'set-1', memberId: brunoId, weight: '1'),
      if (carla) ...const [
        CachedShareWeight(setId: 'set-2', memberId: annaId, weight: '1'),
        CachedShareWeight(setId: 'set-2', memberId: brunoId, weight: '1'),
        CachedShareWeight(setId: 'set-2', memberId: carlaId, weight: '1'),
      ],
    ];
}

/// A movement of Anna on Banca Uno classified as Cibo › Spesa, with
/// [shares] by member.
void _expense(
  FakeFinanceRemote remote,
  String id, {
  required String counterparty,
  required int cents,
  required String date,
  required Map<String, int> shares,
}) {
  remote.addMovement(
    transactionOf(id, cents: cents, date: date, counterparty: counterparty),
    kind: 'expense',
    categoryId: 'grocery',
  );
  remote.shares
    ..removeWhere((share) => share.lineId == 'line-$id')
    ..addAll([
      for (final MapEntry(:key, :value) in shares.entries)
        shareOf('line-$id', key, value),
    ]);
}

/// A window [size] dp wide and high, one pixel per dp, in the dark theme.
void _window(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  setWindow(tester, size);
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
}

/// The menu ⋮ of E1 and its actions, the plan detail (E6), the PayPal
/// payment and the PayPal settings (I13), in Teal dark
/// (`docs/spec/dettaglio.md`).
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    FakeFinanceRemote finance,
    String location, {
    Size window = _phone,
    DateTime? now,
  }) async {
    _window(tester, window);
    await pumpApp(
      tester,
      location: location,
      now: now ?? _now,
      finance: finance,
      classification: FakeClassificationRemote(finance),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, [String? item]) async {
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    if (item != null) await tapText(tester, item);
  }

  Finder screen() => find.byType(MaterialApp);

  FakeFinanceRemote market() => _remote()
    .._expenseOf(
      'tm',
      counterparty: 'Alimentari Uno',
      cents: -8240,
      date: '2026-11-06',
      shares: {annaId: -4120, brunoId: -4120},
    );

  testWidgets('E1: the menu ⋮', (tester) async {
    await pump(tester, market(), '$transactionsPath/tm');
    await menu(tester);
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_menu_phone_dark.png'),
    );
  });

  testWidgets('E1: "Dividi in righe"', (tester) async {
    await pump(tester, market(), '$transactionsPath/tm');
    await menu(tester, 'Dividi in righe');
    await tapText(tester, 'Importo');
    await typeAmount(tester, '20');
    await tapText(tester, 'Fatto');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/split_lines_sheet_phone_dark.png'),
    );
  });

  testWidgets('E1: the sheet of the second line', (tester) async {
    final finance = market();
    await FakeClassificationRemote(finance).splitLine(
      lineId: 'line-tm',
      parts: const [(id: 'line-tm-2', cents: -2000)],
    );
    await pump(tester, finance, '$transactionsPath/tm');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('line-amount-Riga 2')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('line-amount-Riga 2')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Riga 2').hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('line-amount-Riga 2')));
    await tester.pumpAndSettle();
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/line_amount_sheet_phone_dark.png'),
    );
  });

  testWidgets('E1: a new date with the default shares', (tester) async {
    final finance = _remote(carla: true)
      .._expenseOf(
        'tm',
        counterparty: 'Alimentari Uno',
        cents: -8240,
        date: '2026-11-06',
        shares: {annaId: -4120, brunoId: -4120},
      );
    await pump(tester, finance, '$transactionsPath/tm');
    await menu(tester, 'Cambia la data');
    await tapText(tester, '18');
    await tapText(tester, 'OK');
    expect(find.byType(DangerDialog), findsOneWidget);
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/date_confirm_defaults_phone_dark.png'),
    );
  });

  testWidgets('E1: a new date before a member joined', (tester) async {
    final finance = _remote(carla: true)
      .._expenseOf(
        'tp',
        counterparty: 'Pizzeria Da Gino',
        cents: -9000,
        date: '2026-11-20',
        shares: {annaId: -3000, brunoId: -3000, carlaId: -3000},
      );
    await pump(tester, finance, '$transactionsPath/tp');
    await menu(tester, 'Cambia la data');
    await tapText(tester, '10');
    await tapText(tester, 'OK');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/date_confirm_blocked_phone_dark.png'),
    );
  });

  testWidgets('E1: "Non è un giroconto"', (tester) async {
    final finance = _remote()
      ..addMovement(
        transactionOf(
          'tc',
          cents: -1500,
          date: '2026-11-12',
          counterparty: 'PayPal Europe',
        ),
        kind: 'transfer',
      )
      ..transfers['tr1'] = transferOf(
        'tr1',
        from: bankId,
        to: paypalId,
        outId: 'tc',
      );
    finance.lines['line-tc'] = finance.lines['line-tc']!.copyWith(
      transferId: const Value('tr1'),
    );
    await pump(tester, finance, '$transactionsPath/tc');
    await menu(tester, 'Non è un giroconto');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/transfer_cancel_confirm_phone_dark.png'),
    );
  });

  /// Abbigliamento Esempio, 3 instalments, bought before the start date: one
  /// instalment before it, one arrived to classify.
  FakeFinanceRemote fashion() {
    final finance = _remote(start: '2026-10-20')
      ..plans = [
        planOf(
          'pm',
          merchant: 'Abbigliamento Esempio',
          totalCents: 9999,
          count: 3,
          purchaseDate: '2026-10-13',
          beforeStart: 1,
        ),
      ]
      ..addMovement(
        transactionOf(
          'r2',
          cents: -3333,
          date: '2026-11-12',
          counterparty: 'Abbigliamento Esempio',
          accountId: paypalId,
          planId: 'pm',
        ),
      )
      ..unclassified = 1;
    return finance;
  }

  testWidgets('E6: a plan to classify, from Da classificare', (tester) async {
    await pump(tester, fashion(), planPath('pm', inbox: true));
    await tapText(tester, 'Categoria');
    await tapText(tester, 'Persona');
    await tapText(tester, 'Abbigliamento');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/plan_inbox_phone_dark.png'),
    );
  });

  testWidgets('E6: a plan classified and shared', (tester) async {
    final finance = _remote()
      ..plans = [
        planOf(
          'pc',
          merchant: 'Arredi Esempio',
          totalCents: 29997,
          count: 3,
          purchaseDate: '2027-01-10',
          categoryId: 'furniture',
        ),
      ]
      ..planShares = [
        const CachedPlanShare(planId: 'pc', memberId: annaId, weight: '1'),
        const CachedPlanShare(planId: 'pc', memberId: brunoId, weight: '1'),
      ];
    for (final (id, date) in [('c1', '2027-01-10'), ('c2', '2027-02-09')]) {
      finance.addMovement(
        transactionOf(
          id,
          cents: -9999,
          date: date,
          counterparty: 'Arredi Esempio',
          accountId: paypalId,
          planId: 'pc',
        ),
        kind: 'expense',
        categoryId: 'furniture',
      );
    }
    await pump(
      tester,
      finance,
      planPath('pc'),
      now: DateTime(2027, 2, 20, 9, 40),
    );
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/plan_shared_phone_dark.png'),
    );

    // The question on the instalments already classified.
    await tapText(tester, 'Ripartizione');
    await tapText(tester, 'Mia');
    await tapText(tester, 'Conferma');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/plan_apply_phone_dark.png'),
    );
    await tapText(tester, 'Solo alle prossime');
  });

  testWidgets('E6: a cancelled plan', (tester) async {
    final finance = fashion();
    finance.plans[0] = finance.plans[0].copyWith(cancelled: true);
    await pump(tester, finance, planPath('pm'));
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/plan_cancelled_phone_dark.png'),
    );
  });

  testWidgets('E6 in the double pane', (tester) async {
    await pump(tester, fashion(), transactionsPath, window: _expanded);
    await tapText(tester, 'Abbigliamento Esempio');
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_expanded_plan_dark.png'),
    );
  });

  /// A PayPal payment of 75,00 € and the charge on Banca Uno of
  /// [chargeCents] that funds it.
  FakeFinanceRemote funded({int chargeCents = -7500}) {
    final finance = _remote()
      ..addMovement(
        transactionOf(
          'pay',
          cents: -7500,
          date: '2026-11-07',
          counterparty: 'Negozio di prova',
          accountId: paypalId,
        ),
        kind: 'expense',
        categoryId: 'clothes',
      )
      ..addMovement(
        transactionOf(
          'charge',
          cents: chargeCents,
          date: '2026-11-09',
          counterparty: 'PayPal Europe',
        ),
        kind: 'transfer',
      )
      ..transfers['tr1'] = transferOf(
        'tr1',
        from: bankId,
        to: paypalId,
        outId: 'charge',
        fundedId: 'pay',
      );
    finance.lines['line-charge'] = finance.lines['line-charge']!.copyWith(
      transferId: const Value('tr1'),
    );
    return finance;
  }

  testWidgets('E1: a PayPal payment funded by the bank', (tester) async {
    await pump(tester, funded(), '$transactionsPath/pay');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_paypal_funded_phone_dark.png'),
    );
  });

  testWidgets('E1: a PayPal payment split between balance and bank', (
    tester,
  ) async {
    await pump(tester, funded(chargeCents: -3000), '$transactionsPath/pay');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_paypal_split_phone_dark.png'),
    );
  });

  testWidgets('I13: two PayPal accounts', (tester) async {
    final finance = _remote()
      ..accounts = [
        ...ownAccounts().where((account) => account.kind != 'paypal'),
        const CachedAccount(
          id: paypalId,
          kind: 'paypal',
          displayName: 'PayPal',
          archived: false,
          fundingAccountId: bankId,
          identifier: 'anna@example.com',
        ),
        const CachedAccount(
          id: 'account-paypal-2',
          kind: 'paypal',
          displayName: 'PayPal',
          archived: false,
          identifier: 'anna.casa@example.com',
        ),
      ];
    await pump(tester, finance, '/settings/finance/paypal');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/settings_paypal_phone_dark.png'),
    );
  });
}

extension on FakeFinanceRemote {
  /// [_expense] in a cascade.
  void _expenseOf(
    String id, {
    required String counterparty,
    required int cents,
    required String date,
    required Map<String, int> shares,
  }) => _expense(
    this,
    id,
    counterparty: counterparty,
    cents: cents,
    date: date,
    shares: shares,
  );
}
