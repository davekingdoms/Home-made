import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'development_feature.g.dart';

/// What is still being built, off until someone in the household turns it on
/// in I1 of a `dev` build (`docs/spec/impostazioni.md`, "In sviluppo"). A
/// feature leaves this list when it is ready for everyone.
enum DevelopmentFeature {
  pets('Animali', 'Vaccini, visite e promemoria');

  new(this.title, this.description);

  final String title;
  final String description;

  /// The feature called [name], the one of `development_features`; null for
  /// one this version does not know.
  static DevelopmentFeature? fromName(String? name) =>
      values.where((feature) => feature.name == name).firstOrNull;
}

/// The features the household turned on (`development_features`): one choice
/// for all its members. Every call throws when Supabase cannot be reached or
/// answers with an error.
abstract interface class DevelopmentFeaturesRepository {
  Future<Set<DevelopmentFeature>> read();

  /// Turns [feature] on or off for every member of the household.
  Future<void> set(DevelopmentFeature feature, {required bool on});
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
DevelopmentFeaturesRepository developmentFeaturesRepository(Ref ref) =>
    throw StateError(
      'developmentFeaturesRepositoryProvider must be overridden at startup',
    );
