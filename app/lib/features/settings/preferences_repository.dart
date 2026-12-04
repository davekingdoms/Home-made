import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'preferences_repository.g.dart';

/// `user_settings.preferences` of an account, with the version of its row.
typedef AccountPreferences = ({Map<String, Object?> values, int version});

/// The preferences of the signed-in user on Supabase.
///
/// Every call throws when Supabase cannot be reached or answers with an
/// error.
abstract interface class PreferencesRepository {
  /// The preferences of the account [userId]; null without settings.
  Future<AccountPreferences?> readAccount(String userId);

  /// The preferences of the device [deviceId], which win over the ones of
  /// the account; empty without its row.
  Future<Map<String, Object?>> readDevice(String deviceId);

  /// Writes [values] as the preferences of [userId], if its row is still at
  /// [version]. False when it is not: nothing is written.
  Future<bool> writeAccount(
    String userId,
    Map<String, Object?> values, {
    required int version,
  });
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
PreferencesRepository preferencesRepository(Ref ref) => throw StateError(
  'preferencesRepositoryProvider must be overridden at startup',
);
