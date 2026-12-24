@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/pump_app.dart';

FakeFinanceRemote _finances() => FakeFinanceRemote()
  ..categories = [
    categoryOf(foodId, 'Cibo', position: 1),
    categoryOf(groceryId, 'Alimentari', parent: foodId, position: 1),
    categoryOf('out', 'Ristoranti', parent: foodId, position: 2),
    categoryOf('mine', 'Merende', parent: foodId, owner: annaId, position: 3),
    categoryOf('bar', 'Bar', parent: foodId, archived: true, mergedInto: 'out'),
    categoryOf('health', 'Salute', position: 2),
    categoryOf(
      'glasses',
      'Ottico',
      parent: 'health',
      deductible: true,
      position: 1,
    ),
    categoryOf('misc', 'Varie', position: 3),
    categoryOf('any', 'Varie', parent: 'misc', position: 1),
    categoryOf(
      'cash',
      'Differenza di cassa',
      parent: 'misc',
      system: 'cash_difference',
      position: 2,
    ),
    categoryOf(salaryId, 'Stipendio', kind: 'income', position: 1),
  ]
  ..tags = [
    tagOf('sea', 'Vacanza al mare'),
    tagOf('party', 'Festa'),
    tagOf('gym', 'Palestra', owner: annaId),
    tagOf('old', 'Trasloco', archived: true),
  ];

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester, String location) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final finance = _finances();
    await pumpApp(
      tester,
      location: location,
      now: DateTime(2031, 11, 21, 9, 40),
      window: const Size(390, 1000),
      finance: finance,
      classification: FakeClassificationRemote(finance),
    );
    await tester.pumpAndSettle();
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/${name}_phone_dark.png'),
  );

  testWidgets('I6: Categorie', (tester) async {
    await pump(tester, '/settings/finance/categories');
    for (final id in [foodId, 'health', 'misc']) {
      await tester.tap(find.byKey(ValueKey('category-$id')));
      await tester.pumpAndSettle();
    }
    await golden('categories');
  });

  testWidgets('I6: the actions on a category', (tester) async {
    await pump(tester, '/settings/finance/categories');
    await tester.tap(find.byKey(const ValueKey('category-health')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-glasses')));
    await tester.pumpAndSettle();
    await golden('category_actions');
  });

  testWidgets('I7: Tag', (tester) async {
    await pump(tester, '/settings/finance/tags');
    await golden('tags');
  });
}
