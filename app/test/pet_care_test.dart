import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/dev/screen_index_screen.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/pets/condition_screen.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/done_sheet.dart';
import 'package:homemade/features/pets/event_sheet.dart';
import 'package:homemade/features/pets/medicine_form_sheet.dart';
import 'package:homemade/features/pets/medicine_sheet.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:homemade/features/pets/pet_details_sheet.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/features/pets/pet_screen.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/pets/reminder_sheet.dart';
import 'package:homemade/features/settings/pet_sheet.dart';
import 'package:homemade/features/settings/pets_screen.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/pet_care_fakes.dart';
import 'helpers/pump_app.dart';

const _offline = PostgrestException(message: 'no network', code: 'x');

Finder _inSheet(Finder finder) =>
    find.descendant(of: find.byType(BottomSheet), matching: finder);

void main() {
  usePhoneWindow();

  Future<FakePetCareRepository> pump(
    WidgetTester tester, {
    String location = petCarePath,
    FakePetCareRepository? care,
    FakePetsRepository? pets,
    List<Uri>? openedLinks,
    FakeDevelopmentFeaturesRepository? development,
  }) async {
    final repository =
        care ??
        FakePetCareRepository(
          reminders: [fidoParasite, miciaOther, fidoVaccine, miciaVisit],
          events: [fidoParasiteDone, fidoVisitDone],
        );
    await pumpApp(
      tester,
      location: location,
      flavor: 'dev',
      development:
          development ??
          FakeDevelopmentFeaturesRepository({DevelopmentFeature.pets}),
      pets: pets ?? FakePetsRepository(pets: [fido, micia]),
      petCare: repository,
      // By day: the dog that sleeps at night never stops breathing.
      store: MemoryLocalStore(location: testCityChoice),
      now: petToday,
      openedLinks: openedLinks,
    );
    return repository;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('texts', () {
    test('age', () {
      final today = DateTime(2031, 12, 28);
      expect(petAge(DateTime(2027, 5, 12), today), '4 anni');
      expect(petAge(DateTime(2030, 12, 28), today), '1 anno');
      expect(petAge(DateTime(2030, 12, 29), today), '11 mesi');
      expect(petAge(DateTime(2031, 11, 28), today), '1 mese');
      expect(petAge(DateTime(2031, 12), today), 'meno di un mese');
      expect(fido.describedOn(today), 'Cane · Labrador · Miele · 4 anni');
      expect(micia.describedOn(today), 'Gatto');
      expect(miciaFemale.describedOn(today), 'Gatto · Femmina');
    });

    test('repetitions and notices', () {
      expect(const PetRepeat(1, PetRepeatUnit.month).label, 'ogni mese');
      expect(const PetRepeat(3, PetRepeatUnit.month).label, 'ogni 3 mesi');
      expect(
        nextNote(const PetRepeat(1, PetRepeatUnit.week)),
        "Una settimana dal giorno in cui l'hai fatto. Puoi cambiare la data.",
      );
      expect(noticeText(null), 'Mai');
      expect(noticeText(3), '3 giorni prima e il giorno stesso');
    });

    test('due days', () {
      final today = DateTime(2031, 12, 28);
      PetReminder due(DateTime date, [String? time]) => PetReminder(
        id: 'x',
        petId: 'pet-a',
        kind: PetCareKind.visit,
        name: 'Visita',
        dueDate: date,
        dueTime: time,
      );
      expect(overdueText(due(DateTime(2031, 12, 27)), today), contains('da 1'));
      expect(overdueText(due(DateTime(2031, 12, 28)), today), 'oggi');
      expect(
        overdueText(due(DateTime(2031, 12, 28), '10:30'), today),
        'oggi alle 10:30',
      );
      expect(untilText(due(DateTime(2031, 12, 29)), today), 'domani');
      expect(untilText(due(DateTime(2032, 1, 4)), today), 'tra 7 giorni');
      expect(untilText(due(DateTime(2032, 4, 28)), today), 'tra 4 mesi');
      expect(untilText(due(DateTime(2034, 12, 28)), today), 'tra 3 anni');
      expect(dueDayText(due(DateTime(2032, 1, 4)), today), '4 gen');
      expect(dueDayText(due(DateTime(2032, 12, 28)), today), '28 dic 2032');
      expect(doneText(DateTime(2032, 1, 28), today), contains('28 gen 2032'));
      expect(doneText(DateTime(2031, 12, 31), today), contains('il 31 dic.'));
      expect(doneText(null, today), 'Fatto.');
    });

    test('past days and estimates', () {
      final today = DateTime(2031, 12, 28);
      expect(agoText(today, today), 'oggi');
      expect(agoText(DateTime(2031, 12, 27), today), 'ieri');
      expect(agoText(DateTime(2031, 12, 21), today), '7 giorni fa');
      expect(agoText(DateTime(2031, 9, 28), today), '3 mesi fa');
      expect(agoText(DateTime(2029, 12, 20), today), '2 anni fa');
      expect(eventDayText(miciaHeat, today), '12 ott – 19 ott');
      expect(
        nextHeatText(DateTime(2032, 5, 14), today),
        'Verso metà maggio, tra 5 mesi',
      );
      expect(
        nextHeatText(DateTime(2032, 1, 4), today),
        'Verso inizio gennaio, tra 7 giorni',
      );
      expect(nextHeatText(today, today), 'Verso fine dicembre, oggi');
      expect(
        nextHeatText(DateTime(2031, 11, 30), today),
        'Era previsto verso fine novembre',
      );
      expect(
        nextHeatText(DateTime(2030, 11, 30), today),
        'Era previsto verso fine novembre 2030',
      );
      expect(
        nextHeatText(DateTime(2032, 12, 27), today),
        'Verso fine dicembre 2032, tra 12 mesi',
      );
    });

    test('conditions', () {
      final today = DateTime(2031, 12, 28);
      expect(conditionText(miciaCondition, today), 'In corso · dal 3 set');
      expect(conditionText(miciaResolved, today), 'Risolta · 20 mar');
      expect(
        conditionText(
          const PetCondition(id: 'x', petId: 'pet-b', name: 'Otite'),
          today,
        ),
        'In corso',
      );
      expect(sinceText('8 set'), "dall'8 set");
      expect(sinceText('11 set 2030'), "dall'11 set 2030");
      expect(sinceText('18 set'), 'dal 18 set');
    });

    test('medicines', () {
      final today = DateTime(2031, 12, 28);
      expect(medicineText(miciaSyrup), '5 ml · alle 08:00 e alle 20:00');
      expect(medicineText(miciaTablet), '1 compressa · ogni mese alle 09:00');
      expect(
        timesText(const ['08:00', '14:00', '20:00']),
        'alle 08:00, alle 14:00 e alle 20:00',
      );
      expect(medicinePeriodText(miciaSyrup, today), 'fino al\n10 gen');
      expect(medicinePeriodText(miciaTablet, today), 'da aprile\na ottobre');
      expect(medicinePeriodText(miciaLotion, today), 'finita');
      PetMedicine one({
        DateTime? start,
        DateTime? end,
        PetRepeat repeat = everyDay,
        bool suspended = false,
      }) => PetMedicine(
        id: 'x',
        petId: 'pet-b',
        name: 'Prova',
        times: const ['08:00'],
        start: start ?? today,
        end: end,
        repeat: repeat,
        suspended: suspended,
      );
      const monthly = PetRepeat(1, PetRepeatUnit.month);
      expect(medicinePeriodText(one(), today), isNull);
      expect(medicinePeriodText(one(suspended: true), today), 'sospesa');
      expect(
        medicinePeriodText(one(start: DateTime(2032, 1, 8)), today),
        "dall'8 gen",
      );
      expect(
        medicinePeriodText(one(end: DateTime(2032, 1, 8)), today),
        "fino\nall'8 gen",
      );
      // Its last day too.
      expect(medicinePeriodText(one(end: today), today), 'fino al\n28 dic');
      expect(
        medicinePeriodText(
          one(repeat: monthly),
          today,
          next: DateTime(2032, 1, 4),
        ),
        'prossima\n4 gen',
      );
      expect(
        medicinePeriodText(one(repeat: monthly), today, next: today),
        'oggi',
      );
      expect(seasonText(10, 4), 'da ottobre ad aprile');
      expect(
        medicineWholePeriodText(miciaSyrup),
        'Dal 27 dicembre 2031 al 10 gennaio 2032',
      );
      expect(
        medicineWholePeriodText(miciaTablet),
        'Ogni anno da aprile a ottobre',
      );
      expect(medicineWholePeriodText(one()), 'Sempre, dal 28 dicembre 2031');
      expect(
        medicineOverText(miciaLotion, today),
        'Dal 5 set al 30 set · finita',
      );
    });

    test('doses', () {
      final [morning, evening, next, _] = miciaDoses;
      expect(doseGivenText(morning), 'Data da Bruno alle 08:05');
      expect(doseGivenText(evening), 'Non segnata');
      expect(
        doseGivenText(
          PetDose(
            medicineId: 'x',
            date: evening.date,
            time: '20:00',
            id: 'y',
            givenAt: DateTime(2031, 12, 28, 7),
          ),
        ),
        'Data il 28 dic alle 07:00',
      );
      expect(next.isDue(DateTime(2031, 12, 28, 7, 59)), isFalse);
      expect(next.isDue(DateTime(2031, 12, 28, 8)), isTrue);
    });

    test('only a female not neutered has heats', () {
      expect(const PetDetails().hasHeats, isFalse);
      expect(const PetDetails(sex: PetSex.male).hasHeats, isFalse);
      expect(const PetDetails(sex: PetSex.female).hasHeats, isTrue);
      expect(
        const PetDetails(sex: PetSex.female, neutered: true).hasHeats,
        isFalse,
      );
    });

    test('microchip and phone', () {
      expect(microchipText('000000000000000'), '000 000 000 000 000');
      expect(phoneUri('+00 000 (000)').toString(), 'tel:+00000000');
      expect(vetPhonePattern.hasMatch('000 000 0000'), isTrue);
      expect(vetPhonePattern.hasMatch('abc'), isFalse);
    });
  });

  group('the feature off', () {
    testWidgets('leads to the hub and hides the screens', (tester) async {
      await pump(tester, development: FakeDevelopmentFeaturesRepository());
      expect(find.byType(HubScreen), findsOneWidget);
      expect(find.byType(PetCareScreen), findsNothing);

      await pumpApp(tester, location: screenIndexPath, flavor: 'dev');
      expect(find.byKey(const ValueKey('index-M1')), findsNothing);
    });

    testWidgets('leaves M2 too', (tester) async {
      await pump(
        tester,
        location: petPath('pet-a'),
        development: FakeDevelopmentFeaturesRepository(),
      );
      expect(find.byType(HubScreen), findsOneWidget);
    });

    testWidgets('out of dev never opens it', (tester) async {
      await pumpApp(
        tester,
        location: petCarePath,
        development: FakeDevelopmentFeaturesRepository({
          DevelopmentFeature.pets,
        }),
      );
      expect(find.byType(HubScreen), findsOneWidget);
    });
  });

  group('M1', () {
    testWidgets('has what to do, what comes next and the animals', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text(toDoTitle), findsOneWidget);
      final late = find.text('Fido · scaduto da 2 giorni');
      expect(late, findsOneWidget);
      expect(
        tester.widget<Text>(late).style?.color,
        tester.element(late).appColors.avviso,
      );
      expect(find.text('Micia · oggi'), findsOneWidget);
      expect(find.text(nextTitle), findsOneWidget);
      expect(find.text('Fido · ogni anno'), findsOneWidget);
      expect(find.text('4 gen\ntra 7 giorni'), findsOneWidget);
      expect(find.text('Micia · alle 10:30'), findsOneWidget);
      expect(find.text('Cane · Labrador · Miele · 4 anni'), findsOneWidget);
      expect(find.text('Gatto'), findsOneWidget);
    });

    testWidgets('shows the first five to come', (tester) async {
      await pump(
        tester,
        care: FakePetCareRepository(
          reminders: [
            for (var day = 1; day <= 7; day++)
              PetReminder(
                id: 'reminder-$day',
                petId: 'pet-b',
                kind: PetCareKind.other,
                name: 'Cosa $day',
                dueDate: DateTime(2032, 1, day),
              ),
            // Of an animal deleted meanwhile.
            PetReminder(
              id: 'gone',
              petId: 'pet-gone',
              kind: PetCareKind.other,
              name: 'Sparito',
              dueDate: DateTime(2031, 12, 20),
            ),
          ],
        ),
      );

      expect(find.text(toDoTitle), findsNothing);
      expect(find.text('Sparito'), findsNothing);
      expect(find.text('Cosa 5'), findsOneWidget);
      expect(find.text('Cosa 6'), findsNothing);
    });

    testWidgets('without animals offers the first one', (tester) async {
      await pump(tester, pets: FakePetsRepository());

      expect(find.text(noPetsText), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      await tap(tester, find.text(addPetLabel));
      expect(find.byType(PetSheet), findsOneWidget);
    });

    testWidgets('says why it cannot read, then reads again', (tester) async {
      final care = FakePetCareRepository()..readError = _offline;
      await pump(tester, care: care);

      expect(find.text(petCareReadFailed), findsOneWidget);
      care.readError = null;
      await tap(tester, find.text('Riprova'));
      expect(find.text(yourPetsTitle), findsOneWidget);
    });

    testWidgets('offline keeps the last reading, without changes', (
      tester,
    ) async {
      final care = await pump(tester);
      care.readError = const _NoNetwork();
      await tester.fling(find.text(toDoTitle), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text(offlineText), findsOneWidget);
      expect(find.text('Micia · oggi'), findsOneWidget);
      final done = find.byKey(const ValueKey('done-reminder-parasite'));
      expect(tester.widget<FilledButton>(done).onPressed, isNull);
      await tap(tester, find.byType(FloatingActionButton));
      expect(find.text(needsConnection), findsOneWidget);
    });
  });

  group('"Fatto"', () {
    testWidgets('writes it, says the next one and undoes it', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));

      expect(find.text('Fido · era per il 26 dicembre'), findsOneWidget);
      expect(find.text('Si ripete ogni mese'), findsOneWidget);
      expect(find.text('28 gen 2032'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));

      final done = care.completions.single;
      expect(done.reminder.id, 'reminder-parasite');
      expect(done.doneOn, DateTime(2031, 12, 28));
      // The database computes it.
      expect(done.nextDueDate, isNull);
      expect(done.stop, isFalse);
      expect(done.note, isNull);
      expect(find.text('Fatto. Il prossimo è il 28 gen 2032.'), findsOneWidget);

      await tester.tap(find.text(undoLabel));
      await tester.pumpAndSettle();
      expect(care.undone, [(done.eventId, 1)]);
      expect(find.text(undoneText), findsOneWidget);
    });

    testWidgets('undoes it from another screen', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('pet-pet-a')));
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      await systemBack(tester);
      expect(find.byType(PetScreen), findsNothing);
      await tester.tap(find.text(undoLabel));
      await tester.pumpAndSettle();
      expect(care.undone, hasLength(1));
      expect(find.text(undoneText), findsOneWidget);
    });

    testWidgets('changed after a lost answer is another one', (tester) async {
      final care = await pump(tester);
      care.error = const _NoNetwork();
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      expect(_inSheet(find.text(needsConnection)), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-note')),
        'Nota',
      );
      care.error = null;
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      expect(
        care.completions.map((done) => done.eventId).toSet(),
        hasLength(2),
      );
    });

    testWidgets('can stop it, with a note', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      await tap(tester, _inSheet(find.byType(Switch)));
      expect(find.byKey(const ValueKey('done-next')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-note')),
        ' Mezza dose ',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));

      expect(care.completions.single.stop, isTrue);
      expect(care.completions.single.note, 'Mezza dose');
      expect(find.text('Fatto.'), findsOneWidget);
    });

    testWidgets('sends a next date chosen by hand', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      await tap(tester, find.byKey(const ValueKey('done-next')));
      await tester.tap(find.text('30'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('30 gen 2032'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));

      expect(care.completions.single.nextDueDate, DateTime(2032, 1, 30));
    });

    testWidgets('of a single one has no next', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('done-reminder-other')));
      expect(_inSheet(find.byType(Switch)), findsNothing);
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));

      expect(care.completions.single.stop, isFalse);
      expect(find.text('Fatto.'), findsOneWidget);
    });

    testWidgets('stays open when somebody changed it, and sends the same '
        'thing again', (tester) async {
      final care = await pump(tester);
      care.error = const PetCareRefused(PetCareRefused.conflict);
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      expect(find.text(petCareChanged), findsOneWidget);

      care.error = null;
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      expect(
        care.completions.map((done) => done.eventId).toSet(),
        hasLength(1),
      );
    });

    testWidgets('works without the next date computed', (tester) async {
      final care = await pump(tester);
      care.nextError = _offline;
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      expect(find.text(nextUnknownText), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      expect(care.completions.single.nextDueDate, isNull);
      // What it does not know it does not say.
      expect(find.text('Fatto.'), findsOneWidget);
    });

    testWidgets('says why the undo is refused', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('done-reminder-parasite')));
      await tap(tester, find.byKey(const ValueKey('pet-care-done')));
      care.error = const PetCareRefused('reminder_changed');
      await tester.tap(find.text(undoLabel));
      await tester.pumpAndSettle();
      expect(
        find.text(petCareFailure(const PetCareRefused('reminder_changed'))),
        findsOneWidget,
      );
    });
  });

  group('the sheet of a reminder', () {
    testWidgets('adds a visit of Micia with its time, repeated', (
      tester,
    ) async {
      final care = await pump(tester, care: FakePetCareRepository());
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.text(addReminderLabel));
      expect(find.text(newReminderTitle), findsOneWidget);
      await tap(tester, _inSheet(find.widgetWithText(ChoiceChip, 'Micia')));
      await tap(tester, find.widgetWithText(ChoiceChip, 'Visita'));
      expect(find.text('Visita di controllo'), findsOneWidget);

      await tap(tester, find.text('Ora'));
      await tester.enterText(find.byType(TextField).last, '10:30');
      await tester.tap(find.text('Salva').last);
      await tester.pumpAndSettle();
      expect(find.text('10:30'), findsOneWidget);

      await tap(tester, find.text(repeatTitle));
      await tap(
        tester,
        find.widgetWithText(ChoiceChip, customRepeatLabel).last,
      );
      await tester.enterText(find.byKey(const ValueKey('repeat-every')), '0');
      await tester.pumpAndSettle();
      expect(find.text(repeatErrorText(maxPetRepeatEvery)), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('repeat-every')), '2');
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(ChoiceChip, 'settimane'));
      await tap(tester, find.text(confirmLabel));
      expect(find.text('Ogni 2 settimane'), findsOneWidget);

      await tap(tester, find.text(noticeTitle));
      await tap(tester, find.text(noticeText(null)).last);
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));

      final saved = care.reminders.single;
      expect(saved.petId, 'pet-b');
      expect(saved.kind, PetCareKind.visit);
      expect(saved.name, 'Visita di controllo');
      expect(saved.dueDate, DateTime(2031, 12, 28));
      expect(saved.dueTime, '10:30');
      expect(saved.repeat, const PetRepeat(2, PetRepeatUnit.week));
      expect(saved.noticeDays, isNull);
      expect(saved.note, isNull);
      expect(saved.version, isNull);
      expect(find.text('Promemoria salvato'), findsOneWidget);
    });

    testWidgets('keeps a name written by hand', (tester) async {
      await pump(tester, care: FakePetCareRepository());
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.text(addReminderLabel));
      final name = find.byKey(const ValueKey('pet-care-name'));
      await tester.enterText(name, 'Richiamo');
      await tap(tester, find.widgetWithText(ChoiceChip, 'Visita'));
      expect(tester.widget<TextField>(name).controller?.text, 'Richiamo');

      await tester.enterText(name, '  ');
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('pet-care-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
    });

    testWidgets('changes one, with its version', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('reminder-reminder-visit')));
      // The animal does not change.
      expect(_inSheet(find.widgetWithText(ChoiceChip, 'Fido')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-note')),
        'Digiuno',
      );
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));

      final saved = care.reminders.firstWhere((r) => r.id == miciaVisit.id);
      expect(saved.note, 'Digiuno');
      expect(saved.version, 1);
      expect(saved.dueTime, '10:30');
      expect(saved.noticeDays, defaultPetNoticeDays);
    });

    testWidgets('deletes one, once sure', (tester) async {
      final care = await pump(tester);
      await tap(tester, find.byKey(const ValueKey('reminder-reminder-visit')));
      await tap(tester, find.byKey(const ValueKey('pet-care-delete')));
      expect(find.text(deleteReminderText), findsOneWidget);
      await tester.tap(find.text(deleteLabel).last);
      await tester.pumpAndSettle();

      expect(care.reminders.map((r) => r.id), isNot(contains(miciaVisit.id)));
      expect(find.text('Promemoria eliminato'), findsOneWidget);
    });

    testWidgets('marks as done one still to come, once saved', (tester) async {
      await pump(tester);
      await tap(tester, find.byKey(const ValueKey('reminder-reminder-visit')));
      final note = find.byKey(const ValueKey('pet-care-note'));
      await tester.enterText(note, 'Nota');
      await tester.pumpAndSettle();
      expect(find.text(saveFirstText), findsOneWidget);
      final done = find.widgetWithText(TextButton, markDoneLabel);
      expect(tester.widget<TextButton>(done).onPressed, isNull);
      await tester.enterText(note, '');
      await tester.pumpAndSettle();
      expect(find.text(saveFirstText), findsNothing);
      await tap(tester, find.text(markDoneLabel));
      expect(find.byType(DoneSheet), findsOneWidget);
      expect(find.text('Micia · è per il 18 gennaio 2032'), findsOneWidget);
    });
  });

  testWidgets('another account never sees the animals of the last one', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    final pets = FakePetsRepository(pets: [fido]);
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        petsRepositoryProvider.overrideWithValue(pets),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    expect(await container.read(petsProvider.future), hasLength(1));
    await tester.pump();
    expect(container.read(petsProvider).value, hasLength(1));

    await auth.signOut();
    await tester.pump(const Duration(milliseconds: 1));
    pets.readError = const _NoNetwork();
    expect(container.read(petsProvider).value, isNull);
  });

  testWidgets('a heat only for the female, never to do', (tester) async {
    final care = await pump(
      tester,
      pets: FakePetsRepository(pets: [fido, miciaFemale]),
      care: FakePetCareRepository(),
    );
    final heat = _inSheet(find.widgetWithText(ChoiceChip, 'Calore'));
    await tap(tester, find.byType(FloatingActionButton));
    await tap(tester, find.text(addReminderLabel));
    await tap(tester, _inSheet(find.widgetWithText(ChoiceChip, 'Micia')));
    expect(heat, findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Operazione'), findsOneWidget);
    await systemBack(tester);

    await tap(tester, find.byType(FloatingActionButton));
    await tap(tester, find.text(addEventLabel));
    expect(heat, findsNothing);
    await tap(tester, _inSheet(find.widgetWithText(ChoiceChip, 'Micia')));
    await tap(tester, heat);
    // Back to an animal without heats.
    await tap(tester, _inSheet(find.widgetWithText(ChoiceChip, 'Fido')));
    expect(heat, findsNothing);
    await tap(tester, find.byKey(const ValueKey('pet-care-save')));
    expect(care.events.single.kind, PetCareKind.vaccine);
    expect(care.events.single.name, 'Vaccino');
    expect(care.events.single.petId, 'pet-a');
  });

  group('M2', () {
    testWidgets('has the details, the reminders and the history', (
      tester,
    ) async {
      final links = <Uri>[];
      await pump(tester, openedLinks: links);
      await tap(tester, find.byKey(const ValueKey('pet-pet-a')));

      expect(find.byType(PetScreen), findsOneWidget);
      expect(find.text('12 maggio 2027'), findsOneWidget);
      expect(find.text('000 000 000 000 000'), findsOneWidget);
      expect(find.text('Ambulatorio Esempio'), findsOneWidget);
      expect(find.text('Ogni mese · scaduto da 2 giorni'), findsOneWidget);
      expect(find.text('Ogni anno'), findsOneWidget);
      expect(find.text('Vermifugo'), findsNothing);
      await tester.tap(find.byTooltip(callVetTooltip));
      expect(links.single.toString(), 'tel:0000000000');

      await tester.scrollUntilVisible(find.text('14 ott 2030'), 200);
      expect(find.text('26 nov · segnato da Anna'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Visite'));
      expect(find.text('26 nov · segnato da Anna'), findsNothing);
      expect(find.text('14 ott 2030'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Vaccini'));
      expect(find.text(noHistoryOfKindText), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Altro'));
      expect(find.text('26 nov · segnato da Anna'), findsOneWidget);
    });

    testWidgets('of an animal without anything', (tester) async {
      await pump(
        tester,
        location: petPath('pet-b'),
        care: FakePetCareRepository(),
      );
      // Sex, birth, microchip and vet.
      expect(find.text(missingDetailText), findsNWidgets(4));
      expect(find.byTooltip(callVetTooltip), findsNothing);
      expect(find.text(noRemindersText), findsOneWidget);
      expect(find.text(noHistoryText), findsOneWidget);
    });

    testWidgets('changes the details', (tester) async {
      final pets = FakePetsRepository(pets: [micia]);
      await pump(tester, location: petPath('pet-b'), pets: pets);
      await tap(tester, find.text(microchipLabel));
      await tester.enterText(find.byKey(const ValueKey('pet-microchip')), '12');
      await tester.enterText(find.byKey(const ValueKey('pet-vet-phone')), '1');
      await tap(tester, find.byKey(const ValueKey('pet-details-save')));
      expect(find.text(microchipError), findsOneWidget);
      expect(find.text(vetPhoneError), findsOneWidget);
      expect(pets.pets.single.details, const PetDetails());

      await tester.enterText(
        find.byKey(const ValueKey('pet-microchip')),
        '000000000000001',
      );
      await tester.enterText(find.byKey(const ValueKey('pet-vet-phone')), '');
      await tester.enterText(
        find.byKey(const ValueKey('pet-vet-name')),
        'Ambulatorio Esempio',
      );
      await tap(tester, find.byKey(const ValueKey('pet-details-save')));
      expect(
        pets.pets.single.details,
        const PetDetails(
          microchip: '000000000000001',
          vetName: 'Ambulatorio Esempio',
        ),
      );
      expect(find.text('Dati salvati'), findsOneWidget);
      expect(find.text('Ambulatorio Esempio'), findsOneWidget);
    });

    testWidgets('has the sex, then the heats of a female', (tester) async {
      final pets = FakePetsRepository(pets: [micia]);
      await pump(
        tester,
        location: petPath('pet-b'),
        pets: pets,
        care: FakePetCareRepository(events: [miciaHeat, miciaSurgery])
          ..nextHeats = {'pet-b': DateTime(2032, 5, 14)},
      );
      expect(find.text(lastHeatLabel), findsNothing);
      expect(find.text(nextHeatLabel), findsNothing);

      await tap(tester, find.text(sexLabel));
      expect(find.text('Sterilizzata'), findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Maschio'));
      expect(find.text('Castrato'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Femmina'));
      await tap(tester, find.byKey(const ValueKey('pet-details-save')));
      expect(find.text('Non so'), findsOneWidget);
      await tap(tester, find.text('Sterilizzata'));
      await tap(tester, find.widgetWithText(ChoiceChip, 'No'));
      await tap(tester, find.byKey(const ValueKey('pet-details-save')));
      expect(
        pets.pets.single.details,
        const PetDetails(sex: PetSex.female, neutered: false),
      );
      expect(find.text('Gatto · Femmina'), findsOneWidget);
      expect(find.text('12 ott, 3 mesi fa'), findsOneWidget);
      expect(find.text('Verso metà maggio, tra 5 mesi'), findsOneWidget);

      await tap(tester, find.text('Sterilizzata'));
      await tap(tester, find.widgetWithText(ChoiceChip, 'Sì'));
      await tap(tester, find.byKey(const ValueKey('pet-details-save')));
      expect(find.text(lastHeatLabel), findsNothing);
      expect(find.text(nextHeatLabel), findsNothing);
      // What was written stays.
      await tap(tester, find.widgetWithText(ChoiceChip, 'Altro'));
      expect(find.text('12 ott – 19 ott · segnato da Bruno'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Operazioni'));
      expect(find.text('2 dic · segnata da Anna'), findsOneWidget);
      expect(find.text('Calore'), findsNothing);
    });

    testWidgets('writes a heat, and its end later', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        pets: FakePetsRepository(pets: [miciaFemale]),
        care: FakePetCareRepository(),
      );
      await tap(tester, find.text(lastHeatLabel));
      expect(find.byKey(const ValueKey('pet-care-name')), findsNothing);
      expect(find.text(heatNote(PetSpecies.cat)), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      final heat = care.events.single;
      expect(heat.kind, PetCareKind.heat);
      expect(heat.name, 'Calore');
      expect(heat.date, DateTime(2031, 12, 28));
      expect(heat.endDate, isNull);

      // The last one opens, to say when it ended.
      await tap(tester, find.text(lastHeatLabel));
      await tap(tester, _inSheet(find.text(heatEndLabel)));
      await tap(tester, find.text('OK'));
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(care.events.single.id, heat.id);
      expect(care.events.single.endDate, DateTime(2031, 12, 28));
    });

    testWidgets('renames the animal and keeps its details', (tester) async {
      final pets = FakePetsRepository(pets: [fido]);
      await pump(tester, location: petPath('pet-a'), pets: pets);
      await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
      await tap(tester, find.text(editPetLabel));
      await tester.enterText(_inSheet(find.byType(TextField)), 'Fido II');
      await tap(tester, _inSheet(find.text('Salva')));
      expect(pets.pets.single.name, 'Fido II');
      expect(pets.pets.single.details, fido.details);
      expect(find.text('Fido II'), findsOneWidget);
    });

    testWidgets('deletes the animal and goes back to M1', (tester) async {
      final pets = FakePetsRepository(pets: [fido, micia]);
      await pump(tester, location: petPath('pet-a'), pets: pets);
      await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
      await tap(tester, find.text(deleteLabel));
      expect(find.text(deletePetWithCareText), findsOneWidget);
      await tester.tap(find.text(deleteLabel).last);
      await tester.pumpAndSettle();

      expect(pets.pets.single.id, 'pet-b');
      expect(find.byType(PetScreen), findsNothing);
      expect(find.text(yourPetsTitle), findsOneWidget);
      expect(find.text('Antiparassitario'), findsNothing);
    });

    testWidgets('adds a thing done of this animal', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: FakePetCareRepository(),
      );
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.text(addEventLabel));
      expect(_inSheet(find.widgetWithText(ChoiceChip, 'Micia')), findsNothing);
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));

      final event = care.events.single;
      expect(event.petId, 'pet-b');
      expect(event.name, 'Vaccino');
      expect(event.date, DateTime(2031, 12, 28));
      expect(find.text('Salvato nello storico'), findsOneWidget);
    });

    testWidgets('puts a thing done back among the reminders', (tester) async {
      final care = await pump(tester, location: petPath('pet-a'));
      await tap(tester, find.byKey(const ValueKey('event-event-parasite')));
      await tap(tester, find.text(backToRemindersLabel));
      expect(care.undone, [('event-parasite', 2)]);
      expect(find.text(undoneText), findsOneWidget);
    });

    testWidgets('deletes one written by hand', (tester) async {
      final care = await pump(tester, location: petPath('pet-a'));
      await tap(tester, find.byKey(const ValueKey('event-event-visit')));
      expect(find.text(backToRemindersLabel), findsNothing);
      await tap(tester, find.byKey(const ValueKey('pet-care-delete')));
      expect(find.text(deleteEventText), findsOneWidget);
      await tester.tap(find.text(deleteLabel).last);
      await tester.pumpAndSettle();
      expect(care.events.map((event) => event.id), ['event-parasite']);
    });
  });

  group('M3', () {
    FakePetCareRepository withCondition() => FakePetCareRepository(
      reminders: [miciaOther, miciaConditionReminder],
      events: [miciaSurgery, miciaConditionVisit],
      conditions: [miciaCondition, miciaResolved],
    );

    testWidgets('opens from M2, with what is linked', (tester) async {
      await pump(tester, location: petPath('pet-b'), care: withCondition());
      expect(find.text('In corso · dal 3 set'), findsOneWidget);
      expect(find.text('Risolta · 20 mar'), findsOneWidget);
      await tap(tester, find.text('Dermatite'));

      expect(find.byType(ConditionScreen), findsOneWidget);
      expect(find.text('3 settembre 2031'), findsOneWidget);
      expect(find.text(miciaCondition.note!), findsOneWidget);
      expect(find.text('Controllo della pelle'), findsOneWidget);
      expect(find.text('Vermifugo'), findsNothing);
      expect(find.text('3 set · segnata da Anna'), findsOneWidget);
      expect(find.text('Operazione al dente'), findsNothing);
      await systemBack(tester);
      expect(find.byType(PetScreen), findsOneWidget);
    });

    testWidgets('resolves it and opens it again', (tester) async {
      final care = await pump(
        tester,
        location: petConditionPath('pet-b', 'condition-a'),
        care: withCondition(),
      );
      await tap(tester, find.text(resolveLabel));
      final resolved = care.conditions.firstWhere((c) => c.id == 'condition-a');
      expect(resolved.resolved, DateTime(2031, 12, 28));
      expect(resolved.start, miciaCondition.start);
      expect(resolved.note, miciaCondition.note);
      expect(resolved.version, 2);
      expect(find.text('Risolta · 28 dic'), findsOneWidget);

      await tap(tester, find.text(reopenLabel));
      expect(
        care.conditions.firstWhere((c) => c.id == 'condition-a').resolved,
        isNull,
      );
      expect(find.text('In corso'), findsOneWidget);

      care.error = const PetCareRefused(PetCareRefused.conflict);
      await tap(tester, find.text(resolveLabel));
      expect(find.text(petCareChanged), findsOneWidget);
      expect(find.text('In corso'), findsOneWidget);
    });

    testWidgets('adds one, then changes it', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: FakePetCareRepository(),
      );
      await tap(tester, find.text(addConditionLabel));
      final save = find.byKey(const ValueKey('pet-care-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-name')),
        ' Dermatite ',
      );
      await tester.pump();
      await tap(tester, save);
      final condition = care.conditions.single;
      expect(condition.name, 'Dermatite');
      expect(condition.petId, 'pet-b');
      expect(condition.start, isNull);
      expect(find.text('Patologia salvata'), findsOneWidget);

      await tap(tester, find.text('Dermatite'));
      expect(find.text(noConditionHistoryText), findsOneWidget);
      await tap(tester, find.text(conditionStartLabel));
      await tap(tester, _inSheet(find.text(conditionStartLabel)));
      await tap(tester, find.text('OK'));
      await tap(tester, save);
      expect(care.conditions.single.id, condition.id);
      expect(care.conditions.single.start, DateTime(2031, 12, 28));
      expect(find.text('28 dicembre 2031'), findsOneWidget);
    });

    testWidgets('deletes it, and what was linked stays', (tester) async {
      final care = await pump(
        tester,
        location: petConditionPath('pet-b', 'condition-a'),
        care: withCondition(),
      );
      await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
      await tap(tester, find.text(deleteLabel));
      expect(find.text(deleteConditionText), findsOneWidget);
      await tester.tap(find.text(deleteLabel).last);
      await tester.pumpAndSettle();
      expect(care.conditions.single.id, 'condition-b');
      expect(find.byType(ConditionScreen), findsNothing);
      expect(find.byType(PetScreen), findsOneWidget);
      expect(find.text('Dermatite'), findsNothing);
      expect(find.text('Prima visita'), findsOneWidget);
    });

    testWidgets('what is added there is linked', (tester) async {
      final care = await pump(
        tester,
        location: petConditionPath('pet-b', 'condition-a'),
        care: withCondition(),
      );
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.text(addEventLabel));
      expect(_inSheet(find.text('Dermatite')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(care.events.last.kind, PetCareKind.visit);
      expect(care.events.last.conditionId, 'condition-a');

      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, _inSheet(find.text(addReminderLabel)));
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(care.reminders.last.kind, PetCareKind.visit);
      expect(care.reminders.last.conditionId, 'condition-a');
    });

    testWidgets('one done is linked and unlinked from its sheet', (
      tester,
    ) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: withCondition(),
      );
      await tap(tester, find.byKey(const ValueKey('event-event-surgery')));
      expect(_inSheet(find.text(noConditionText)), findsOneWidget);
      await tap(tester, _inSheet(find.text(conditionLabel)));
      await tester.tap(find.text('Otite').last);
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(care.events.last.id, 'event-surgery');
      expect(care.events.last.conditionId, 'condition-b');

      await tap(tester, find.byKey(const ValueKey('event-event-condition')));
      await tap(tester, _inSheet(find.text(conditionLabel)));
      await tester.tap(find.text(noConditionText).last);
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(care.events.last.id, 'event-condition');
      expect(care.events.last.conditionId, isNull);
    });

    testWidgets('no choice without conditions, nor for another animal', (
      tester,
    ) async {
      final care = await pump(tester, care: withCondition());
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.text(addEventLabel));
      expect(find.text(conditionLabel), findsNothing);
      await tap(tester, _inSheet(find.widgetWithText(ChoiceChip, 'Micia')));
      await tap(tester, _inSheet(find.text(conditionLabel)));
      await tester.tap(find.text('Dermatite').last);
      await tester.pumpAndSettle();
      // The condition is of Micia only.
      await tap(tester, _inSheet(find.widgetWithText(ChoiceChip, 'Fido')));
      expect(find.text(conditionLabel), findsNothing);
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(care.events.last.petId, 'pet-a');
      expect(care.events.last.conditionId, isNull);
    });

    testWidgets('one that is gone leads back to the animal', (tester) async {
      await pump(tester, location: petConditionPath('pet-b', 'condition-z'));
      expect(find.text(conditionGoneText), findsOneWidget);
      await tap(tester, find.text(backToPetLabel));
      expect(find.byType(PetScreen), findsOneWidget);
    });

    testWidgets('without network nothing changes', (tester) async {
      final care = withCondition();
      await pump(
        tester,
        location: petConditionPath('pet-b', 'condition-a'),
        care: care,
      );
      care.readError = const _NoNetwork();
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(find.text(offlineText), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, resolveLabel))
            .onPressed,
        isNull,
      );
    });
  });

  group('medicines', () {
    FakePetCareRepository withMedicines() => FakePetCareRepository(
      reminders: [fidoParasite],
      conditions: [miciaCondition],
      medicines: [miciaTablet, miciaLotion, miciaSyrup],
      doses: miciaDoses,
      nextDoses: {'medicine-tablet': DateTime(2032, 4, 5)},
    );
    final morning = find.byKey(const ValueKey('dose-medicine-syrup-08:00'));
    final evening = find.byKey(const ValueKey('dose-medicine-syrup-20:00'));

    testWidgets("M1 has today's doses to give, and undoes one", (tester) async {
      final care = await pump(tester, care: withMedicines());
      expect(
        find.text('Micia · 5 ml · alle 08:00, da segnare'),
        findsOneWidget,
      );
      expect(find.text('Micia · 5 ml · alle 20:00'), findsOneWidget);

      await tap(tester, morning);
      expect(care.doses[2].given, isTrue);
      expect(morning, findsNothing);
      expect(evening, findsOneWidget);
      expect(
        find.text(doseDoneText('Sciroppo Finto', '08:00')),
        findsOneWidget,
      );

      await tester.tap(find.text(undoLabel));
      await tester.pumpAndSettle();
      expect(care.doses[2].given, isFalse);
      expect(find.text(doseUndoneText), findsOneWidget);
      expect(morning, findsOneWidget);
    });

    testWidgets('M1 reads again when the app comes back', (tester) async {
      final care = await pump(tester, care: withMedicines());
      expect(morning, findsOneWidget);
      // Given from another phone meanwhile.
      await care.giveDose(care.doses[2], 'dose-z');
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pumpAndSettle();
      expect(morning, findsNothing);
      expect(evening, findsOneWidget);
    });

    testWidgets('two quick taps give one dose, with its "Annulla"', (
      tester,
    ) async {
      final care = await pump(tester, care: withMedicines());
      await tester.tap(morning);
      await tester.tap(morning);
      await tester.pumpAndSettle();
      expect(care.given, 1);
      expect(find.text(undoLabel), findsOneWidget);
    });

    testWidgets('one given meanwhile by somebody else is not given twice', (
      tester,
    ) async {
      final care = await pump(tester, care: withMedicines());
      care
        ..doseError = const PetCareRefused('already_given')
        ..doses[2] = PetDose(
          medicineId: 'medicine-syrup',
          date: DateTime(2031, 12, 28),
          time: '08:00',
          id: 'dose-z',
        );
      await tap(tester, morning);
      expect(find.text('È già segnata.'), findsOneWidget);
      expect(find.text(undoLabel), findsNothing);
      expect(morning, findsNothing);
    });

    testWidgets('M2 lists them, the ones that are over apart', (tester) async {
      await pump(tester, location: petPath('pet-b'), care: withMedicines());
      expect(find.text('5 ml · alle 08:00 e alle 20:00'), findsOneWidget);
      expect(find.text('da aprile\na ottobre'), findsOneWidget);
      expect(find.text('Lozione Finta'), findsNothing);
      await tap(tester, find.text(showOverText(1)));
      expect(find.text('Lozione Finta'), findsOneWidget);
      expect(find.text(showOverText(1)), findsNothing);
    });

    testWidgets('M3 has its own, the ones that are over in the history', (
      tester,
    ) async {
      await pump(
        tester,
        location: petConditionPath('pet-b', 'condition-a'),
        care: withMedicines(),
      );
      expect(find.text('Sciroppo Finto'), findsOneWidget);
      expect(find.text('Compressa Esempio'), findsNothing);
      expect(find.text('Dal 5 set al 30 set · finita'), findsOneWidget);
    });

    testWidgets('its sheet has the last doses, to mark and to undo', (
      tester,
    ) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: withMedicines(),
      );
      await tap(tester, find.text('Sciroppo Finto'));
      expect(find.text('Dal 27 dicembre 2031 al 10 gennaio 2032'), findsOne);
      expect(_inSheet(find.text('Dermatite')), findsOneWidget);
      expect(find.text('Oggi alle 08:00'), findsOneWidget);
      // Not yet.
      expect(find.text('Oggi alle 20:00'), findsNothing);
      expect(find.text('Data da Bruno alle 08:05'), findsOneWidget);

      Finder row(String key) => find.descendant(
        of: find.byKey(ValueKey('dose-$key')),
        matching: find.byType(TextButton),
      );
      await tap(tester, row('2031-12-27-20:00'));
      expect(care.doses[1].given, isTrue);
      await tap(tester, row('2031-12-27-08:00'));
      expect(care.doses[0].given, isFalse);
      expect(find.text('Data da Bruno alle 08:05'), findsNothing);
      expect(find.byType(MedicineSheet), findsOneWidget);
    });

    testWidgets('is suspended, then deleted', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: withMedicines(),
      );
      await tap(tester, find.text('Sciroppo Finto'));
      await tap(tester, find.text(suspendMedicineLabel));
      expect(care.suspended, [('medicine-syrup', true)]);
      expect(find.text('Medicina sospesa'), findsOneWidget);

      await tap(tester, find.text('Compressa Esempio'));
      expect(find.text('5 aprile 2032'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('pet-care-delete')));
      expect(find.text(deleteMedicineText), findsOneWidget);
      await tester.tap(find.text(deleteLabel).last);
      await tester.pumpAndSettle();
      expect(
        care.medicines.map((m) => m.id),
        isNot(contains('medicine-tablet')),
      );
      expect(find.text('Medicina eliminata'), findsOneWidget);
    });

    testWidgets('changes one from its sheet', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: withMedicines(),
      );
      await tap(tester, find.text('Sciroppo Finto'));
      await tap(tester, find.byKey(const ValueKey('medicine-edit')));
      await tester.enterText(
        find.byKey(const ValueKey('medicine-dose')),
        '6 ml',
      );
      await tap(tester, find.widgetWithText(ChoiceChip, 'Sempre'));
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      final saved = care.medicines.last;
      expect(saved.id, 'medicine-syrup');
      expect(saved.version, 1);
      expect(saved.dose, '6 ml');
      expect(saved.times, ['08:00', '20:00']);
      expect(saved.end, isNull);
      expect(saved.conditionId, 'condition-a');
      expect(find.text('Medicina salvata'), findsOneWidget);
    });

    testWidgets('adds one with two times', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-a'),
        care: FakePetCareRepository(),
      );
      await tap(tester, find.text(addMedicineLabel));
      final save = find.byKey(const ValueKey('pet-care-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-name')),
        'Gocce Finte',
      );
      await tap(tester, find.text(addDoseTimeLabel));
      await tester.enterText(find.byType(TextField).last, '0630');
      await tap(tester, find.text('Salva').last);
      expect(find.widgetWithText(InputChip, '06:30'), findsOneWidget);
      await tap(tester, save);
      final saved = care.medicines.single;
      expect(saved.petId, 'pet-a');
      expect(saved.name, 'Gocce Finte');
      expect(saved.dose, isNull);
      expect(saved.times, ['06:30', '08:00']);
      expect(saved.repeat, everyDay);
      expect(saved.start, DateTime(2031, 12, 28));
      expect(saved.notify, isTrue);
    });

    testWidgets('adds one every three weeks, only in some months', (
      tester,
    ) async {
      final care = await pump(
        tester,
        location: petPath('pet-a'),
        care: FakePetCareRepository(),
      );
      await tap(tester, find.text(addMedicineLabel));
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-name')),
        'Compressa Finta',
      );
      await tap(tester, find.widgetWithText(ChoiceChip, 'Altro'));
      expect(find.text('anni'), findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, 'settimane'));
      await tester.enterText(find.byKey(const ValueKey('repeat-every')), '53');
      await tester.pumpAndSettle();
      expect(find.text(repeatErrorText(52)), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('repeat-every')), '3');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Conferma'));
      expect(find.widgetWithText(ChoiceChip, 'Ogni 3 settimane'), findsOne);
      // One time only.
      expect(find.text(addDoseTimeLabel), findsNothing);
      expect(find.text(medicineFirstLabel), findsOneWidget);

      await tap(tester, find.widgetWithText(ChoiceChip, 'Certi mesi'));
      await tap(tester, find.text(fromMonthLabel));
      await tap(tester, find.text('Marzo'));
      await tap(tester, find.byType(Switch));
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      final saved = care.medicines.single;
      expect(saved.repeat, const PetRepeat(3, PetRepeatUnit.week));
      expect(saved.times, ['08:00']);
      expect((saved.fromMonth, saved.toMonth), (3, 12));
      expect(saved.end, isNull);
      expect(saved.notify, isFalse);
    });

    testWidgets('months without a dose are said', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: withMedicines(),
      );
      care.error = const PetCareRefused('medicine_never_given');
      await tap(tester, find.text(addMedicineLabel));
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-name')),
        'Gocce Finte',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('pet-care-save')));
      expect(find.textContaining('non cadrebbe mai una dose'), findsOneWidget);
      expect(find.byType(MedicineFormSheet), findsOneWidget);
    });

    testWidgets('a period needs its last day', (tester) async {
      final care = await pump(
        tester,
        location: petConditionPath('pet-b', 'condition-a'),
        care: withMedicines(),
      );
      await tap(tester, find.text(addMedicineLabel));
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-name')),
        'Gocce Finte',
      );
      await tap(tester, find.widgetWithText(ChoiceChip, 'Dal … al …'));
      final save = find.byKey(const ValueKey('pet-care-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tap(tester, find.text(medicineUntilLabel));
      await tap(tester, find.text('OK'));
      await tap(tester, save);
      expect(care.medicines.last.end, DateTime(2031, 12, 28));
      expect(care.medicines.last.conditionId, 'condition-a');
    });

    testWidgets('a period of some days finds its last one', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-a'),
        care: FakePetCareRepository(),
      );
      await tap(tester, find.text(addMedicineLabel));
      await tester.enterText(
        find.byKey(const ValueKey('pet-care-name')),
        'Gocce Finte',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(ChoiceChip, 'Dal … al …'));
      final days = find.byKey(const ValueKey('medicine-days'));
      final save = find.byKey(const ValueKey('pet-care-save'));
      String written() => tester.widget<TextField>(days).controller!.text;

      await tester.enterText(days, '10');
      await tester.pumpAndSettle();
      // The first day counts.
      expect(find.text('6 gen 2032'), findsOneWidget);
      // Another first day keeps the length.
      await tap(tester, find.text(medicineFromLabel));
      await tester.tap(find.text('27').last);
      await tester.pumpAndSettle();
      await tap(tester, find.text('OK'));
      expect(find.text('5 gen 2032'), findsOneWidget);
      expect(written(), '10');
      // Another last day changes it.
      await tap(tester, find.text(medicineUntilLabel));
      await tester.tap(find.text('8').last);
      await tester.pumpAndSettle();
      await tap(tester, find.text('OK'));
      expect(written(), '13');

      await tester.enterText(days, '0');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(days, '7');
      await tester.pumpAndSettle();
      await tap(tester, save);
      expect(care.medicines.single.start, DateTime(2031, 12, 27));
      expect(care.medicines.single.end, DateTime(2032, 1, 2));
    });

    testWidgets('the doses not read are said', (tester) async {
      final care = await pump(
        tester,
        location: petPath('pet-b'),
        care: withMedicines(),
      );
      care.error = const _NoNetwork();
      await tap(tester, find.text('Sciroppo Finto'));
      expect(find.text(dosesNotReadText), findsOneWidget);
    });
  });
}

/// The network is not there.
class _NoNetwork implements Exception {
  const new();
}
