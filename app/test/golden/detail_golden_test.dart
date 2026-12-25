@Tags(['golden'])
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone, a phone tall enough for two lines, and an
/// expanded tablet in landscape.
const _phone = Size(390, 844);
const _tallPhone = Size(390, 1160);
const _expanded = Size(1280, 800);

/// An invented Friday: the movements are of the week before.
final _now = DateTime(2026, 11, 20, 9, 40);
const _start = '2026-10-01';
const _date = '2026-11-06';

/// Invented categories of the initial list.
List<CachedCategory> _categories() => [
  categoryOf('home', 'Casa'),
  categoryOf('cleaning', 'Pulizia e detersivi', parent: 'home', position: 1),
  categoryOf('power', 'Luce', parent: 'home', position: 2),
  categoryOf('food', 'Cibo', position: 1),
  categoryOf('grocery', 'Spesa', parent: 'food'),
  categoryOf('restaurants', 'Ristoranti', parent: 'food', position: 1),
  categoryOf('delivery', 'Delivery', parent: 'food', position: 2),
  categoryOf('transport', 'Trasporti', position: 2),
  categoryOf('fuel', 'Carburante', parent: 'transport'),
  categoryOf('health', 'Salute', position: 3),
  categoryOf('medicines', 'Farmaci', parent: 'health'),
  categoryOf('person', 'Persona', position: 4),
  categoryOf('pets', 'Animali', position: 5),
  categoryOf('salary', 'Stipendio', kind: 'income'),
];

FakeFinanceRemote _remote({
  List<CachedMember>? members,
  int unclassified = 0,
}) => FakeFinanceRemote(
  unclassified: unclassified,
  members:
      members ??
      [
        member(annaId, 'Anna', start: _start),
        member(brunoId, 'Bruno', start: _start),
      ],
  categories: _categories(),
)..householdStartDate = _start;

/// Alimentari Uno, −82,40 € on Banca Uno, to classify.
void _market(FakeFinanceRemote remote, {String id = 'tm', int minute = 50}) =>
    remote.addMovement(
      transactionOf(
        id,
        cents: -8240,
        date: _date,
        counterparty: 'Alimentari Uno',
        description: 'PAGAMENTO POS ALIMENTARI UNO',
        bookingDate: '2026-11-09',
        minute: minute,
      ),
    );

/// Thirteen movements to classify, newest first; Alimentari Uno the
/// [market]th.
FakeFinanceRemote _inbox({int market = 4}) {
  final remote = _remote(unclassified: 13);
  final day = DateTime(2026, 11, 6);
  for (var i = 1; i <= 13; i++) {
    if (i == market) {
      _market(remote, minute: 100 - i);
      continue;
    }
    final date = day.add(Duration(days: market - i));
    remote.addMovement(
      transactionOf(
        'i$i',
        cents: -1000 - i * 137,
        date:
            '${date.year}-${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}',
        counterparty: 'Negozio di prova $i',
        minute: 100 - i,
      ),
    );
  }
  return remote;
}

