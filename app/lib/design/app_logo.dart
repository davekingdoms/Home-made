import 'dart:math' as math;

import 'package:homemade/design/cookie.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The logo of the app ([`stile.md`](../../../docs/spec/stile.md), section
/// 13): a house with a door and one lit window, on a cookie in the colours
/// of the palette. The launcher icon has the same drawing, in the fixed
/// colours of the Teal palette (`tools/logo/logo.py`).
class AppLogo extends StatelessWidget {
  const new({
    this.size = defaultSize,
    this.semanticLabel,
    this.onCard = false,
    super.key,
  });

  /// Twice the avatar of the hub.
  static const double defaultSize = AppSizes.hubAvatar * 2;

  final double size;

  /// What the screen reader says; null when the name of the app is already
  /// written next to the logo.
  final String? semanticLabel;

  /// Whether the logo sits on a highlight card: there it is filled with the
  /// subdued accent (`tertiary`, house in `onTertiary`), which stays apart
  /// from `primaryContainer` in both themes; elsewhere with `primary`.
  final bool onCard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: semanticLabel,
      image: semanticLabel != null,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: onCard ? scheme.tertiary : scheme.primary,
            shape: const CookieBorder(),
          ),
          child: CustomPaint(
            painter: LogoHousePainter(
              house: onCard ? scheme.onTertiary : scheme.onPrimary,
              window: casaLight,
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the house of the logo, centred and as wide as 57.5% of its box.
/// The geometry is the one of `tools/logo/logo.py`, in the 108 units of an
/// Android adaptive icon: change both together.
class LogoHousePainter extends CustomPainter {
  const new({required this.house, required this.window});

  /// The colour of the house; the door is cut out of it.
  final Color house;

  /// The colour of the lit window.
  final Color window;

  /// Vertices of the house, clockwise, with the radius of each corner. The
  /// door is a notch in the base with a round top.
  static const List<(Offset, double)> houseVertices = [
    (Offset(54, 30), 5), // ridge
    (Offset(77, 49), 4), // right eave
    (Offset(77, 76), 4.5), // bottom right
    (Offset(49, 76), 0), // door, right foot
    (Offset(49, 62), 5), // door, right top
    (Offset(39, 62), 5), // door, left top
    (Offset(39, 76), 0), // door, left foot
    (Offset(31, 76), 4.5), // bottom left
    (Offset(31, 49), 4), // left eave
  ];

  /// The window, with its corner radius.
  static const Rect windowRect = Rect.fromLTWH(57, 53, 11, 11);
  static const double windowRadius = 2.5;

  /// Centre of the house in the units of the icon.
  static const Offset _centre = Offset(54, 53);

  /// The house in the cookie is 1.25 times as large as in the icon.
  static const double _scale = 1.25;

  static Path roundedPolygon(List<(Offset, double)> vertices) {
    final path = Path();
    final count = vertices.length;
    for (var i = 0; i < count; i++) {
      final (point, radius) = vertices[i];
      if (radius == 0) {
        i == 0
            ? path.moveTo(point.dx, point.dy)
            : path.lineTo(point.dx, point.dy);
        continue;
      }
      final previous = vertices[(i - 1 + count) % count].$1;
      final next = vertices[(i + 1) % count].$1;
      final u = _unit(previous - point);
      final v = _unit(next - point);
      final cosine = (u.dx * v.dx + u.dy * v.dy).clamp(-1.0, 1.0);
      final tangent = radius / math.tan(math.acos(cosine) / 2);
      final start = point + u * tangent;
      final end = point + v * tangent;
      i == 0
          ? path.moveTo(start.dx, start.dy)
          : path.lineTo(start.dx, start.dy);
      path.arcToPoint(end, radius: Radius.circular(radius));
    }
    return path..close();
  }

  static Offset _unit(Offset offset) => offset / offset.distance;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 108 * _scale;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(unit)
      ..translate(-_centre.dx, -_centre.dy)
      ..drawPath(roundedPolygon(houseVertices), Paint()..color = house)
      ..drawRRect(
        RRect.fromRectAndRadius(
          windowRect,
          const Radius.circular(windowRadius),
        ),
        Paint()..color = window,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(LogoHousePainter oldDelegate) =>
      oldDelegate.house != house || oldDelegate.window != window;
}
