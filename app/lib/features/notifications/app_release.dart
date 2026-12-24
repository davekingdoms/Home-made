import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_release.g.dart';

/// A version of the app ready to install (`app_releases`).
@immutable
class AppRelease {
  const new({required this.build, required this.name, this.url});

  /// The build number of Android: the higher, the newer.
  final int build;

  /// The version people read: "0.7.0".
  final String name;

  /// Where to install it.
  final Uri? url;
}

/// The versions of the app on Supabase.
abstract interface class AppReleaseRepository {
  /// The latest version; null without any. It throws when Supabase cannot
  /// be reached or answers with an error.
  Future<AppRelease?> readLatest();
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
AppReleaseRepository appReleaseRepository(Ref ref) => throw StateError(
  'appReleaseRepositoryProvider must be overridden at startup',
);

/// The newer version the hub tells about (`docs/spec/hub.md`): the latest
/// one, when it is newer than this build and not hidden with "×" on this
/// device; otherwise null.
@Riverpod(keepAlive: true)
class NewAppRelease extends _$NewAppRelease {
  /// Key in the [LocalStore] of the build number hidden with "×".
  static const dismissedKey = 'app_release.dismissed';

  /// Longest wait for an answer, as for the numbers of the hub.
  static const timeout = Duration(seconds: 8);

  @override
  AppRelease? build() => null;

  /// Reads the latest version; without an answer what shows stays. It never
  /// throws.
  Future<void> refresh() async {
    try {
      final own = await ref.read(systemSettingsProvider).appBuild();
      if (own == null) return;
      final latest = await ref
          .read(appReleaseRepositoryProvider)
          .readLatest()
          .timeout(timeout);
      final hidden = await _hidden();
      if (!ref.mounted) return;
      final news =
          latest != null && latest.build > own && latest.build > hidden;
      state = news ? latest : null;
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'release');
    }
  }

  /// Hides the version that shows, until the next one.
  Future<void> dismiss() async {
    final release = state;
    if (release == null) return;
    state = null;
    await ref.read(localStoreProvider).write(dismissedKey, '${release.build}');
  }

  Future<int> _hidden() async {
    final saved = await ref.read(localStoreProvider).read(dismissedKey);
    return int.tryParse(saved ?? '') ?? 0;
  }
}
