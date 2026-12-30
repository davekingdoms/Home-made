import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/settings/categories_screen.dart';
import 'package:homemade/features/settings/manage_parts.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 12, 6, 9, 40);
const _categories = '/settings/finance/categories';
const _tags = '/settings/finance/tags';

/// Cibo and Varie with their subcategories, a personal one of Anna, two
/// incomes; the tags of the household and of Anna.
FakeFinanceRemote _finances() => FakeFinanceRemote()
  ..categories = [
    categoryOf(foodId, 'Cibo', position: 1),
    categoryOf(groceryId, 'Alimentari', parent: foodId, position: 1),
    categoryOf('out', 'Ristoranti', parent: foodId, position: 2),
    categoryOf('mine', 'Merende', parent: foodId, owner: annaId, position: 3),
    categoryOf('misc', 'Varie', position: 2),
    categoryOf('any', 'Varie', parent: 'misc', position: 1),
    categoryOf(
      'cash',
      'Differenza di cassa',
      parent: 'misc',
      system: 'cash_difference',
      position: 2,
    ),
    categoryOf(salaryId, 'Stipendio', kind: 'income', position: 1),
    categoryOf('gifts', 'Regali ricevuti', kind: 'income', position: 2),
    categoryOf('refunds', 'Rimborsi', kind: 'income', position: 3),
  ]
  ..tags = [
    tagOf('sea', 'Vacanza al mare'),
    tagOf('party', 'Festa'),
    tagOf('gym', 'Palestra', owner: annaId),
  ]
  ..addMovement(
    transactionOf(
      't1',
      cents: -2000,
      date: '2031-12-01',
      counterparty: 'Trattoria di prova',
    ),
    kind: 'expense',
    categoryId: 'out',
  )
  ..lineTags.addAll(const [CachedLineTag(lineId: 'line-t1', tagId: 'party')]);

Future<void> _tap(WidgetTester tester, String text) =>
    _press(tester, find.text(text).last);

