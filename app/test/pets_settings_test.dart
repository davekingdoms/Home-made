import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/settings/pet_sheet.dart';
import 'package:homemade/features/settings/pets_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// An invented Labrador.
const _fido = Pet(
  id: 'pet-a',
  draft: PetDraft(
    name: 'Fido',
    species: PetSpecies.dog,
    breed: PetBreed.labrador,
    coat: PetCoat.yellow,
  ),
);

/// An invented cat.
const _micia = Pet(
  id: 'pet-b',
  draft: PetDraft(name: 'Micia', species: PetSpecies.cat),
);

void main() {
  group('pets', () {
    test('describe species, breed and coat', () {
      expect(_fido.description, 'Cane · Labrador · Miele');
      expect(_micia.description, 'Gatto');
      expect(
        const Pet(
          id: 'x',
          draft: PetDraft(
            name: 'Rex',
            species: PetSpecies.dog,
            breed: PetBreed.other,
          ),
        ).description,
        'Cane · Altra razza',
      );
      expect(PetBreed.labrador.coats, [
        PetCoat.yellow,
        PetCoat.black,
        PetCoat.chocolate,
      ]);
      expect(PetBreed.other.drawn, isFalse);
    });

    test('count in I4', () {
      expect(petsCountLabel(0), 'Nessuno');
      expect(petsCountLabel(1), '1 animale');
      expect(petsCountLabel(3), '3 animali');
    });

    test('read their codes', () {
      expect(PetSpecies.fromCode('dog'), PetSpecies.dog);
      expect(PetBreed.fromCode('labrador'), PetBreed.labrador);
      expect(PetCoat.fromCode('chocolate'), PetCoat.chocolate);
      expect(PetCoat.fromCode(null), isNull);
      expect(PetSpecies.fromCode('horse'), isNull);
    });
  });

  group('I4', () {
    testWidgets('counts the animals and opens I4.1', (tester) async {
      await pumpApp(
        tester,
        location: '/settings/household',
        pets: FakePetsRepository(pets: [_fido, _micia]),
      );

      expect(find.text('Animali di casa'), findsOneWidget);
      expect(find.text('2 animali'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('household-pets')));
      await tester.pumpAndSettle();
      expect(find.byType(PetsScreen), findsOneWidget);
      expect(find.text('Fido'), findsOneWidget);
    });

    testWidgets('says "Nessuno" without animals', (tester) async {
      await pumpApp(tester, location: '/settings/household');

      expect(find.text('Nessuno'), findsOneWidget);
    });
  });

  group('I4.1', () {
    testWidgets('lists the animals, or says there are none', (tester) async {
      await pumpApp(
        tester,
        location: settingsPetsPath,
        pets: FakePetsRepository(pets: [_fido, _micia]),
      );

      expect(find.text('Fido'), findsOneWidget);
      expect(find.text('Cane · Labrador · Miele'), findsOneWidget);
      expect(find.text('Micia'), findsOneWidget);
      expect(find.text('Gatto'), findsOneWidget);
      expect(find.text(addPetLabel), findsOneWidget);
      expect(find.text(petsNote), findsOneWidget);
      expect(find.text(noPetsText), findsNothing);
    });

    testWidgets('says there are none', (tester) async {
      await pumpApp(tester, location: settingsPetsPath);

      expect(find.text(noPetsText), findsOneWidget);
    });

    testWidgets('adds a Labrador, black', (tester) async {
      final pets = FakePetsRepository();
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
      expect(find.text('Nuovo animale'), findsOneWidget);
      expect(find.text('Mantello'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();
      expect(find.text(emptyPetNameError), findsOneWidget);
      expect(pets.pets, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('pet-name')), ' Fido ');
      await tester.tap(find.byKey(const ValueKey('pet-coat-black')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();

      expect(
        pets.pets.single.draft,
        const PetDraft(
          name: 'Fido',
          species: PetSpecies.dog,
          breed: PetBreed.labrador,
          coat: PetCoat.black,
        ),
      );
      expect(find.text('Animale salvato'), findsOneWidget);
      expect(find.text('Cane · Labrador · Nero'), findsOneWidget);
    });

    testWidgets('gives the Labrador its soft toy, another breed none', (
      tester,
    ) async {
      final pets = FakePetsRepository(pets: [_fido]);
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      Future<void> tapAndSave(Finder choice) async {
        await tester.tap(find.text('Fido'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pumpAndSettle();
        final save = find.byKey(const ValueKey('pet-save'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
      }

      await tapAndSave(find.byKey(const ValueKey('pet-toy')));
      expect(pets.pets.single.draft.withToy, isTrue);

      await tapAndSave(find.text('Altra razza'));
      expect(pets.pets.single.draft.withToy, isFalse);
      expect(pets.pets.single.coat, isNull);
    });

    testWidgets('a dog of another breed has no coat, a cat no breed', (
      tester,
    ) async {
      final pets = FakePetsRepository();
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('pet-name')), 'Rex');
      await tester.tap(find.text('Altra razza'));
      await tester.pumpAndSettle();
      expect(find.text('Mantello'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();
      expect(
        pets.pets.single.draft,
        const PetDraft(
          name: 'Rex',
          species: PetSpecies.dog,
          breed: PetBreed.other,
        ),
      );

      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('pet-name')), 'Micia');
      await tester.tap(find.text('Gatto'));
      await tester.pumpAndSettle();
      expect(find.text('Razza'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();
      expect(
        pets.pets.last.draft,
        const PetDraft(name: 'Micia', species: PetSpecies.cat),
      );
    });

    testWidgets('with a dog in the household "Cane" is off', (tester) async {
      await pumpApp(
        tester,
        location: settingsPetsPath,
        pets: FakePetsRepository(pets: [_fido]),
      );

      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
      expect(find.text(secondDogText), findsOneWidget);
      expect(find.text('Razza'), findsNothing);
      final species = tester.widget<SegmentedButton<PetSpecies>>(
        find.byKey(const ValueKey('pet-species')),
      );
      expect(species.selected, {PetSpecies.cat});
      expect(
        species.segments.firstWhere((s) => s.value == PetSpecies.dog).enabled,
        isFalse,
      );
    });

    testWidgets('a second dog refused by the database stays in the sheet', (
      tester,
    ) async {
      final pets = FakePetsRepository()..error = const SecondDogException();
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('pet-name')), 'Fido');
      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();

      expect(find.text(secondDogText), findsOneWidget);
      expect(find.text('Nuovo animale'), findsOneWidget);
    });

    testWidgets('without the network the save says so', (tester) async {
      final pets = FakePetsRepository()..error = AuthRetryableFetchException();
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      await tester.tap(find.text(addPetLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('pet-name')), 'Fido');
      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();

      expect(find.text(needsConnection), findsOneWidget);
      expect(pets.pets, isEmpty);
    });

    testWidgets('changes the coat and deletes after the confirmation', (
      tester,
    ) async {
      final pets = FakePetsRepository(pets: [_fido, _micia]);
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      await tester.tap(find.text('Fido'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pet-coat-chocolate')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pet-save')));
      await tester.pumpAndSettle();
      expect(pets.pets.first.coat, PetCoat.chocolate);
      expect(find.text('Cane · Labrador · Marrone'), findsOneWidget);

      await tester.tap(find.text('Micia'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pet-delete')));
      await tester.pumpAndSettle();
      expect(find.text('Eliminare Micia?'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(pets.pets, hasLength(2));

      await tester.tap(find.byKey(const ValueKey('pet-delete')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Elimina'),
        ),
      );
      await tester.pumpAndSettle();
      expect(pets.pets.map((pet) => pet.name), ['Fido']);
      expect(find.text('Animale eliminato'), findsOneWidget);
      expect(find.text('Micia'), findsNothing);
    });

    testWidgets('without a reading says why, and retries', (tester) async {
      final pets = FakePetsRepository()
        ..readError = const PostgrestException(message: 'invented');
      await pumpApp(tester, location: settingsPetsPath, pets: pets);

      expect(find.text(petsReadFailed), findsOneWidget);
      pets.readError = null;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(find.text(noPetsText), findsOneWidget);
    });
  });
}
