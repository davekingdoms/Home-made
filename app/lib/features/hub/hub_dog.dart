import 'package:homemade/design/pet_sprite.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hub_dog.g.dart';

/// The walk of [pet] in the hub house, if it has one: today only the
/// Labrador, in its three coats, with or without its soft toy
/// (`docs/spec/animali.md`, section 1).
PetSprite? petSpriteOf(Pet pet) => switch ((pet.breed, pet.coat)) {
  (PetBreed.labrador, PetCoat.yellow) =>
    pet.draft.withToy ? PetSprite.labradorYellowToy : PetSprite.labradorYellow,
  (PetBreed.labrador, PetCoat.black) =>
    pet.draft.withToy ? PetSprite.labradorBlackToy : PetSprite.labradorBlack,
  (PetBreed.labrador, PetCoat.chocolate) =>
    pet.draft.withToy
        ? PetSprite.labradorChocolateToy
        : PetSprite.labradorChocolate,
  _ => null,
};

/// The dog that walks in the hub house: the one of the household, if it has
/// a walk. It comes from the last reading of the animals; without one, no
/// dog.
@riverpod
PetSprite? hubDog(Ref ref) {
  final pets = ref.watch(petsProvider).value ?? const <Pet>[];
  for (final pet in pets) {
    final sprite = petSpriteOf(pet);
    if (sprite != null) return sprite;
  }
  return null;
}
