import 'dart:async';
import 'dart:developer' as developer;

import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'development_features.g.dart';

/// Key in the `LocalStore` of the features on at the last reading of the
/// account [userId], by name, separated by commas: without network they stay
/// as they were.
String developmentFeaturesKey(String userId) => 'development.features.$userId';

/// The flavor of this build; the tests choose theirs.
@Riverpod(keepAlive: true)
String? buildFlavor(Ref ref) => AppFlavor.current;

/// The features still being built that show in this build: the ones the
/// household turned on, only in the `dev` flavor. In the real app always
/// none, and nothing is read.
///
/// Whatever belongs to one of them (sections, routes, rows, notices) asks
/// here before it shows.
@Riverpod(keepAlive: true)
class DevelopmentFeatures extends _$DevelopmentFeatures {
  /// Account of the features; null without a session and out of `dev`.
  String? _userId;

  /// Grows at every choice and every account: a reading that started before
  /// it is dropped.
  int _changes = 0;

  /// Whether a choice is on its way: the next ones wait for its answer.
  bool _writing = false;

  @override
  Set<DevelopmentFeature> build() {
    _changes++;
    _userId = null;
    if (ref.watch(buildFlavorProvider) != AppFlavor.dev) return const {};
    final auth = ref.watch(authRepositoryProvider);
    // Another account may be of another household.
    void onSession() => ref.invalidateSelf();
    auth.hasSession.addListener(onSession);
    ref.onDispose(() => auth.hasSession.removeListener(onSession));
    final userId = auth.currentUser?.id;
    if (userId == null) return const {};
    _userId = userId;
    unawaited(_restore(userId, _changes));
    return const {};
  }

  Future<void> _restore(String userId, int changes) async {
    try {
      final saved = await ref
          .read(localStoreProvider)
          .read(developmentFeaturesKey(userId));
      if (saved == null || changes != _changes) return;
      state = {
        for (final name in saved.split(',')) ?DevelopmentFeature.fromName(name),
      };
    } on Object catch (error) {
      _log('restore', error);
    }
  }

  /// Reads them again: when the hub comes into view and when I1 opens, as
  /// another member may have changed them. A failure leaves them as they
  /// are; it never throws.
  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null || _writing) return;
    final changes = _changes;
    try {
      final features = await ref
          .read(developmentFeaturesRepositoryProvider)
          .read();
      if (changes != _changes) return;
      // What is read holds over what is still being restored.
      _changes++;
      state = features;
      await _save(userId, features);
    } on Object catch (error) {
      _log('read', error);
    }
  }

  /// Turns [feature] on or off for the whole household, at once on this
  /// device. It throws when the server does not take it, and the feature is
  /// as before. While another choice is on its way nothing happens.
  Future<void> choose(DevelopmentFeature feature, {required bool on}) async {
    final userId = _userId;
    if (userId == null || _writing) return;
    _writing = true;
    final changes = ++_changes;
    final before = state;
    final after = on ? {...before, feature} : ({...before}..remove(feature));
    state = after;
    try {
      await ref
          .read(developmentFeaturesRepositoryProvider)
          .set(feature, on: on);
      await _save(userId, after);
    } on Object catch (error) {
      _log('write', error);
      if (changes == _changes) state = before;
      rethrow;
    } finally {
      _writing = false;
    }
  }

  Future<void> _save(String userId, Set<DevelopmentFeature> features) async {
    try {
      await ref
          .read(localStoreProvider)
          .write(
            developmentFeaturesKey(userId),
            [for (final feature in features) feature.name].join(','),
          );
    } on Object catch (error) {
      _log('save', error);
    }
  }

  static void _log(String step, Object error) => developer.log(
    '$step failed: ${remoteErrorCode(error)}',
    name: 'development',
  );
}