/// A line of [transaction] already classified, with [shares] by member.
void _line(
  FakeFinanceRemote remote,
  String id, {
  required String transaction,
  required int cents,
  required String category,
  required Map<String, int> shares,
  String paidBy = annaId,
  String counterparty = 'Alimentari Uno',
  int position = 1,
  String date = _date,
  int minute = 0,
}) {
  remote.lines[id] = lineOf(
    id,
    transactionId: transaction,
    cents: cents,
    date: date,
    kind: 'expense',
    categoryId: category,
    counterparty: counterparty,
    paidBy: paidBy,
    position: position,
    minute: minute,
  );
  remote.shares.addAll([
    for (final MapEntry(:key, :value) in shares.entries)
      shareOf(id, key, value),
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

/// Detail (E1) and its sheets (E2, E3, E5), in Teal dark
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
    FakeClassificationRemote? classification,
  }) async {
    _window(tester, window);
    await pumpApp(
      tester,
      location: location,
      now: _now,
      finance: finance,
      classification: classification,
    );
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> chooseGrocery(WidgetTester tester) async {
    await tapText(tester, 'Categoria');
    await tapText(tester, 'Cibo');
    await tapText(tester, 'Spesa');
  }

  Finder screen() => find.byType(MaterialApp);

  testWidgets('owner, to classify, from Da classificare', (tester) async {
    final finance = _inbox();
    await pump(tester, finance, transactionsPath);
    // The third one: after "Classifica" the fourth becomes "3 di 12".
    await tapText(tester, 'Negozio di prova 3');
    await chooseGrocery(tester);
    await tapText(tester, 'Classifica');
    await chooseGrocery(tester);
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_inbox_phone_dark.png'),
    );
  });

  testWidgets('owner, classified, two lines', (tester) async {
    final finance = _remote();
    finance.transactions['tm'] = transactionOf(
      'tm',
      cents: -8240,
      date: _date,
      counterparty: 'Alimentari Uno',
      description: 'PAGAMENTO POS ALIMENTARI UNO',
      bookingDate: '2026-11-09',
    );
    _line(
      finance,
      'l1',
      transaction: 'tm',
      cents: -6240,
      category: 'grocery',
      shares: {annaId: -3120, brunoId: -3120},
    );
    _line(
      finance,
      'l2',
      transaction: 'tm',
      cents: -2000,
      category: 'cleaning',
      shares: {annaId: -2000},
      position: 2,
    );
    await pump(tester, finance, '$transactionsPath/tm', window: _tallPhone);
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_two_lines_phone_dark.png'),
    );
  });

  testWidgets('only involved, paid by Bruno', (tester) async {
    final finance = _remote();
    _line(
      finance,
      'lb',
      transaction: 'tb',
      cents: -4800,
      category: 'grocery',
      counterparty: 'Spesa Esempio',
      paidBy: brunoId,
      shares: {brunoId: -2400, annaId: -2400},
    );
    await pump(tester, finance, '$transactionsPath/tb');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_involved_phone_dark.png'),
    );
  });

  testWidgets('a change refused: "Non salvato"', (tester) async {
    final finance = _remote()
      ..addMovement(
        transactionOf(
          'tm',
          cents: -8240,
          date: _date,
          counterparty: 'Alimentari Uno',
        ),
        kind: 'expense',
        categoryId: 'grocery',
      );
    final classification = FakeClassificationRemote(finance)
      ..scripted.add([
        const OpResult(status: 'error', error: 'category_archived', version: 1),
      ]);
    await pump(
      tester,
      finance,
      '$transactionsPath/tm',
      classification: classification,
    );
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_rejected_phone_dark.png'),
    );
  });

  testWidgets('E2 on a shared line', (tester) async {
    final finance = _remote();
    var minute = 0;
    for (final category in ['medicines', 'power', 'fuel', 'restaurants']) {
      _line(
        finance,
        'r$category',
        transaction: 'r$category',
        cents: -1000,
        category: category,
        counterparty: 'Prova',
        shares: {annaId: -1000},
        date: '2026-11-02',
        minute: minute++,
      );
    }
    finance.transactions['tm'] = transactionOf(
      'tm',
      cents: -8240,
      date: _date,
      counterparty: 'Alimentari Uno',
    );
    _line(
      finance,
      'l1',
      transaction: 'tm',
      cents: -6240,
      category: 'grocery',
      shares: {annaId: -3120, brunoId: -3120},
      minute: 40,
    );
    _line(
      finance,
      'l2',
      transaction: 'tm',
      cents: -2000,
      category: 'cleaning',
      shares: {annaId: -2000},
      position: 2,
      minute: -1,
    );
    for (final id in ['rmedicines', 'rpower', 'rfuel', 'rrestaurants']) {
      finance.transactions[id] = transactionOf(
        id,
        cents: -1000,
        date: '2026-11-02',
        counterparty: 'Prova',
      );
    }
    await pump(tester, finance, '$transactionsPath/tm', window: _tallPhone);
    _window(tester, _phone);
    await tester.pumpAndSettle();
    // Cibo opens by itself: its Spesa is the category of the line.
    await tester.tap(find.text('Categoria').first);
    await tester.pumpAndSettle();
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/category_shared_phone_dark.png'),
    );
  });

  /// An expense of 120,00 € shared with Bruno, and Marta in the address
  /// book; with [advance] it is an advance of 80,00 € for her, with a
  /// refund of 20,00 €.
  FakeFinanceRemote pizzeria({bool advance = false, String payer = annaId}) {
    final finance = _remote();
    final cents = advance ? -8000 : -12000;
    if (payer == annaId) {
      finance.transactions['tp'] = transactionOf(
        'tp',
        cents: cents,
        date: _date,
        counterparty: 'Pizzeria di prova',
      );
    }
    _line(
      finance,
      'lp',
      transaction: 'tp',
      cents: cents,
      category: 'restaurants',
      counterparty: 'Pizzeria di prova',
      paidBy: payer,
      shares: {annaId: cents ~/ 2, brunoId: cents ~/ 2},
    );
    finance.contacts.add(
      const CachedContact(id: 'marta', name: 'Marta', archived: false),
    );
    if (!advance) return finance;
    finance.lines['lp'] = finance.lines['lp']!.copyWith(
      kind: const Value('advance'),
    );
    finance.advances.add(
      const CachedAdvance(
        id: 'ap',
        lineId: 'lp',
        contactId: 'marta',
        contactName: 'Marta',
        expectedCents: 8000,
        writtenOff: false,
        version: 1,
      ),
    );
    finance
      ..addMovement(
        transactionOf(
          'tr',
          cents: 2000,
          date: '2026-11-12',
          counterparty: 'Marta Esempio',
        ),
        kind: 'refund',
      )
      ..repayments.add(
        const CachedRepayment(
          advanceId: 'ap',
          lineId: 'line-tr',
          amountCents: 2000,
        ),
      );
    return finance;
  }

  testWidgets('E4, a part of the line', (tester) async {
    await pump(tester, pizzeria(), '$transactionsPath/tp');
    await tester.ensureVisible(find.text('Rimborsabile da terzi'));
    await tapText(tester, 'Rimborsabile da terzi');
    await tapText(tester, 'Persona');
    await tapText(tester, 'Marta');
    await tapText(tester, 'Importo atteso');
    for (final digit in ['8', '0']) {
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text(digit),
            )
            .last,
      );
      await tester.pump();
    }
    await tapText(tester, 'Fatto');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/advance_owner_phone_dark.png'),
    );
  });

  testWidgets('E4, who is only involved', (tester) async {
    await pump(tester, pizzeria(payer: brunoId), '$transactionsPath/tp');
    await tester.ensureVisible(find.text('Rimborsabile da terzi'));
    await tapText(tester, 'Rimborsabile da terzi');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/advance_involved_phone_dark.png'),
    );
  });

  testWidgets('E1 of an advance with a refund', (tester) async {
    await pump(tester, pizzeria(advance: true), '$transactionsPath/tp');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_advance_phone_dark.png'),
    );
  });

  testWidgets('E5, "Rimborso": the line is split', (tester) async {
    final finance = pizzeria(advance: true)
      ..addMovement(
        transactionOf(
          'ti',
          cents: 7500,
          date: '2026-11-15',
          counterparty: 'Marta Esempio',
        ),
      );
    await pump(tester, finance, '$transactionsPath/ti');
    await tapText(tester, 'Tipo');
    await tapText(tester, 'Rimborso');
    await tapText(tester, 'Marta · Pizzeria di prova');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/refund_split_phone_dark.png'),
    );
  });

  testWidgets('a manual movement, with the button to delete it', (
    tester,
  ) async {
    final finance = _remote();
    finance.transactions['tm'] = transactionOf(
      'tm',
      cents: -6240,
      date: _date,
      counterparty: 'Alimentari Uno',
      accountId: null,
      source: 'manual',
    );
    _line(
      finance,
      'l1',
      transaction: 'tm',
      cents: -6240,
      category: 'grocery',
      shares: {annaId: -3120, brunoId: -3120},
    );
    await pump(tester, finance, '$transactionsPath/tm');
    await tester.drag(find.byType(ListView).last, const Offset(0, -800));
    await tester.pumpAndSettle();
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/detail_manual_phone_dark.png'),
    );
  });

  /// E3 on Cibo › Spesa, 62,40 € shared with Bruno.
  Future<void> openSplit(WidgetTester tester, FakeFinanceRemote finance) async {
    finance.transactions['tm'] = transactionOf(
      'tm',
      cents: -6240,
      date: _date,
      counterparty: 'Alimentari Uno',
    );
    _line(
      finance,
      'l1',
      transaction: 'tm',
      cents: -6240,
      category: 'grocery',
      shares: {annaId: -3120, brunoId: -3120},
    );
    await pump(tester, finance, '$transactionsPath/tm');
    await tapText(tester, 'Ripartizione');
  }

  testWidgets('E3, two members, the own share by hand', (tester) async {
    final finance = _remote();
    await openSplit(tester, finance);
    await tester.tap(find.bySemanticsLabel(RegExp('^Quota di Tu')));
    await tester.pumpAndSettle();
    for (final digit in ['4', '0']) {
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text(digit),
            )
            .last,
      );
      await tester.pump();
    }
    await tapText(tester, 'Fatto');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/split_manual_two_phone_dark.png'),
    );
  });

  testWidgets(
    'E3, three members: the last by hand, the others share the rest',
    (tester) async {
      final finance = _remote(
        members: [
          member(annaId, 'Anna', start: _start),
          member(brunoId, 'Bruno', start: _start),
          member(carlaId, 'Carla', start: _start),
        ],
      );
      await openSplit(tester, finance);
      await tester.tap(
        find.bySemanticsLabel('Includi Carla nella ripartizione'),
      );
      await tester.pumpAndSettle();
      for (final (name, digits) in [
        ('Tu', '20'),
        ('Bruno', '20'),
        ('Carla', '19,2'),
      ]) {
        await tester.tap(find.bySemanticsLabel(RegExp('^Quota di $name')));
        await tester.pumpAndSettle();
        for (final digit in digits.split('')) {
          await tester.tap(
            find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.text(digit),
                )
                .last,
          );
          await tester.pump();
        }
        await tapText(tester, 'Fatto');
      }
      await expectLater(
        screen(),
        matchesGoldenFile('goldens/split_rest_three_phone_dark.png'),
      );
    },
  );

  testWidgets('E3, Carla not yet in the household', (tester) async {
    final finance = _remote(
      members: [
        member(annaId, 'Anna', start: _start),
        member(brunoId, 'Bruno', start: _start),
        member(carlaId, 'Carla', start: '2026-11-17'),
      ],
    );
    await openSplit(tester, finance);
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/split_not_member_yet_phone_dark.png'),
    );
  });

  testWidgets('E5, an expense of the owner, two members', (tester) async {
    final finance = _remote()
      ..addMovement(
        transactionOf(
          'tm',
          cents: -8240,
          date: _date,
          counterparty: 'Alimentari Uno',
        ),
        kind: 'expense',
        categoryId: 'grocery',
      );
    await pump(tester, finance, '$transactionsPath/tm');
    await tapText(tester, 'Tipo');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/type_outgoing_phone_dark.png'),
    );
  });

  testWidgets('E5, an income of the owner', (tester) async {
    final finance = _remote()
      ..addMovement(
        transactionOf(
          'te',
          cents: 4500,
          date: '2026-11-20',
          counterparty: 'Bonifico di prova',
        ),
        kind: 'income',
        categoryId: 'salary',
      );
    await pump(tester, finance, '$transactionsPath/te');
    await tapText(tester, 'Tipo');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/type_incoming_phone_dark.png'),
    );
  });

  testWidgets('E5, only involved', (tester) async {
    final finance = _remote();
    _line(
      finance,
      'lb',
      transaction: 'tb',
      cents: -4800,
      category: 'grocery',
      counterparty: 'Spesa Esempio',
      paidBy: brunoId,
      shares: {brunoId: -2400, annaId: -2400},
    );
    await pump(tester, finance, '$transactionsPath/tb');
    await tapText(tester, 'Tipo');
    await expectLater(
      screen(),
      matchesGoldenFile('goldens/type_involved_phone_dark.png'),
    );
  });

  testWidgets('the double pane with the detail', (tester) async {
    final finance = _inbox(market: 1);
    await pump(tester, finance, transactionsPath, window: _expanded);
    await tapText(tester, 'Alimentari Uno');
    await chooseGrocery(tester);
    await expectLater(
      find.byType(FinanceShell),
      matchesGoldenFile('goldens/transactions_expanded_detail_dark.png'),
    );
  });
}
