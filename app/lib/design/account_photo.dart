import 'dart:typed_data';

import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/stored_photo.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Photo of an account on a cookie, or the first letter of its name without
/// one, or when it does not load.
class AccountPhoto extends StatelessWidget {
  const new({
    required this.name,
    required this.url,
    this.bytes,
    this.size = AppSizes.hubAvatar,
    this.style,
    super.key,
  });

  final String name;

  /// Address of the photo: a web page, or a file of the app
  /// ([storedPhotoScheme]).
  final String? url;

  /// A photo chosen on the device, in place of [url].
  final Uint8List? bytes;

  final double size;

  /// Style of the letter; see [CookieAvatar.style].
  final TextStyle? style;

  ImageProvider? _image(BuildContext context) {
    if (bytes case final bytes?) return MemoryImage(bytes);
    final url = this.url;
    if (url == null) return null;
    if (!url.startsWith(storedPhotoScheme)) return NetworkImage(url);
    final load = StoredPhotos.maybeOf(context);
    return load == null
        ? null
        : StoredPhoto(url.substring(storedPhotoScheme.length), load);
  }

  @override
  Widget build(BuildContext context) {
    final initials = CookieAvatar(name: name, size: size, style: style);
    final image = _image(context);
    if (image == null) return initials;
    return ExcludeSemantics(
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: CookieBorder()),
        child: Image(
          image: image,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => initials,
        ),
      ),
    );
  }
}
