@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/pet_sprite.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/analysis_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/investment_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/savings_fakes.dart';

/// Windows, in dp: a phone and an expanded tablet in landscape.
const _phone = Size(390, 844);
const _tablet = Size(1280, 800);

/// An invented Saturday of December.
final _now = DateTime(2031, 12, 6, 11, 40);

List<CachedCategory> _categories() => [
  categoryOf('home', 'Casa'),
  categoryOf('utilities', 'Utenze', parent: 'home'),
  categoryOf('food', 'Cibo', position: 1),
  categoryOf('grocery', 'Spesa', parent: 'food'),
  categoryOf('restaurants', 'Ristoranti', parent: 'food', position: 1),
  categoryOf('transport', 'Trasporti', position: 2),
  categoryOf('fuel', 'Carburante', parent: 'transport'),
  categoryOf('free-time', 'Tempo libero', position: 3),
  categoryOf('sport', 'Sport', parent: 'free-time'),
  categoryOf('pets', 'Animali', position: 4),
  categoryOf('salary', 'Stipendio', kind: 'income'),
];

/// The first days of December of Anna and Bruno: own and shared expenses,
/// one paid by Bruno, an income, a transfer and an instalment.
FakeFinanceRemote _finances() {
  final remote = FakeFinanceRemote(unclassified: 0, categories: _categories());
  var minute = 100;
  void add(
    String id,
    int cents,
    String date,
    String counterparty, {
    String kind = 'expense',
    String? category,
    String? time,
    String paidBy = annaId,
    bool shared = false,
    String accountId = bankId,
    String? planId,
    String? transferId,
  }) {
    minute--;
    if (paidBy == annaId) {
      remote.transactions[id] = transactionOf(
        id,
        cents: cents,
        date: date,
        time: time,
        counterparty: counterparty,
        accountId: accountId,
        planId: planId,
        minute: minute,
      );
    }
    final line = 'line-$id';
    remote.lines[line] = lineOf(
      line,
      transactionId: id,
      cents: cents,
      date: date,
      time: time,
      kind: kind,
      categoryId: category,
      counterparty: counterparty,
      paidBy: paidBy,
      planId: planId,
      transferId: transferId,
      minute: minute,
    );
    remote.shares.addAll([
      if (shared) ...[
        shareOf(line, annaId, cents ~/ 2),
        shareOf(line, brunoId, cents ~/ 2),
      ] else
        shareOf(line, paidBy, cents),
    ]);
  }

  add(
    'market',
    -6240,
    '2031-12-06',
    'Alimentari Uno',
    category: 'grocery',
    time: '10:15',
    shared: true,
  );
  add(
    'power',
    -9600,
    '2031-12-05',
    'Acqua e Luce',
    category: 'utilities',
    paidBy: brunoId,
    shared: true,
  );
  add(
    'top-up',
    -4500,
    '2031-12-05',
    'PayPal',
    kind: 'transfer',
    transferId: 'tr1',
  );
  add(
    'sport',
    -3333,
    '2031-12-04',
    'Sport Più',
    category: 'sport',
    accountId: paypalId,
    planId: 'p1',
  );
  add(
    'pizza',
    -3800,
    '2031-12-03',
    'Pizzeria di prova',
    category: 'restaurants',
    time: '20:30',
    accountId: cardId,
    shared: true,
  );
  add(
    'salary',
    185000,
    '2031-12-01',
    'Ditta di prova',
    kind: 'income',
    category: 'salary',
  );
  add(
    'fuel',
    -5000,
    '2031-12-01',
    'Distributore Nord',
    category: 'fuel',
    accountId: cardId,
  );
  return remote
    ..transfers['tr1'] = transferOf('tr1', from: bankId, to: paypalId)
    ..plans = [
      planOf(
        'p1',
        merchant: 'Sport Più',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-11-04',
        categoryId: 'sport',
      ),
    ];
}

