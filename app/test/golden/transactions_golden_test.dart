@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone and an expanded tablet in landscape.
const _phone = Size(390, 844);
const _expanded = Size(1280, 800);

/// An invented Thursday of November: "Oggi", "Ieri", "mar 18 novembre".
final _now = DateTime(2031, 11, 20, 9, 40);

/// The start date of Anna in these pictures.
const _start = '2031-11-01';

const _contoDue = 'account-second';

/// Banca Uno, Carta Uno, Conto Due and PayPal.
List<CachedAccount> _accounts() => [
  ...ownAccounts(),
  const CachedAccount(
    id: _contoDue,
    kind: 'bank',
    displayName: 'Conto Due',
    archived: false,
  ),
];

/// Invented categories, a few of the initial list.
List<CachedCategory> _categories() {
  CachedCategory category(String id, String name, {String? parent}) =>
      categoryOf(
        id,
        name,
        parent: parent,
        kind: id == 'salary' ? 'income' : 'expense',
      );
  return [
    category('food', 'Cibo'),
    category('grocery', 'Alimentari', parent: 'food'),
    category('home', 'Casa'),
    category('utilities', 'Utenze', parent: 'home'),
    category('free-time', 'Tempo libero'),
    category('sport', 'Sport', parent: 'free-time'),
    category('gifts', 'Regali e donazioni'),
    category('gift', 'Regali', parent: 'gifts'),
    category('salary', 'Stipendio'),
  ];
}

FakeFinanceRemote _remote({
  required int unclassified,
  List<CachedMember>? members,
}) => FakeFinanceRemote(
  unclassified: unclassified,
  members:
      members ??
      [
        member(annaId, 'Anna', start: _start),
        member(brunoId, 'Bruno', start: _start),
      ],
  accounts: _accounts(),
  categories: _categories(),
)..householdStartDate = _start;

/// "Da classificare · 2 membri": five movements and a plan bought before the
/// start date.
FakeFinanceRemote _inbox() {
  final remote = _remote(unclassified: 6);
  var minute = 0;
  void add(
    String id,
    int cents,
    String date,
    String counterparty, {
    String accountId = bankId,
    String? planId,
    String? time,
  }) => remote.addMovement(
    transactionOf(
      id,
      cents: cents,
      date: date,
      counterparty: counterparty,
      accountId: accountId,
      planId: planId,
      time: time,
      minute: minute++,
    ),
  );
  add('t1', 4500, '2031-11-20', 'Bonifico di prova');
  add('t2', -8240, '2031-11-20', 'Alimentari Uno', time: '18:45');
  add('t3', -6000, '2031-11-19', 'Distributore Nord', accountId: _contoDue);
  add('t4', -2399, '2031-11-19', 'Negozio Online', accountId: cardId);
  add(
    'r2',
    -3333,
    '2031-11-12',
    'Abbigliamento Esempio',
    accountId: paypalId,
    planId: 'p1',
  );
  add('t5', -1450, '2031-11-03', 'Farmacia Comunale');
  return remote
    ..plans = [
      planOf(
        'p1',
        merchant: 'Abbigliamento Esempio',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-10-18',
        beforeStart: 1,
      ),
    ];
}

/// "Tutti · novembre": shared, paid by Bruno, a transfer of the server, an
/// instalment, an income and a gift for Bruno.
FakeFinanceRemote _all({bool alone = false}) {
  final remote = _remote(
    unclassified: 0,
    members: alone ? [member(annaId, 'Anna', start: _start)] : null,
  );
  var minute = 0;
  void add(
    String id,
    int cents,
    String date,
    String counterparty, {
    String? kind = 'expense',
    String? categoryId,
    String paidBy = annaId,
    Map<String, int>? shares,
    String accountId = bankId,
    String? planId,
    String? transferId,
  }) {
    final line = 'line-$id';
    if (paidBy == annaId) {
      remote.transactions[id] = transactionOf(
        id,
        cents: cents,
        date: date,
        counterparty: counterparty,
        accountId: accountId,
        planId: planId,
        minute: minute,
      );
    }
    remote.lines[line] = lineOf(
      line,
      transactionId: id,
      cents: cents,
      date: date,
      kind: kind,
      categoryId: categoryId,
      counterparty: counterparty,
      paidBy: paidBy,
      planId: planId,
      transferId: transferId,
      minute: minute++,
    );
    remote.shares.addAll([
      for (final MapEntry(key: member, value: share)
          in (shares ?? {paidBy: cents}).entries)
        shareOf(line, member, share),
    ]);
  }

  add(
    'a1',
    -8240,
    '2031-11-20',
    'Alimentari Uno',
    categoryId: 'grocery',
    shares: alone ? null : {annaId: -4120, brunoId: -4120},
  );
  if (!alone) {
    add(
      'b1',
      -9600,
      '2031-11-19',
      'Acqua e Luce',
      categoryId: 'utilities',
      paidBy: brunoId,
      shares: {annaId: -4800, brunoId: -4800},
    );
  }
  add('a2', -4500, '2031-11-19', 'PayPal', kind: 'transfer', transferId: 'tr1');
  add(
    'a3',
    -3333,
    '2031-11-18',
    'Sport Più',
    categoryId: 'sport',
    accountId: paypalId,
    planId: 'p2',
  );
  add(
    'a4',
    185000,
    '2031-11-18',
    'Ditta di prova',
    kind: 'income',
    categoryId: 'salary',
  );
  add(
    'a5',
    -1800,
    '2031-11-18',
    'Libreria del Corso',
    categoryId: 'gift',
    shares: alone ? null : {brunoId: -1800},
  );
  remote
    ..transfers['tr1'] = transferOf('tr1', from: bankId, to: paypalId)
    ..plans = [
      planOf(
        'p2',
        merchant: 'Sport Più',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-10-18',
        beforeStart: 1,
        categoryId: 'sport',
      ),
    ];
  return remote;
}