Future<void> _press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late FakeClassificationRemote remote;

  Future<void> open(
    WidgetTester tester,
    String location,
    FakeFinanceRemote finance,
  ) async {
    remote = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: location,
      now: _now,
      finance: finance,
      classification: remote,
    );
    await tester.pumpAndSettle();
  }

  group('Categorie (I6)', () {
    testWidgets('the macros open, with the labels', (tester) async {
      await open(tester, _categories, _finances());
      expect(find.text('3 sottocategorie'), findsOneWidget);
      expect(find.text('Ristoranti'), findsNothing);
      await _tap(tester, 'Cibo');
      expect(find.text('Ristoranti'), findsOneWidget);
      expect(find.text('Personale'), findsOneWidget);
      expect(find.text('Archiviate'), findsNothing);
    });

    testWidgets('a new name', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Ristoranti');
      await _tap(tester, renameLabel);
      await tester.enterText(find.byType(TextField), 'Fuori casa');
      await _tap(tester, 'Salva');
      expect(find.text('Fuori casa'), findsOneWidget);
    });

    testWidgets('a name already used is refused', (tester) async {
      await open(tester, _categories, _finances());
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Ristoranti');
      await _tap(tester, renameLabel);
      await tester.enterText(find.byType(TextField), 'alimentari');
      await _tap(tester, 'Salva');
      expect(find.text(categoryNameTaken), findsOneWidget);
    });

    testWidgets('"Sposta": to another macro', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Ristoranti');
      await _tap(tester, 'Sposta');
      await _tap(tester, 'Varie');
      expect(
        finance.categories.firstWhere((one) => one.id == 'out').parentId,
        'misc',
      );
    });

    testWidgets('"Unisci in…": never into a system one', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Ristoranti');
      await _tap(tester, mergeIntoLabel);
      await _tap(tester, 'Varie');
      expect(find.text('Differenza di cassa'), findsNothing);
      await _tap(tester, 'Cibo');
      expect(find.text('Nuova categoria'), findsOneWidget);
      // Personal: not for a shared one.
      expect(find.text('Merende'), findsOneWidget);
      await _tap(tester, 'Alimentari');
      expect(finance.lines['line-t1']!.categoryId, 'out');
      await _tap(tester, 'Unisci');
      expect(finance.lines['line-t1']!.categoryId, groceryId);
      await tester.pumpAndSettle();
      expect(find.text('Cibo · unita a Alimentari'), findsOneWidget);
    });

    testWidgets('a macro is archived with its subcategories, and back', (
      tester,
    ) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _press(tester, find.byKey(const ValueKey('actions-$foodId')));
      expect(find.text(mergeIntoLabel), findsNothing);
      await _tap(tester, archiveLabel);
      expect(
        find.textContaining('anche le sue 3 sottocategorie'),
        findsOneWidget,
      );
      await _tap(tester, archiveLabel);
      expect(find.text('Archiviate'), findsOneWidget);
      expect(finance.categories.where((one) => one.archived), hasLength(4));
      await _press(tester, find.byKey(const ValueKey('category-$foodId')));
      await _tap(tester, restoreLabel);
      expect(find.text('Archiviate'), findsNothing);
    });

    testWidgets('the system one and its macro stay', (tester) async {
      await open(tester, _categories, _finances());
      await _press(tester, find.byKey(const ValueKey('actions-misc')));
      expect(find.text(holdsSystemNote), findsOneWidget);
      await _tap(tester, archiveLabel);
      expect(find.textContaining('Archiviare'), findsNothing);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      await _press(tester, find.byKey(const ValueKey('category-misc')));
      await _press(tester, find.byKey(const ValueKey('category-cash')));
      expect(find.text(systemCategoryNote), findsOneWidget);
      expect(find.text(renameLabel), findsNothing);
    });

    testWidgets('"Detraibile 730" saves and the sheet stays', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Ristoranti');
      await _press(tester, find.byType(Switch));
      expect(
        finance.categories
            .firstWhere((one) => one.id == 'out')
            .deductible730Default,
        isTrue,
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('"Rendi condivisa"', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Merende');
      expect(find.byType(Switch), findsNothing);
      await _tap(tester, 'Rendi condivisa');
      expect(find.text('Personale'), findsNothing);
      expect(
        finance.categories.firstWhere((one) => one.id == 'mine').scope,
        'shared',
      );
    });

    testWidgets('"Rendi condivisa" with a name already used', (tester) async {
      final finance = _finances();
      finance.categories = [
        ...finance.categories,
        categoryOf('twin', 'merende', parent: foodId, position: 4),
      ];
      await open(tester, _categories, finance);
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Merende');
      await _tap(tester, 'Rendi condivisa');
      expect(find.text('C’è già «merende»'), findsOneWidget);
      await _tap(tester, renameLabel);
      await tester.enterText(find.byType(TextField), 'Spuntini');
      await _tap(tester, 'Salva');
      final mine = finance.categories.firstWhere((one) => one.id == 'mine');
      expect((mine.name, mine.scope), ('Spuntini', 'shared'));
    });

    testWidgets('the incomes are on one level', (tester) async {
      await open(tester, _categories, _finances());
      await _tap(tester, 'Entrate');
      expect(find.text('Stipendio'), findsOneWidget);
      expect(find.text('Regali ricevuti'), findsOneWidget);
      expect(find.text('Rimborsi'), findsOneWidget);
      expect(find.byIcon(Symbols.currency_exchange_rounded), findsOneWidget);
      await _tap(tester, 'Stipendio');
      expect(find.text('Sposta'), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.text(mergeIntoLabel), findsOneWidget);
    });

    testWidgets('a new category', (tester) async {
      await open(tester, _categories, _finances());
      await _tap(tester, 'Nuova categoria');
      await tester.enterText(find.byType(TextField).first, 'Dolci');
      await tester.pump();
      await _tap(tester, 'Crea');
      expect(find.text('4 sottocategorie'), findsOneWidget);
    });

    testWidgets('a new income is on one level, shared', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      await _tap(tester, 'Entrate');
      await _tap(tester, 'Nuova categoria');
      expect(find.text('Macrocategoria'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Affitti');
      await tester.pump();
      await _tap(tester, 'Crea');
      expect(find.text('Affitti'), findsOneWidget);
      final made = finance.categories.last;
      expect((made.parentId, made.scope), (null, 'shared'));
    });

    testWidgets('without the network the actions are off', (tester) async {
      final finance = _finances();
      await open(tester, _categories, finance);
      remote.error = Exception('offline');
      finance.error = Exception('offline');
      await _tap(tester, 'Cibo');
      await _tap(tester, 'Ristoranti');
      await _tap(tester, archiveLabel);
      expect(find.text('Serve la connessione'), findsWidgets);
      await _tap(tester, 'Ristoranti');
      await _tap(tester, archiveLabel);
      expect(finance.categories.any((one) => one.archived), isFalse);
      // Still open: off.
      expect(find.text(renameLabel), findsOneWidget);
    });
  });

  group('Tag (I7)', () {
    testWidgets('a new tag is personal', (tester) async {
      final finance = _finances();
      await open(tester, _tags, finance);
      expect(find.text('Condivisi'), findsOneWidget);
      await _tap(tester, 'Nuovo tag');
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      await tester.enterText(find.byType(TextField), 'Montagna');
      await tester.pump();
      await _tap(tester, 'Crea');
      expect(find.text('Montagna'), findsOneWidget);
      expect(finance.tags.last.ownerMemberId, annaId);
    });

    testWidgets('merge, archive and bring back', (tester) async {
      final finance = _finances();
      await open(tester, _tags, finance);
      await _tap(tester, 'Festa');
      await _tap(tester, mergeIntoLabel);
      // A personal one is no target of a shared one.
      expect(find.text('Palestra'), findsOneWidget);
      await _tap(tester, 'Vacanza al mare');
      await _tap(tester, 'Unisci');
      expect(finance.lineTags.single.tagId, 'sea');
      expect(find.text('Archiviati'), findsOneWidget);
      await _tap(tester, 'Festa');
      await _tap(tester, restoreLabel);
      expect(find.text('Archiviati'), findsNothing);
    });

    testWidgets('a new name, and shared', (tester) async {
      final finance = _finances();
      await open(tester, _tags, finance);
      await _tap(tester, 'Palestra');
      await _tap(tester, renameLabel);
      await tester.enterText(find.byType(TextField), 'Sport');
      await _tap(tester, 'Salva');
      await _tap(tester, 'Sport');
      await _tap(tester, 'Rendi condiviso');
      expect(finance.tags.last.scope, 'shared');
      expect(finance.tags.last.name, 'Sport');
    });

    testWidgets('shared with a name already used: merge', (tester) async {
      final finance = _finances();
      finance.tags = [...finance.tags, tagOf('own', 'festa', owner: annaId)];
      await open(tester, _tags, finance);
      await _press(tester, find.byKey(const ValueKey('tag-own')));
      await _tap(tester, 'Rendi condiviso');
      await _tap(tester, 'Unisci');
      await _tap(tester, 'Unisci');
      expect(finance.tags.last.archived, isTrue);
    });
  });

  testWidgets('E2: "Varie" of the incomes is chosen as it is', (tester) async {
    final finance = _finances();
    finance
      ..categories = [
        ...finance.categories,
        categoryOf('other', 'Varie', kind: 'income', position: 3),
        categoryOf(
          'cash-in',
          'Differenza di cassa',
          parent: 'other',
          kind: 'income',
          system: 'cash_difference',
        ),
      ]
      ..addMovement(
        transactionOf(
          'in',
          cents: 500,
          date: '2031-12-02',
          counterparty: 'Premio di prova',
        ),
      );
    await open(tester, '/finance/transactions/in', finance);
    await _tap(tester, 'Categoria');
    expect(find.text('Differenza di cassa'), findsOneWidget);
    await _tap(tester, 'Varie');
    // The sheet is closed with the choice.
    expect(find.text('Cerca categoria'), findsNothing);
    expect(find.text('Varie'), findsOneWidget);
  });

  testWidgets('I1 has their rows', (tester) async {
    await open(tester, '/settings', _finances());
    await _tap(tester, 'Tag');
    expect(find.text('Personali'), findsOneWidget);
  });
}
