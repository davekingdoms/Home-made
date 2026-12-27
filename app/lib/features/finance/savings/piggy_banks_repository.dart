import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'piggy_banks_repository.g.dart';

/// The piggy banks on Supabase (`docs/spec/schema.md`, section 11). Every
/// method throws when Supabase cannot be reached or answers with an error
/// without a key; a refusal with a key comes as an [OpResult].
abstract interface class PiggyBanksRepository {
  /// The own piggy banks, archived ones too, on the day [today].
  Future<PiggyBanksData> read(DateTime today);

  /// A new one ([version] null) with the [id] made on the device, so that
  /// one more try does not make a second one, or the new data of [id]. The
  /// creator is a member of a new one also when missing in [memberIds].
  Future<OpResult> save({
    required String id,
    required String name,
    required List<String> memberIds,
    int? version,
    int? targetCents,
  });

  /// "Archivia" and "Ripristina".
  Future<OpResult> archive({
    required String id,
    required int version,
    required bool archived,
  });

  /// "Accantona" and "Preleva".
  Future<OpResult> saveEntry(PiggyBankEntryDraft entry);

  Future<OpResult> deleteEntry({required String id, required int version});

  /// Puts the saving [lineId] in [bankId], or in none; a movement still to
  /// classify becomes a saving.
  Future<OpResult> linkSaving({required String lineId, String? bankId});
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
PiggyBanksRepository piggyBanksRepository(Ref ref) => throw StateError(
  'piggyBanksRepositoryProvider must be overridden at startup',
);
