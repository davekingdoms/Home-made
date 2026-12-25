import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/profile_photo/profile_photo_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Bucket of the photos: private, a folder for each account.
const _bucket = 'avatars';

/// Deletes the photos of [userId], except the one at [keep].
Future<void> deleteOwnPhotos(
  SupabaseClient client,
  String userId, {
  String? keep,
}) async {
  final files = client.storage.from(_bucket);
  final paths = [
    for (final file in await files.list(path: userId)) '$userId/${file.name}',
  ]..remove(keep);
  if (paths.isNotEmpty) await files.remove(paths);
}

/// As [deleteOwnPhotos], after a choice is saved: a failure does not undo it,
/// and the next choice tries again.
Future<void> deleteUnusedPhotos(
  SupabaseClient client,
  String userId, {
  required String? keep,
}) async {
  try {
    await deleteOwnPhotos(client, userId, keep: keep);
  } on Object catch (error) {
    developer.log(
      'delete old photos failed: ${remoteErrorCode(error)}',
      name: 'photo',
    );
  }
}

/// [ProfilePhotoRepository] on `profiles` and on the bucket `avatars`,
/// under the policies of the signed-in user.
class SupabaseProfilePhotoRepository implements ProfilePhotoRepository {
  new(this._client);

  final SupabaseClient _client;

  /// The last save, ended or not.
  Future<void> _saving = Future.value();

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw StateError('no signed-in user');
    return id;
  }

  @override
  Future<String> upload(Uint8List jpeg) async {
    final path = '$_userId/${const Uuid().v4()}.jpg';
    await _client.storage
        .from(_bucket)
        .uploadBinary(
          path,
          jpeg,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return path;
  }

  @override
  Future<void> save(ProfilePhotoChoice choice) {
    // One at a time: the files that one deletes are not those of the next.
    final saved = _saving.then((_) => _save(choice));
    _saving = saved.then((_) {}, onError: (_) {});
    return saved;
  }

  Future<void> _save(ProfilePhotoChoice choice) async {
    final userId = _userId;
    final path = switch (choice) {
      OwnPhotoChoice(:final bytes) => await upload(bytes),
      _ => null,
    };
    await _client
        .from('profiles')
        .update({
          'avatar_source': choice.source.name,
          'avatar_path': path,
          if (choice case GooglePhotoChoice(:final url)) 'avatar_url': url,
        })
        .eq('id', userId);
    await deleteUnusedPhotos(_client, userId, keep: path);
  }

  @override
  Future<Uint8List> download(String path) =>
      _client.storage.from(_bucket).download(path);
}