/// The screens of the README in the root of the repository, which shows
/// these very pictures: they follow the app at every update of the goldens.
/// Invented numbers, two pixels per dp, Teal: the first four phones and the
/// tablet dark, the last four phones light.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(() async {
    await loadAppFonts();
    // The image is decoded outside the fake time of the tests.
    await PetSprite.labradorYellow.load();
    WidgetsApp.debugAllowBannerOverride = false;
  });
  tearDownAll(() => WidgetsApp.debugAllowBannerOverride = true);

  void prepare(
    WidgetTester tester, {
    Size window = _phone,
    Brightness brightness = Brightness.dark,
  }) {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, window);
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
  }

  Future<void> matches(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/readme_$name.png'),
  );

  testWidgets('hub, with the dog', (tester) async {
    prepare(tester);
    await pumpApp(
      tester,
      accounts: FakeAccountRepository(
        status: readyAccount.copyWith(displayName: 'Anna'),
      ),
      now: _now,
      store: MemoryLocalStore(location: testCityChoice),
      pets: FakePetsRepository(
        pets: const [
          Pet(
            id: 'fido',
            draft: PetDraft(
              name: 'Fido',
              species: PetSpecies.dog,
              breed: PetBreed.labrador,
              coat: PetCoat.yellow,
            ),
          ),
        ],
      ),
    );
    // The dog has crossed the card and waits off it, 40 seconds at most: it
    // comes back from the right.
    await tester.pump(const Duration(seconds: 40));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(HubScreen), findsOneWidget);
    await matches('hub');
  });

  testWidgets('summary', (tester) async {
    prepare(tester);
    await pumpApp(
      tester,
      location: summaryPath,
      now: _now,
      piggyBanks: FakePiggyBanksRepository(boardBanks()),
      finance: _finances(),
    );
    await matches('summary');
  });

  testWidgets('movements', (tester) async {
    prepare(tester);
    await pumpApp(
      tester,
      location: transactionsPath,
      now: _now,
      finance: _finances(),
    );
    await tester.tap(find.text('Tutti').first);
    await tester.pumpAndSettle();
    await matches('movements');
  });

  testWidgets('split of an expense', (tester) async {
    prepare(tester);
    await pumpApp(
      tester,
      location: detailPath('market'),
      now: _now,
      finance: _finances(),
    );
    await tester.tap(find.text('Ripartizione').last);
    await tester.pumpAndSettle();
    await matches('split');
  });

  testWidgets('balances', (tester) async {
    prepare(tester, brightness: Brightness.light);
    await pumpApp(
      tester,
      location: balancesPath,
      now: _now,
      finance: _finances(),
    );
    await matches('balances');
  });

  testWidgets('analysis', (tester) async {
    prepare(tester, brightness: Brightness.light);
    await pumpApp(
      tester,
      location: analysisPath,
      now: analysisNow,
      preferences: FakePreferencesRepository(
        account: {
          PreferenceKeys.categoryChart: CategoryChartKind.donutAmount.name,
        },
      ),
    );
    await matches('analysis');
  });

  testWidgets('piggy bank', (tester) async {
    prepare(tester, brightness: Brightness.light);
    await pumpApp(
      tester,
      location: piggyBankPath('vacanze'),
      now: _now,
      piggyBanks: FakePiggyBanksRepository(boardBanks()),
      finance: _finances(),
    );
    await matches('savings');
  });

  testWidgets('investment', (tester) async {
    prepare(tester, brightness: Brightness.light);
    await pumpApp(
      tester,
      location: investmentPath('f1'),
      now: DateTime(2031, 2, 12, 12),
      investments: FakeInvestmentsRepository(twoFunds()),
    );
    await matches('investment');
  });

  testWidgets('movements and detail on a tablet', (tester) async {
    prepare(tester, window: _tablet);
    await pumpApp(
      tester,
      location: transactionsPath,
      now: _now,
      finance: _finances(),
    );
    await tester.tap(find.text('Tutti').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alimentari Uno'));
    await tester.pumpAndSettle();
    await matches('tablet');
  });
}
