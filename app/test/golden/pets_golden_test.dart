@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/pets/condition_screen.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:homemade/features/pets/pet_details_sheet.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/features/pets/pet_screen.dart';
import 'package:homemade/features/pets/reminder_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/pet_care_fakes.dart';
import '../helpers/pump_app.dart';

/// Animali (M1 and M2) and its section in the hub against their board, with
/// the sheets. Invented animals
/// and dates, Teal dark.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester, {
    String location = petCarePath,
    double height = 844,
    double textScale = 1,
    double width = 390,
    List<Pet>? pets,
    List<PetEvent>? events,
    List<PetReminder>? reminders,
    List<PetCondition>? conditions,
    List<PetMedicine>? medicines,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, Size(width, height));
    tester.platformDispatcher
      ..platformBrightnessTestValue = Brightness.dark
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(
      tester,
      location: location,
      flavor: 'dev',
      development: FakeDevelopmentFeaturesRepository({DevelopmentFeature.pets}),
      now: petToday,
      // By day: the dog that sleeps at night never stops breathing.
      store: MemoryLocalStore(location: testCityChoice),
      pets: FakePetsRepository(pets: pets ?? [fido, micia]),
      petCare: FakePetCareRepository(
        reminders:
            reminders ?? [fidoParasite, miciaOther, fidoVaccine, miciaVisit],
        conditions: conditions,
        medicines: medicines,
        doses: medicines == null ? null : miciaDoses,
        events: events ?? [fidoParasiteDone, fidoVisitDone],
        nextHeats: {'pet-b': DateTime(2032, 5, 14)},
      ),
    );
  }

  Future<void> matches(Type screen, String name) => expectLater(
    find.byType(screen),
    matchesGoldenFile('goldens/pets_$name.png'),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder.last);
    await tester.pumpAndSettle();
  }

  testWidgets('the hub with Finanze and Animali', (tester) async {
    await open(tester, location: '/');
    await matches(HubScreen, 'hub_phone_dark');
  });

  testWidgets('the hub with two sections, expanded', (tester) async {
    await open(tester, location: '/', width: 1280, height: 800);
    await matches(HubScreen, 'hub_expanded_dark');
  });

  testWidgets('M1', (tester) async {
    await open(tester);
    await matches(PetCareScreen, 'list_phone_dark');
  });

  testWidgets('M1 with the text at 200% on a small phone', (tester) async {
    await open(tester, textScale: 2, width: 340, height: 1700);
    await matches(PetCareScreen, 'list_text_200');
  });

  testWidgets('M2', (tester) async {
    await open(tester, location: petPath('pet-a'));
    await matches(PetScreen, 'detail_phone_dark');
  });

  testWidgets('M2 of a female, with the heats and a surgery', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      height: 1000,
      pets: [fido, miciaFemale],
      events: [miciaSurgery, miciaHeat],
    );
    await matches(PetScreen, 'female_phone_dark');
  });

  testWidgets('M2 with its conditions', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      height: 1100,
      conditions: [miciaCondition, miciaResolved],
      events: [miciaConditionVisit],
    );
    await matches(PetScreen, 'conditions_phone_dark');
  });

  testWidgets('M1 with doses to give', (tester) async {
    await open(tester, medicines: [miciaSyrup]);
    await matches(PetCareScreen, 'doses_phone_dark');
  });

  testWidgets('M1 with doses and the text at 200%', (tester) async {
    await open(
      tester,
      textScale: 2,
      width: 340,
      height: 1500,
      reminders: [],
      medicines: [miciaSyrup],
    );
    await matches(PetCareScreen, 'doses_text_200');
  });

  testWidgets('M2 with its medicines', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      height: 1100,
      conditions: [miciaCondition],
      medicines: [miciaTablet, miciaLotion, miciaSyrup],
    );
    await matches(PetScreen, 'medicines_phone_dark');
  });

  testWidgets('the sheet of a medicine', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      height: 1000,
      conditions: [miciaCondition],
      medicines: [miciaSyrup],
    );
    await tap(tester, find.text('Sciroppo Finto'));
    await matches(MaterialApp, 'medicine_phone_dark');
  });

  testWidgets('"Nuova medicina"', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      height: 1100,
      conditions: [miciaCondition],
      medicines: [miciaSyrup],
    );
    await tap(tester, find.text(addMedicineLabel));
    await tap(tester, find.text('Certi mesi'));
    await matches(MaterialApp, 'medicine_form_phone_dark');
  });

  testWidgets('a medicine for some days', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      height: 1100,
      medicines: [miciaSyrup],
    );
    await tap(tester, find.text('Sciroppo Finto'));
    await tap(tester, find.byKey(const ValueKey('medicine-edit')));
    await matches(MaterialApp, 'medicine_form_days_phone_dark');
  });

  testWidgets('M3', (tester) async {
    await open(
      tester,
      location: petConditionPath('pet-b', 'condition-a'),
      conditions: [miciaCondition, miciaResolved],
      reminders: [miciaConditionReminder],
      events: [miciaConditionVisit],
      medicines: [miciaLotion, miciaSyrup],
    );
    await matches(ConditionScreen, 'condition_phone_dark');
  });

  testWidgets('M3 with the text at 200% on a small phone', (tester) async {
    await open(
      tester,
      location: petConditionPath('pet-b', 'condition-a'),
      textScale: 2,
      width: 340,
      height: 1500,
      conditions: [miciaCondition, miciaResolved],
      reminders: [miciaConditionReminder],
      events: [miciaConditionVisit],
    );
    await matches(ConditionScreen, 'condition_text_200');
  });

  testWidgets('"Patologia"', (tester) async {
    await open(
      tester,
      location: petConditionPath('pet-b', 'condition-a'),
      conditions: [miciaCondition, miciaResolved],
    );
    await tap(tester, find.text(conditionNoteLabel));
    await matches(MaterialApp, 'condition_sheet_phone_dark');
  });

  testWidgets('"Cosa fatta" for a heat', (tester) async {
    await open(
      tester,
      location: petPath('pet-b'),
      pets: [fido, miciaFemale],
      events: [miciaSurgery, miciaHeat],
    );
    await tap(tester, find.text(lastHeatLabel));
    await matches(MaterialApp, 'heat_phone_dark');
  });

  testWidgets('"Dati" of a female', (tester) async {
    await open(tester, location: petPath('pet-b'), pets: [fido, miciaFemale]);
    await tap(tester, find.text(microchipLabel));
    await matches(MaterialApp, 'details_female_phone_dark');
  });

  testWidgets('"Promemoria"', (tester) async {
    await open(tester);
    await tap(tester, find.byType(FloatingActionButton));
    await tap(tester, find.text(addReminderLabel));
    await tap(tester, find.text('Visita'));
    await matches(MaterialApp, 'reminder_phone_dark');
  });

  testWidgets('"Si ripete"', (tester) async {
    await open(tester, location: petPath('pet-a'));
    await tap(tester, find.byType(FloatingActionButton));
    await tap(tester, find.text(addReminderLabel));
    await tap(tester, find.text(repeatTitle));
    await tap(tester, find.text(customRepeatLabel));
    await matches(MaterialApp, 'repeat_phone_dark');
  });

  testWidgets('"Fatto"', (tester) async {
    await open(tester);
    await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
    await matches(MaterialApp, 'done_phone_dark');
  });

  testWidgets('"Dati"', (tester) async {
    await open(tester, location: petPath('pet-a'));
    await tap(tester, find.text(microchipLabel));
    await matches(MaterialApp, 'details_phone_dark');
  });
}
