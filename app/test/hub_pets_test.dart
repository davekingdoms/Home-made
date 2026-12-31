import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_house_model.dart';
import 'package:homemade/design/hub_house_scene.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/design/quick_tiles.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/hub/pets_section.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';
import 'helpers/pet_care_fakes.dart';
import 'helpers/pump_app.dart';

HubSection _section(AsyncValue<PetSummary> reading) =>
    petsHubSection(reading, today: DateTime(2031, 12, 28), open: () {});

HubSection _of({
  int pets = 1,
  int toDo = 0,
  DateTime? visit,
  String? time,
  DateTime? next,
  String? name,
}) => _section(
  AsyncData(
    PetSummary(
      pets: pets,
      toDo: toDo,
      nextVisitDate: visit,
      nextVisitTime: time,
      nextReminderDate: next,
      nextReminderName: name,
    ),
  ),
);

void main() {
  usePhoneWindow();

  group('the texts', () {
    test('of the next visit', () {
      final close = _of(visit: DateTime(2032, 1, 18), time: '10:30').feature!;
      expect(close.value, '18 gennaio');
      expect(close.badge, isNull);
      expect(close.semanticLabel, 'Animali, Prossima visita: 18 gennaio');
      expect(
        _of(visit: DateTime(2031, 12, 28), time: '10:30').feature!.value,
        'Oggi, 10:30',
      );
      expect(_of(visit: DateTime(2031, 12, 29)).feature!.value, 'Domani');
      expect(
        _of(visit: DateTime(2032, 12, 28)).feature!.value,
        '28 dicembre 2032',
      );
      expect(_of().feature!.value, 'Nessuna');
    });

    test('has the year when far, in the same year too', () {
      final far = DateTime(2032, 12, 10);
      final section = petsHubSection(
        AsyncData(
          PetSummary(
            pets: 1,
            toDo: 0,
            nextVisitDate: far,
            nextReminderDate: far,
            nextReminderName: 'Visita',
          ),
        ),
        today: DateTime(2032, 1, 5),
        open: () {},
      );
      expect(section.feature!.value, '10 dicembre 2032');
      expect(section.pill.semanticLabel, endsWith('10 dicembre 2032'));
    });

    test('without animals', () {
      expect(_of(pets: 0).feature!.badge, 'Per iniziare');
    });

    test('of the cookie and of the pill', () {
      expect(_of(toDo: 1).cookie.semanticLabel, 'Animali, 1 cosa da fare');
      expect(_of(toDo: 2).cookie.semanticLabel, 'Animali, 2 cose da fare');
      expect(_of(toDo: 120).cookie.value, '99+');
      final pill = _of(next: DateTime(2032, 1, 4), name: 'Vaccino').pill;
      expect(pill.value, '4 gen');
      expect(pill.caption, 'Vaccino');
      expect(
        pill.semanticLabel,
        'Animali, prossimo promemoria: Vaccino, 4 gennaio',
      );
      expect(_of().pill.value, 'Nessuno');
    });

    test('while it reads and when it cannot', () {
      final loading = _section(const AsyncLoading());
      expect(loading.feature, isNull);
      expect(loading.cookie.value, isNull);
      expect(loading.pill.value, isNull);
      final failed = _section(AsyncError(Exception(), StackTrace.empty));
      expect(failed.feature!.value, '—');
      expect(failed.cookie.value, '—');
      expect(failed.pill.value, '—');
    });
  });

  test('the house without the tape has every other shape, in order', () {
    final all = HubHouseModel.shapes;
    final open = HubHouseModel.shapesWithoutTape;
    expect(open.length, lessThan(all.length));
    expect(all.where(open.contains).toList(), open);
    // The tape is in front of the dog.
    expect(open.take(HubHouseModel.dogLayer), all.take(HubHouseModel.dogLayer));
  });

  group('the hub', () {
    Future<FakePetCareRepository> pump(
      WidgetTester tester, {
      bool on = true,
    }) async {
      final care = FakePetCareRepository(
        reminders: [fidoParasite, miciaOther, fidoVaccine, miciaVisit],
      );
      await pumpApp(
        tester,
        flavor: 'dev',
        development: FakeDevelopmentFeaturesRepository({
          if (on) DevelopmentFeature.pets,
        }),
        pets: FakePetsRepository(pets: [fido, micia]),
        petCare: care,
        // By day: the dog that sleeps at night never stops breathing.
        store: MemoryLocalStore(location: testCityChoice),
        now: petToday,
      );
      return care;
    }

    HubHouse house(WidgetTester tester) => tester.widget(find.byType(HubHouse));

    testWidgets('has no trace of the animals with the feature off', (
      tester,
    ) async {
      final care = await pump(tester, on: false);
      expect(find.byType(HubFeatureCard), findsOneWidget);
      expect(find.text('Animali'), findsNothing);
      expect(care.summaryReads, 0);
      expect(house(tester).kennelOpen, isFalse);
      expect(house(tester).onOpenPets, isNull);
    });

    testWidgets('has the section, which opens M1', (tester) async {
      await pump(tester);
      expect(find.byType(HubFeatureCard), findsNWidgets(2));
      expect(find.text('Prossima visita'), findsOneWidget);
      expect(find.text('18 gennaio'), findsOneWidget);
      expect(find.text('Prossimo'), findsOneWidget);
      expect(find.text('4 gen'), findsOneWidget);
      expect(find.text('Vaccino'), findsOneWidget);
      expect(
        tester.widget<CookieTile>(find.byType(CookieTile).last).value,
        '2',
      );
      expect(house(tester).kennelOpen, isTrue);

      await tester.tap(find.text('Animali'));
      await tester.pumpAndSettle();
      expect(find.byType(PetCareScreen), findsOneWidget);
    });

    testWidgets('opens M1 from the kennel', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      expect(find.bySemanticsLabel('Animali, 2 da fare'), findsOneWidget);
      expect(
        find.bySemanticsLabel(HubHouse.imageLabelWithPets),
        findsOneWidget,
      );
      final card = find.byType(HubHouse);
      final scene = HubHouseScene.of(tester.getSize(card));
      await tester.tapAt(tester.getTopLeft(card) + scene.kennelZone.center);
      await tester.pumpAndSettle();
      expect(find.byType(PetCareScreen), findsOneWidget);
      handle.dispose();
    });

    testWidgets('reads again after a reminder is done, and keeps the numbers '
        'when it cannot', (tester) async {
      final care = await pump(tester);
      await tester.tap(find.text('Animali'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('done-reminder-other')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pet-care-done')));
      await tester.pumpAndSettle();
      expect(find.text(undoLabel), findsOneWidget);
      await systemBack(tester);
      expect(find.byType(HubScreen), findsOneWidget);
      CookieTile cookie() => tester.widget(find.byType(CookieTile).last);
      expect(cookie().value, '1');

      // "Annulla" is still there, and the hub follows it.
      care.reminders.add(miciaOther);
      await tester.tap(find.text(undoLabel));
      await tester.pumpAndSettle();
      expect(find.text(undoneText), findsOneWidget);
      expect(cookie().value, '2');

      care.readError = Exception();
      await tester.tap(find.text('Animali'));
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(cookie().value, '2');
    });
  });
}
