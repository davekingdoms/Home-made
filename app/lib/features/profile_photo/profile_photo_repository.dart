import 'package:flutter/foundation.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_photo_repository.g.dart';

/// The photo of the profile of the signed-in user, and the files of the
/// photos it can see.
abstract interface class ProfilePhotoRepository {
  /// Uploads [jpeg] as a new file of the user, not shown yet; its path.
  Future<String> upload(Uint8List jpeg);

  /// Shows [choice] on the profile, then deletes the files no longer shown.
  /// A deletion that fails does not fail the choice: the next one tries
  /// again.
  Future<void> save(ProfilePhotoChoice choice);

  /// The file at [path], of the user or of a member of the household.
  Future<Uint8List> download(String path);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
ProfilePhotoRepository profilePhotoRepository(Ref ref) => throw StateError(
  'profilePhotoRepositoryProvider must be overridden at startup',
);