/// A window [size] dp wide and high, one pixel per dp, in the dark theme:
/// the app follows the system and starts in Teal.
void _window(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  setWindow(tester, size);
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  // The tests draw shadows as solid black outlines; the phone draws the
  // real ones, as under the "+" button.
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
}

/// Transactions (D1), read only, in Teal dark (`docs/spec/movimenti.md`).
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    FakeFinanceRemote finance, {
    Size window = _phone,
    bool all = false,
  }) async {
    _window(tester, window);
    await pumpApp(
      tester,
      location: transactionsPath,
      now: _now,
      finance: finance,
    );
    if (all) {
      await tester.tap(find.text('Tutti').first);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Da classificare, two members, with a plan', (tester) async {
    await pump(tester, _inbox());
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_inbox_phone_dark.png'),
    );
  });

  testWidgets('Tutti, the current month', (tester) async {
    await pump(tester, _all(), all: true);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_all_phone_dark.png'),
    );
  });

  testWidgets('Tutto classificato', (tester) async {
    final finance = _remote(unclassified: 0)
      ..addMovement(
        transactionOf(
          't1',
          cents: -1450,
          date: '2031-11-03',
          counterparty: 'Farmacia Comunale',
        ),
        kind: 'expense',
        categoryId: 'grocery',
      );
    await pump(tester, finance);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_empty_phone_dark.png'),
    );
  });

  testWidgets('Tutti with one member', (tester) async {
    await pump(tester, _all(alone: true), all: true);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_one_member_phone_dark.png'),
    );
  });

  testWidgets('the double pane, with the pane empty', (tester) async {
    await pump(tester, _inbox(), window: _expanded);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_expanded_empty_dark.png'),
    );
  });

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Finder screen() => find.byType(MaterialApp);

  /// Tutti as the Summary opens it: Spesa and Condivise.
  Future<void> fromSummary(WidgetTester tester) async {
    _window(tester, _phone);
    await pumpApp(
      tester,
      location: '$transactionsPath?view=all&split=shared',
      now: _now,
      finance: _all(),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('D2, two members, opened from Condivise', (tester) async {
    await fromSummary(tester);
    await tap(tester, 'Filtri · 2');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/transactions_filters_phone_dark.png'),
    );
  });

  testWidgets('D2, one member', (tester) async {
    await pump(tester, _all(alone: true), all: true);
    await tap(tester, 'Filtri');
    await expectLater(
      screen(),
      matchesGoldenFile(
        'goldens/transactions_filters_one_member_phone_dark.png',
      ),
    );
  });

  testWidgets('Tutti from Condivise: the chips and the total row', (
    tester,
  ) async {
    await fromSummary(tester);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile(
        'goldens/transactions_all_filtered_total_phone_dark.png',
      ),
    );
  });

  testWidgets('E2 with more than one choice', (tester) async {
    await pump(tester, _all(), all: true);
    await tap(tester, 'Filtri');
    await tap(tester, 'Categoria');
    await tap(tester, 'Cibo');
    await tester.tap(find.byTooltip('Apri Casa'));
    await tester.pumpAndSettle();
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/categories_multi_phone_dark.png'),
    );
  });

  Future<void> search(WidgetTester tester, String text) async {
    await tester.tap(find.byTooltip('Cerca movimenti'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  testWidgets('the search, with results of every day', (tester) async {
    await pump(tester, _all(), all: true);
    await search(tester, 'alimentari uno');
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_search_phone_dark.png'),
    );
  });

  testWidgets('the search, nothing found', (tester) async {
    await pump(tester, _all(), all: true);
    await search(tester, 'zzz');
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_search_empty_phone_dark.png'),
    );
  });

  /// Three expenses chosen in Da classificare.
  Future<void> choose(WidgetTester tester) async {
    await tap(tester, 'Seleziona');
    await tap(tester, 'Alimentari Uno');
    await tap(tester, 'Negozio Online');
    await tap(tester, 'Distributore Nord');
  }

  testWidgets('the selection: three chosen, the plan off', (tester) async {
    await pump(tester, _inbox());
    await choose(tester);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_selection_phone_dark.png'),
    );
  });

  /// Cibo › Alimentari and "Con tutti" in "Classifica 3 movimenti".
  Future<void> fill(WidgetTester tester) async {
    await tap(tester, 'Scegli una categoria');
    await tap(tester, 'Cibo');
    await tap(tester, 'Alimentari');
    await tap(tester, 'Con tutti');
  }

  testWidgets('Classifica 3 movimenti: Spesa, Con tutti', (tester) async {
    await pump(tester, _inbox());
    await choose(tester);
    await tap(tester, 'Classifica 3 movimenti');
    await fill(tester);
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/classify_bulk_sheet_phone_dark.png'),
    );
  });

  testWidgets('the double pane during the selection', (tester) async {
    await pump(tester, _inbox(), window: _expanded);
    await choose(tester);
    await fill(tester);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_expanded_selection_dark.png'),
    );
  });
}
