import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/selection_bar.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/summary/expense_total.dart';
import 'package:homemade/features/finance/transactions/bulk_classify.dart';
import 'package:homemade/features/finance/transactions/search_field.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The device time of the tests: a Saturday of December.
final _now = DateTime(2031, 12, 6, 9, 40);

const _gifts = 'category-gifts';
const _tagHoliday = 'tag-holiday';

/// Invented finances of Anna and Bruno: three movements to classify (two
/// out, one in), a plan to classify, and in "Tutti" of December a shared
/// expense, a personal one, one for Bruno, one paid by Bruno for both, an
/// income and a return.
FakeFinanceRemote _finances() {
  final remote = FakeFinanceRemote(unclassified: 4)
    ..categories = [
      ...someCategories(),
      categoryOf(_gifts, 'Regali', parent: foodId),
    ]
    ..tags = [tagOf(_tagHoliday, 'Vacanze')];
  var minute = 0;
  void add(
    String id,
    int cents,
    String date,
    String counterparty, {
    String? kind,
    String? categoryId,
    String? description,
    Map<String, int>? shares,
    String paidBy = annaId,
    bool excluded = false,
  }) {
    final transaction = transactionOf(
      id,
      cents: cents,
      date: date,
      counterparty: counterparty,
      description: description,
      paidBy: paidBy,
      accountId: paidBy == annaId ? bankId : null,
      minute: minute++,
    );
    remote.addMovement(transaction, kind: kind, categoryId: categoryId);
    final line = 'line-$id';
    if (excluded) {
      remote.lines[line] = remote.lines[line]!.copyWith(
        excludedFromBudget: true,
      );
    }
    if (shares != null) {
      remote.shares
        ..removeWhere((share) => share.lineId == line)
        ..addAll([
          for (final MapEntry(:key, :value) in shares.entries)
            shareOf(line, key, value),
        ]);
    }
  }

  add('t1', -8240, '2031-12-06', 'Alimentari Uno');
  add('t2', -2399, '2031-12-05', 'Negozio Online');
  add('t3', 4500, '2031-12-05', 'Bonifico di prova');
  add(
    'a1',
    -6000,
    '2031-12-04',
    'Caffè del Corso',
    kind: 'expense',
    categoryId: groceryId,
    description: 'POS CAFFETTERIA 1234',
    shares: {annaId: -3000, brunoId: -3000},
  );
  add(
    'a2',
    -1250,
    '2031-12-03',
    'Edicola Sud',
    kind: 'expense',
    categoryId: _gifts,
  );
  add(
    'a3',
    -1800,
    '2031-12-03',
    'Libreria del Ponte',
    kind: 'expense',
    categoryId: _gifts,
    shares: {brunoId: -1800},
  );
  add(
    'a4',
    -9600,
    '2031-12-02',
    'Acqua e Luce',
    kind: 'expense',
    categoryId: groceryId,
    paidBy: brunoId,
    description: 'SEGRETO DI BRUNO',
    shares: {annaId: -4800, brunoId: -4800},
  );
  add(
    'a5',
    245000,
    '2031-12-01',
    'Stipendio di prova',
    kind: 'income',
    categoryId: salaryId,
  );
  add(
    'a6',
    1000,
    '2031-12-01',
    'Reso Alimentari Uno',
    kind: 'expense',
    categoryId: groceryId,
    shares: {annaId: 500, brunoId: 500},
  );
  add(
    'a7',
    -2000,
    '2031-12-01',
    'Fuori bilancio',
    kind: 'expense',
    categoryId: groceryId,
    excluded: true,
  );
  remote
    ..lineTags.add(const CachedLineTag(lineId: 'line-a2', tagId: _tagHoliday))
    ..plans = [
      planOf(
        'p1',
        merchant: 'Abbigliamento Esempio',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-11-18',
      ),
    ];
  return remote;
}

Future<FinanceSnapshot> _snapshot(FakeFinanceRemote remote) async {
  final cache = FinanceCache(FinanceDatabase(NativeDatabase.memory()));
  addTearDown(cache.close);
  await cache.update(remote, _now);
  return (await cache.read())!;
}

List<String> _titles(Iterable<TransactionItem> items) => [
  for (final item in items) item.title,
];

List<String> _rows(WidgetTester tester) => [
  for (final row in tester.widgetList<TransactionRow>(
    find.byType(TransactionRow),
  ))
    row.title,
];

