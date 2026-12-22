import 'package:flutter/foundation.dart';

/// Longest name of an animal (`pets_name_length`).
const maxPetNameLength = 40;

/// The species of an animal (`docs/spec/animali.md`): only dogs have a
/// breed for now.
enum PetSpecies {
  dog('dog', 'Cane'),
  cat('cat', 'Gatto'),
  other('other', 'Altro');

  new(this.code, this.label);

  /// The value of `pets.species`.
  final String code;
  final String label;

  static PetSpecies? fromCode(String? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// The breeds of a dog: each drawn breed has its own coats; any other
/// breed is [other], not drawn and without a coat.
enum PetBreed {
  labrador('labrador', 'Labrador', PetCoat.values),
  other('other', 'Altra razza', []);

  new(this.code, this.label, this.coats);

  /// The value of `pets.breed`.
  final String code;
  final String label;

  /// The coats of the breed, the first the default; none for a breed not
  /// drawn.
  final List<PetCoat> coats;

  bool get drawn => coats.isNotEmpty;

  static PetBreed? fromCode(String? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// The coats of the Labrador, the only drawn breed for now: the yellow,
/// black and liver of the standard.
enum PetCoat {
  yellow('yellow', 'Miele'),
  black('black', 'Nero'),
  chocolate('chocolate', 'Marrone');

  new(this.code, this.label);

  /// The value of `pets.coat`.
  final String code;
  final String label;

  static PetCoat? fromCode(String? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// What an animal is, as the sheet of I4.1 edits it: [breed] only for a
/// dog, [coat] only for a drawn breed.
@immutable
class PetDraft {
  const new({required this.name, required this.species, this.breed, this.coat});

  final String name;
  final PetSpecies species;
  final PetBreed? breed;
  final PetCoat? coat;

  @override
  bool operator ==(Object other) =>
      other is PetDraft &&
      other.name == name &&
      other.species == species &&
      other.breed == breed &&
      other.coat == coat;

  @override
  int get hashCode => Object.hash(name, species, breed, coat);
}

/// An animal of the household, not deleted.
@immutable
class Pet {
  const new({required this.id, required this.draft});

  final String id;
  final PetDraft draft;

  String get name => draft.name;
  PetSpecies get species => draft.species;
  PetBreed? get breed => draft.breed;
  PetCoat? get coat => draft.coat;

  /// "Cane · Labrador · Miele", "Cane · Altra razza", "Gatto".
  String get description => [
    species.label,
    if (breed != null) breed!.label,
    if (coat != null) coat!.label,
  ].join(' · ');
}

/// What "Animali di casa" of I4 says of [count] animals.
String petsCountLabel(int count) => switch (count) {
  0 => 'Nessuno',
  1 => '1 animale',
  _ => '$count animali',
};
