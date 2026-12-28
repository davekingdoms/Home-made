import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pets_repository.g.dart';

/// Why a save of an animal was refused by the database: a second dog in the
/// household (`pets_one_dog_per_household`).
class SecondDogException implements Exception {
  const new();
}

/// The animals of the household (`pets`, `docs/spec/animali.md`): every
/// active member reads and changes them. Every call throws when Supabase
/// cannot be reached or answers with an error.
abstract interface class PetsRepository {
  /// The animals not deleted, in the order they were added.
  Future<List<Pet>> read();

  /// Adds [draft] to the household of the signed-in user. It throws
  /// [SecondDogException] for a second dog.
  Future<void> add(PetDraft draft);

  /// Changes the animal [id] to [draft]. It throws [SecondDogException] for
  /// a second dog.
  Future<void> update(String id, PetDraft draft);

  /// Changes the details of the animal [id] that differ in [details] from
  /// [before], what the user saw: the others may have changed meanwhile.
  Future<void> updateDetails(
    String id,
    PetDetails details, {
    required PetDetails before,
  });

  /// Deletes the animal [id], logically.
  Future<void> delete(String id);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
PetsRepository petsRepository(Ref ref) =>
    throw StateError('petsRepositoryProvider must be overridden at startup');

/// The last reading of [PetsRepository.read]: I4 and I4.1 read it again
/// each time they open, and show the last one meanwhile. It is dropped when
/// the session changes: another account may be of another household.
@riverpod
Future<List<Pet>> pets(Ref ref) {
  final kept = ref.keepAlive();
  final session = ref.watch(authRepositoryProvider).hasSession
    ..addListener(kept.close);
  ref.onDispose(() => session.removeListener(kept.close));
  return ref.watch(petsRepositoryProvider).read();
}
