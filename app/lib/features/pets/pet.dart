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
/// dog, [coat] and [withToy] only for a drawn breed.
@immutable
class PetDraft {
  const new({
    required this.name,
    required this.species,
    this.breed,
    this.coat,
    this.withToy = false,
  });

  final String name;
  final PetSpecies species;
  final PetBreed? breed;
  final PetCoat? coat;

  /// Whether the dog of the hub house has a soft toy in its mouth.
  final bool withToy;

  @override
  bool operator ==(Object other) =>
      other is PetDraft &&
      other.name == name &&
      other.species == species &&
      other.breed == breed &&
      other.coat == coat &&
      other.withToy == withToy;

  @override
  int get hashCode => Object.hash(name, species, breed, coat, withToy);
}

/// The sex of an animal, with what neutering is called.
enum PetSex {
  female('female', 'Femmina', 'Sterilizzata'),
  male('male', 'Maschio', 'Castrato');

  new(this.code, this.label, this.neuteredLabel);

  /// The value of `sex` in the database.
  final String code;
  final String label;
  final String neuteredLabel;

  static PetSex? fromCode(String? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// The optional details of an animal, the sheet "Dati" of M2.
@immutable
class PetDetails {
  const new({
    this.sex,
    this.neutered,
    this.birthDate,
    this.microchip,
    this.vetName,
    this.vetPhone,
  });

  final PetSex? sex;

  /// Null when it is not known.
  final bool? neutered;
  final DateTime? birthDate;

  /// 15 digits.
  final String? microchip;
  final String? vetName;
  final String? vetPhone;

  /// Whether the heats are kept: a female, not known as neutered.
  bool get hasHeats => sex == PetSex.female && !(neutered ?? false);

  @override
  bool operator ==(Object other) =>
      other is PetDetails &&
      other.sex == sex &&
      other.neutered == neutered &&
      other.birthDate == birthDate &&
      other.microchip == microchip &&
      other.vetName == vetName &&
      other.vetPhone == vetPhone;

  @override
  int get hashCode =>
      Object.hash(sex, neutered, birthDate, microchip, vetName, vetPhone);
}

/// An animal of the household, not deleted.
@immutable
class Pet {
  const new({
    required this.id,
    required this.draft,
    this.details = const PetDetails(),
  });

  final String id;
  final PetDraft draft;
  final PetDetails details;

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

  /// [description] with the sex and the age on [today], when they are known:
  /// "Cane · Labrador · Miele · Maschio · 4 anni".
  String describedOn(DateTime today) => [
    description,
    ?details.sex?.label,
    if (details.birthDate case final birth?) petAge(birth, today),
  ].join(' · ');
}

/// The age on [today] of an animal born on [birth]: "4 anni", "7 mesi",
/// "meno di un mese".
String petAge(DateTime birth, DateTime today) {
  var months = (today.year - birth.year) * 12 + today.month - birth.month;
  if (today.day < birth.day) months--;
  return switch (months) {
    < 1 => 'meno di un mese',
    1 => '1 mese',
    < 12 => '$months mesi',
    < 24 => '1 anno',
    _ => '${months ~/ 12} anni',
  };
}

/// What "Animali di casa" of I4 says of [count] animals.
String petsCountLabel(int count) => switch (count) {
  0 => 'Nessuno',
  1 => '1 animale',
  _ => '$count animali',
};