/// The rows D1 shows, built or not.
List<String> _shown(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(TransactionsList)),
  );
  return _titles(
    shownItems(
          container.read(financeControllerProvider),
          container.read(transactionsViewControllerProvider),
        ) ??
        const [],
  );
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('filters of D2', () {
    late FinanceSnapshot snapshot;
    late List<TransactionItem> all;

    setUp(() async {
      snapshot = await _snapshot(_finances());
      all = allItems(snapshot);
    });

    List<String> by(LineFilters filters) => _titles([
      for (final item in all)
        if (lineFiltersMatch(filters, item, snapshot)) item,
    ]);

    test('Personali + Condivise are the lines with an own share, apart', () {
      // The lines to classify of Anna are hers alone too.
      expect(
        by(const LineFilters(split: {SplitFilter.personal})),
        unorderedEquals([
          'Alimentari Uno',
          'Bonifico di prova',
          'Negozio Online',
          'Edicola Sud',
          'Stipendio di prova',
          'Fuori bilancio',
        ]),
      );
      expect(by(const LineFilters(split: {SplitFilter.shared})), [
        'Caffè del Corso',
        'Acqua e Luce',
        'Reso Alimentari Uno',
      ]);
      expect(by(const LineFilters(split: {SplitFilter.forOthers})), [
        'Libreria del Ponte',
      ]);
    });

    test('from the Summary: shared expenses in the budget', () {
      expect(by(LineFilters.fromSummary(SplitFilter.shared)), [
        'Caffè del Corso',
        'Acqua e Luce',
        'Reso Alimentari Uno',
      ]);
    });

    test('paid by, shared with, kind, category by its macro, tag', () {
      expect(by(const LineFilters(paidBy: {brunoId})), ['Acqua e Luce']);
      expect(by(const LineFilters(sharedWith: {brunoId})), [
        'Caffè del Corso',
        'Libreria del Ponte',
        'Acqua e Luce',
        'Reso Alimentari Uno',
      ]);
      expect(by(const LineFilters(kinds: {'income'})), ['Stipendio di prova']);
      expect(
        by(const LineFilters(categoryIds: {_gifts})),
        unorderedEquals(['Edicola Sud', 'Libreria del Ponte']),
      );
      // The macro stands for its subcategories.
      expect(
        by(const LineFilters(categoryIds: {foodId})),
        isNot(contains('Stipendio di prova')),
      );
      expect(by(const LineFilters(tagIds: {_tagHoliday})), ['Edicola Sud']);
    });

    test('out of the budget only with its switch; plans only without '
        'filters', () {
      expect(
        by(const LineFilters(withExcluded: false)),
        isNot(contains('Fuori bilancio')),
      );
      expect(by(const LineFilters()), contains('Abbigliamento Esempio'));
      expect(
        by(const LineFilters(kinds: {'expense'})),
        isNot(contains('Abbigliamento Esempio')),
      );
    });

    test('the number of the chip counts every value chosen', () {
      expect(LineFilters.fromSummary(SplitFilter.shared).count, 2);
      expect(
        const LineFilters(
          kinds: {'expense', 'income'},
          tagIds: {_tagHoliday},
          only730: true,
        ).count,
        4,
      );
    });

    test('a macro takes its subcategories; the last sister becomes the '
        'macro', () {
      final categories = snapshot.categories;
      var chosen = toggleCategory(const {}, groceryId, categories);
      expect(chosen, {groceryId});
      chosen = toggleCategory(chosen, _gifts, categories);
      expect(chosen, {foodId});
      chosen = toggleCategory(chosen, _gifts, categories);
      expect(chosen, {groceryId});
      expect(toggleCategory({groceryId}, foodId, categories), {foodId});
      expect(toggleCategory({foodId}, foodId, categories), isEmpty);
    });
  });

  group('search', () {
    test('an amount: whole euros, or the exact cents', () {
      expect(searchedAmount('82'), (cents: 8200, whole: true));
      expect(searchedAmount('82,4'), (cents: 8240, whole: false));
      expect(searchedAmount('82,40'), (cents: 8240, whole: false));
      expect(searchedAmount('Mercato'), isNull);
    });

    test('text without case or accents, the own descriptions only, the '
        'amount', () async {
      final snapshot = await _snapshot(_finances());
      final items = [...inboxItems(snapshot), ...allItems(snapshot)];
      List<String> found(String query) => _titles([
        for (final item in items)
          if (matchesSearch(item, snapshot, query)) item,
      ]);
      expect(found('CAFFE'), ['Caffè del Corso']);
      expect(found('caffetteria'), ['Caffè del Corso']);
      // The bank description of another member's transaction is not
      // searched.
      expect(found('segreto'), isEmpty);
      // The category and its macro.
      expect(
        found('regali'),
        unorderedEquals(['Edicola Sud', 'Libreria del Ponte']),
      );
      expect(found('vacanze'), ['Edicola Sud']);
      // In both views.
      expect(found('82'), ['Alimentari Uno', 'Alimentari Uno']);
      expect(found('82,4'), ['Alimentari Uno', 'Alimentari Uno']);
      expect(found('82,41'), isEmpty);
      expect(found('10'), ['Reso Alimentari Uno']);
      expect(found('abbigliamento'), [
        'Abbigliamento Esempio',
        'Abbigliamento Esempio',
      ]);
    });
  });

  group('total row', () {
    test('the own shares of the expenses in the budget; a return lowers '
        'it', () async {
      final snapshot = await _snapshot(_finances());
      final total = expenseTotal(
        snapshot.lines,
        snapshot.shares,
        memberId: annaId,
        startDate: snapshot.memberStartDate,
      );
      // 30,00 + 12,50 + 48,00 − 5,00; not the income, not the line for
      // Bruno, not the one out of the budget, not the ones to classify.
      // Whole: 60,00 + 12,50 + 96,00 − 10,00.
      expect(
        total,
        const ExpenseTotal(cents: 8550, wholeCents: 15850, count: 4),
      );
    });

    test('nothing before the start date', () {
      final line = lineOf(
        'old',
        transactionId: 'old',
        cents: -1000,
        date: '2031-02-01',
        kind: 'expense',
      );
      expect(
        expenseTotal(
          [line],
          {
            'old': [shareOf('old', annaId, -1000)],
          },
          memberId: annaId,
          startDate: startDate,
        ),
        const ExpenseTotal(cents: 0, wholeCents: 0, count: 0),
      );
    });
  });

  group('outcome of Classifica N movimenti', () {
    test('saved, refused by one reason or by more', () {
      expect(
        bulkMessages(const BulkOutcome(answered: true, saved: {'a', 'b'}), 2),
        ['2 movimenti classificati'],
      );
      expect(
        bulkMessages(
          const BulkOutcome(
            answered: true,
            saved: {'a'},
            refused: {'b': 'conflict', 'c': 'conflict'},
          ),
          3,
        ),
        ['1 movimento classificato', '2 non classificati: modificati altrove'],
      );
      expect(
        bulkMessages(
          const BulkOutcome(
            answered: true,
            refused: {'b': 'category_archived'},
          ),
          1,
        ),
        ['1 non classificato: «la categoria è stata archiviata»'],
      );
      expect(
        bulkMessages(
          const BulkOutcome(
            answered: true,
            refused: {'b': 'category_archived', 'c': 'conflict'},
          ),
          2,
        ),
        ['2 non classificati'],
      );
      expect(bulkMessages(const BulkOutcome(answered: false), 12), [
        '12 movimenti da inviare',
      ]);
    });
  });

  group('on a phone', () {
    usePhoneWindow();

    testWidgets('from the Summary: Tutti with the own incomes', (tester) async {
      // The income of Bruno, that he shows, is not an own one.
      final finance = _finances()
        ..addMovement(
          transactionOf(
            'b1',
            cents: 99000,
            date: '2031-12-02',
            counterparty: 'Stipendio di Bruno',
            paidBy: brunoId,
          ),
          kind: 'income',
          categoryId: salaryId,
        )
        ..shares.removeWhere((share) => share.lineId == 'line-b1')
        ..shares.add(shareOf('line-b1', brunoId, 99000));
      final router = await pumpApp(
        tester,
        location: '$transactionsPath?view=all&kind=income',
        now: _now,
        finance: finance,
      );
      await tester.pumpAndSettle();
      expect(router.location, transactionsPath);
      expect(_shown(tester), ['Stipendio di prova']);
    });

    testWidgets('from the Summary: Tutti with Spesa and Condivise, the '
        'chips and the total row', (tester) async {
      final router = await pumpApp(
        tester,
        location: '$transactionsPath?view=all&split=shared',
        now: _now,
        finance: _finances(),
      );
      await tester.pumpAndSettle();
      expect(router.location, transactionsPath);
      expect(find.text('Filtri · 2'), findsOneWidget);
      expect(find.text('Spesa'), findsOneWidget);
      expect(find.text('Condivise'), findsOneWidget);
      expect(_shown(tester), [
        'Caffè del Corso',
        'Acqua e Luce',
        'Reso Alimentari Uno',
      ]);
      expect(
        find.text(
          'Totale ${const Money(14600).format()} · '
          'Tua quota ${const Money(7300).format()}',
        ),
        findsOneWidget,
      );
      expect(find.text('3 movimenti'), findsOneWidget);

      // The "✕" of a chip takes it away.
      await tester.tap(find.byTooltip('Togli Condivise'));
      await tester.pumpAndSettle();
      expect(find.text('Filtri · 1'), findsOneWidget);
      expect(_shown(tester), contains('Edicola Sud'));
      // Not only shared lines: the own share alone.
      expect(
        find.text('Tua quota: ${const Money(8550).format()}'),
        findsOneWidget,
      );
    });

    testWidgets('D2: the number of "Mostra" follows every choice', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await _tap(tester, 'Tutti');
      await _tap(tester, 'Filtri');
      expect(find.text('Ripartizione'), findsOneWidget);
      expect(find.text('Conguaglio'), findsOneWidget);
      expect(find.text('Mostra 10 movimenti'), findsOneWidget);
      await _tap(tester, 'Entrata');
      expect(find.text('Mostra 1 movimento'), findsOneWidget);
      await _tap(tester, 'Mostra 1 movimento');
      expect(_rows(tester), ['Stipendio di prova']);
      expect(find.text('Filtri · 1'), findsOneWidget);
      // Without Spesa alone there is no total row.
      expect(find.textContaining('Tua quota:'), findsNothing);
    });

    testWidgets('D2 with one member: no sharing, no Conguaglio', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances()..members = [member(annaId, 'Anna')],
      );
      await _tap(tester, 'Tutti');
      await _tap(tester, 'Filtri');
      expect(find.text('Ripartizione'), findsNothing);
      expect(find.text('Pagato da'), findsNothing);
      expect(find.text('Conguaglio'), findsNothing);
      await _tap(tester, 'Spesa');
      await tester.tap(find.textContaining('Mostra').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Totale:'), findsOneWidget);
    });

    testWidgets('the search: after a pause, every day, and nothing found', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await _tap(tester, 'Tutti');
      await tester.tap(find.byTooltip('Cerca movimenti'));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionsSearchField), findsOneWidget);
      // The field takes the focus at once, with the keyboard.
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.enterText(find.byType(TextField), 'alimentari uno');
      await tester.pump(const Duration(milliseconds: 100));
      // Not yet: 250 ms after the last key.
      expect(_shown(tester), hasLength(10));
      await tester.pump(TransactionsSearchField.delay);
      await tester.pumpAndSettle();
      expect(_shown(tester), ['Alimentari Uno', 'Reso Alimentari Uno']);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(TransactionsSearchField.delay);
      await tester.pumpAndSettle();
      expect(find.text('Nessun movimento trovato per «zzz»'), findsOneWidget);

      // Back closes the search.
      await tester.tap(find.byTooltip('Chiudi la ricerca'));
      await tester.pumpAndSettle();
      expect(find.text('Movimenti'), findsWidgets);
      expect(find.byType(TransactionsSearchField), findsNothing);
    });

    testWidgets('the selection: long press, the plan off, expenses and '
        'incomes not together, back ends it', (tester) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
        // Every row is built.
        window: const Size(412, 1400),
      );
      await tester.longPress(find.text('Alimentari Uno'));
      await tester.pumpAndSettle();
      expect(find.text(SelectionBar.title(1)), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Classifica 1 movimento'), findsOneWidget);
      final plan = tester.widget<TransactionRow>(
        find.widgetWithText(TransactionRow, 'Abbigliamento Esempio'),
      );
      expect(plan.check, RowCheck.disabled);

      await _tap(tester, 'Bonifico di prova');
      expect(find.text(SelectionBar.title(2)), findsOneWidget);
      expect(find.text('Seleziona solo uscite o solo entrate'), findsOneWidget);
      final button = find.widgetWithText(
        FilledButton,
        'Classifica 2 movimenti',
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNull);

      await tester.tap(
        find.descendant(
          of: find.byType(SelectionBar),
          matching: find.text('Tutti'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(SelectionBar.title(3)), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionBar), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('Classifica 2 movimenti: one call, no "Annulla", the rows '
        'leave and the badge goes down', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Seleziona');
      await _tap(tester, 'Alimentari Uno');
      await _tap(tester, 'Negozio Online');
      await _tap(tester, 'Classifica 2 movimenti');
      expect(
        find.text(
          '2 uscite · ${const Money(-10639).format(sign: MoneySign.always)}',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Scegli una categoria');
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Alimentari');
      await _tap(tester, 'Con tutti');
      expect(find.textContaining('oggi 50/50 con Bruno'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Classifica 2 movimenti').last,
      );
      await tester.pumpAndSettle();

      expect(server.calls, hasLength(1));
      expect(server.calls.single, hasLength(2));
      expect(server.calls.single.first['shares'], {
        'mode': 'household_default',
      });
      expect(find.text('2 movimenti classificati'), findsOneWidget);
      expect(find.text('Annulla'), findsNothing);
      expect(find.byType(SelectionBar), findsNothing);
      expect(_rows(tester), ['Bonifico di prova', 'Abbigliamento Esempio']);
      expect(find.text('2'), findsWidgets);
    });

    testWidgets('a movement the server left out of the budget stays out', (
      tester,
    ) async {
      final finance = _finances();
      final line = finance.lines.values.firstWhere(
        (line) => line.counterparty == 'Alimentari Uno',
      );
      finance.lines[line.id] = line.copyWith(excludedFromBudget: true);
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Seleziona');
      await _tap(tester, 'Alimentari Uno');
      await _tap(tester, 'Negozio Online');
      await _tap(tester, 'Classifica 2 movimenti');
      await _tap(tester, 'Scegli una categoria');
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Alimentari');
      await tester.tap(
        find.widgetWithText(FilledButton, 'Classifica 2 movimenti').last,
      );
      await tester.pumpAndSettle();

      expect(
        {
          for (final op in server.calls.single)
            op['line_id']: op['excluded_from_budget'],
        },
        {
          for (final op in server.calls.single)
            op['line_id']: op['line_id'] == line.id,
        },
      );
    });

    testWidgets('a conflict: the row stays chosen, out of the queue, with '
        '"modificati altrove"', (tester) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..scripted.add([
          const OpResult(status: 'ok', version: 2),
          const OpResult(status: 'conflict', version: 3),
        ]);
      final router = await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Seleziona');
      await _tap(tester, 'Alimentari Uno');
      await _tap(tester, 'Negozio Online');
      await _tap(tester, 'Classifica 2 movimenti');
      await tester.tap(find.text('Risparmio').last);
      await tester.pumpAndSettle();
      expect(find.text('Categoria'), findsNothing);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Classifica 2 movimenti').last,
      );
      await tester.pumpAndSettle();

      expect(server.calls.single.last['kind'], 'saving');
      expect(find.text('1 movimento classificato'), findsOneWidget);
      // The second snackbar comes after the first.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.text('1 non classificato: modificati altrove'),
        findsOneWidget,
      );
      expect(find.text(SelectionBar.title(1)), findsOneWidget);
      // The second line sent met the conflict.
      final refused = server.calls.single.last['line_id'] == 'line-t1'
          ? 'Alimentari Uno'
          : 'Negozio Online';
      final row = tester.widget<TransactionRow>(
        find.widgetWithText(TransactionRow, refused),
      );
      expect(row.check, RowCheck.on);
      expect(find.text('Non salvato'), findsNothing);
      expect(find.text('1 modifica non salvata'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TransactionsList)),
      );
      expect(container.read(financeControllerProvider).ops, hasLength(1));
      expect(router.location, transactionsPath);
    });

    testWidgets('without network: "Da inviare", the selection ends', (
      tester,
    ) async {
      final finance = _finances();
      final server = FakeClassificationRemote(finance)
        ..error = const SocketException('offline');
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: finance,
        classification: server,
      );
      await _tap(tester, 'Seleziona');
      await _tap(tester, 'Alimentari Uno');
      await _tap(tester, 'Negozio Online');
      await _tap(tester, 'Classifica 2 movimenti');
      await tester.tap(find.text('Risparmio').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Classifica 2 movimenti').last,
      );
      await tester.pumpAndSettle();
      expect(find.text('2 movimenti da inviare'), findsOneWidget);
      expect(find.byType(SelectionBar), findsNothing);
      expect(_rows(tester), ['Bonifico di prova', 'Abbigliamento Esempio']);
      await _tap(tester, 'Tutti');
      expect(find.text('Da inviare'), findsNWidgets(2));
    });
  });

  group('on an expanded window', () {
    testWidgets('the selection puts "Classifica N movimenti" in the pane on '
        'the right, and it stays when the window changes class', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _finances(),
      );
      await _tap(tester, 'Seleziona');
      expect(find.byType(BulkClassifyPane), findsOneWidget);
      expect(
        find.text('Scegli i movimenti da classificare insieme.'),
        findsOneWidget,
      );
      await _tap(tester, 'Alimentari Uno');
      expect(find.byType(BulkClassifyForm), findsOneWidget);
      expect(find.text('Classifica 1 movimento'), findsWidgets);
      // No bar at the bottom on the expanded window.
      expect(find.byType(SelectionActionBar), findsNothing);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.text(SelectionBar.title(1)), findsOneWidget);
      expect(find.byType(SelectionActionBar), findsOneWidget);
    });
  });
}
