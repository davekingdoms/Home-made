import 'package:homemade/design/cookie.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Photo of an account on a cookie, or the first letter of its name without
/// one, or when it does not load.
class AccountPhoto extends StatelessWidget {
  const new({
    required this.name,
    required this.url,
    this.size = AppSizes.hubAvatar,
    this.style,
    super.key,
  });

  final String name;
  final String? url;
  final double size;

  /// Style of the letter; see [CookieAvatar.style].
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final initials = CookieAvatar(name: name, size: size, style: style);
    final url = this.url;
    if (url == null) return initials;
    return ExcludeSemantics(
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: CookieBorder()),
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => initials,
        ),
      ),
    );
  }
}
