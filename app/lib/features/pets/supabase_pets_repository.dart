import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [PetsRepository] on `pets`: the household and the author come from the
/// session (column defaults), a delete sets `deleted_at`.
class SupabasePetsRepository implements PetsRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// The code of a unique violation, here `pets_one_dog_per_household`.
  static const _uniqueViolation = '23505';

  @override
  Future<List<Pet>> read() async {
    final rows = await _client
        .from('pets')
        .select(
          'id, name, species, breed, coat, with_toy, sex, neutered, '
          'birth_date, microchip, vet_name, vet_phone',
        )
        .isFilter('deleted_at', null)
        .order('created_at', ascending: true)
        .order('id', ascending: true)
        .retry(enabled: false);
    return [
      for (final row in rows)
        if (PetSpecies.fromCode(row['species'] as String?) case final species?)
          Pet(
            id: row['id'] as String,
            draft: PetDraft(
              name: row['name'] as String,
              species: species,
              breed: PetBreed.fromCode(row['breed'] as String?),
              coat: PetCoat.fromCode(row['coat'] as String?),
              withToy: row['with_toy'] as bool,
            ),
            details: PetDetails(
              sex: PetSex.fromCode(row['sex'] as String?),
              neutered: row['neutered'] as bool?,
              birthDate: switch (row['birth_date']) {
                final String date => DateTime.parse(date),
                _ => null,
              },
              microchip: row['microchip'] as String?,
              vetName: row['vet_name'] as String?,
              vetPhone: row['vet_phone'] as String?,
            ),
          ),
    ];
  }

  @override
  Future<void> add(PetDraft draft) =>
      _write(() => _client.from('pets').insert(_row(draft)));

  @override
  Future<void> update(String id, PetDraft draft) =>
      _write(() => _client.from('pets').update(_row(draft)).eq('id', id));

  @override
  Future<void> updateDetails(
    String id,
    PetDetails details, {
    required PetDetails before,
  }) async {
    if (details == before) return;
    await _write(
      () => _client
          .from('pets')
          .update({
            if (details.sex != before.sex) 'sex': details.sex?.code,
            if (details.neutered != before.neutered)
              'neutered': details.neutered,
            if (details.birthDate != before.birthDate)
              'birth_date': switch (details.birthDate) {
                final date? => isoDate(date),
                null => null,
              },
            if (details.microchip != before.microchip)
              'microchip': details.microchip,
            if (details.vetName != before.vetName) 'vet_name': details.vetName,
            if (details.vetPhone != before.vetPhone)
              'vet_phone': details.vetPhone,
          })
          .eq('id', id),
    );
  }

  @override
  Future<void> delete(String id) => _client
      .from('pets')
      .update({'deleted_at': DateTime.now().toUtc().toIso8601String()})
      .eq('id', id)
      .retry(enabled: false);

  static Map<String, Object?> _row(PetDraft draft) => {
    'name': draft.name.trim(),
    'species': draft.species.code,
    'breed': draft.breed?.code,
    'coat': draft.coat?.code,
    'with_toy': draft.withToy,
  };

  static Future<void> _write(
    PostgrestFilterBuilder<dynamic> Function() write,
  ) async {
    try {
      await write().retry(enabled: false);
    } on PostgrestException catch (error) {
      if (error.code == _uniqueViolation) throw const SecondDogException();
      rethrow;
    }
  }
}
