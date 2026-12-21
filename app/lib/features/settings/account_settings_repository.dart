import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'account_settings_repository.g.dart';

/// The privacy notice read by the signed-in user: its version and when.
typedef NoticeRead = ({String version, DateTime readAt});

/// What the settings read and change about the signed-in account: its name
/// (I2) and the privacy notice it has read (I12).
abstract interface class AccountSettingsRepository {
  /// The privacy notice read, or null when none is.
  Future<NoticeRead?> readNotice();

  /// Saves [name] as the display name of the profile: 1 to 80 characters,
  /// without the spaces around it.
  Future<void> setDisplayName(String name);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
AccountSettingsRepository accountSettingsRepository(Ref ref) =>
    throw StateError(
      'accountSettingsRepositoryProvider must be overridden at startup',
    );

/// Longest display name (`profiles_display_name_length`).
const maxDisplayNameLength = 80;
