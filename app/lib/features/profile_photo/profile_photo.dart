import 'package:flutter/foundation.dart';
import 'package:homemade/design/stored_photo.dart';

/// The columns of `profiles` that tell the photo, for a select.
const profilePhotoColumns = 'avatar_url, avatar_source, avatar_path';

/// Address of the photo shown by [profile], a row with
/// [profilePhotoColumns]; null for the initial of the name.
String? profilePhotoUrl(Map<Object?, Object?> profile) => switch (profile) {
  {'avatar_source': 'initial'} => null,
  {'avatar_source': 'upload', 'avatar_path': final String path} =>
    '$storedPhotoScheme$path',
  {'avatar_url': final String url} => url,
  _ => null,
};

/// What the profile shows (`profiles.avatar_source`).
enum ProfilePhotoSource {
  google,
  upload,
  initial;

  /// The source of the photo at [url], as [profilePhotoUrl] gives it.
  static ProfilePhotoSource of(String? url) => switch (url) {
    null => initial,
    final url when url.startsWith(storedPhotoScheme) => upload,
    _ => google,
  };
}

/// A choice of the sheet "Foto del profilo".
@immutable
sealed class ProfilePhotoChoice {
  const new();

  ProfilePhotoSource get source;
}

/// "Foto di Google": the one at [url].
class GooglePhotoChoice extends ProfilePhotoChoice {
  const new(this.url);

  final String url;

  @override
  ProfilePhotoSource get source => ProfilePhotoSource.google;
}

/// "Foto tua": the JPEG in [bytes], already cropped.
class OwnPhotoChoice extends ProfilePhotoChoice {
  const new(this.bytes);

  final Uint8List bytes;

  @override
  ProfilePhotoSource get source => ProfilePhotoSource.upload;
}

/// "Iniziale": the first letter of the name.
class InitialPhotoChoice extends ProfilePhotoChoice {
  const new();

  @override
  ProfilePhotoSource get source => ProfilePhotoSource.initial;
}
