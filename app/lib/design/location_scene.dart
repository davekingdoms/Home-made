import 'dart:math' as math;

import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The scene of A11 (`docs/spec/accesso.md`, section 9): a house on a hill
/// under the night sky, with the moon, the stars and a pin above the roof.
/// Always the night of the house colours, in the light theme too, and still:
/// no animation. Hidden from the screen reader.
///
/// The scene is [sceneSize] and stays that size, centred; a wider box
/// stretches the sky and the hill to its width and spreads the stars in
/// proportion. A narrower one shrinks the scene to fit.
class LocationScene extends StatelessWidget {
  const new({required this.colors, super.key});

  /// The house colours at night, sky included.
  final CasaColors colors;

  /// Size of the scene, in dp.
  static const sceneSize = Size(358, 200);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.hubCard),
      child: SizedBox(
        height: sceneSize.height,
        width: double.infinity,
        child: CustomPaint(painter: LocationScenePainter(colors)),
      ),
    ),
  );
}

/// Paints [LocationScene].
class LocationScenePainter extends CustomPainter {
  new(this.colors);

  final CasaColors colors;

  /// Stars of the scene: centre and radius, on [LocationScene.sceneSize].
  static const List<(Offset, double)> _stars = [
    (Offset(38, 34), 1.6),
    (Offset(84, 62), 1.2),
    (Offset(120, 24), 1.8),
    (Offset(236, 30), 1.2),
    (Offset(250, 88), 1.4),
    (Offset(62, 104), 1.2),
    (Offset(318, 112), 1.6),
    (Offset(150, 70), 1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const scene = LocationScene.sceneSize;
    final sky = colors.nightSky;
    final stars = colors[CasaRole.stelle];
    Paint fill(Color color) => Paint()..color = color;

    // Sky, the whole box.
    canvas.drawRect(Offset.zero & size, fill(sky));

    // Stars, spread in proportion to the width.
    final spread = size.width / scene.width;
    final scale = math.min(1, spread).toDouble();
    for (final (centre, radius) in _stars) {
      canvas.drawCircle(
        Offset(centre.dx * spread, centre.dy * scale),
        radius * scale,
        fill(stars),
      );
    }

    // Hill, as wide as the box.
    final hill = Path()
      ..moveTo(0, 170 * scale)
      ..quadraticBezierTo(size.width / 2, 136 * scale, size.width, 170 * scale)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..drawPath(hill, fill(colors[CasaRole.terra]))
      // The rest of the scene, at its size and centred.
      ..save()
      ..translate((size.width - scene.width * scale) / 2, 0)
      ..scale(scale)
      // Moon: a disc cut by a second one in the colour of the sky.
      ..drawCircle(const Offset(292, 50), 20, fill(stars))
      ..drawCircle(const Offset(301, 43), 18, fill(sky))
      // House: wall, roof, window, door.
      ..drawRect(
        const Rect.fromLTWH(139, 114, 80, 54),
        fill(colors[CasaRole.muro]),
      )
      ..drawPath(
        Path()
          ..moveTo(129, 118)
          ..lineTo(179, 80)
          ..lineTo(229, 118)
          ..close(),
        fill(colors[CasaRole.tetto]),
      )
      ..drawRRect(
        RRect.fromLTRBR(152, 128, 172, 146, const Radius.circular(3)),
        fill(colors[CasaRole.vetroAcceso]),
      )
      ..drawRRect(
        RRect.fromLTRBR(188, 136, 206, 168, const Radius.circular(3)),
        fill(colors[CasaRole.porta]),
      )
      // Pin above the roof, with its hole.
      ..drawPath(
        Path()
          ..moveTo(179, 20)
          ..relativeCubicTo(-9.4, 0, -17, 7.6, -17, 17)
          ..relativeCubicTo(0, 12.7, 17, 31, 17, 31)
          ..relativeCubicTo(0, 0, 17, -18.3, 17, -31)
          ..relativeCubicTo(0, -9.4, -7.6, -17, -17, -17)
          ..close(),
        fill(colors[CasaRole.accento]),
      )
      ..drawCircle(const Offset(179, 37), 6, fill(colors[CasaRole.tettoOmbra]))
      ..restore();
  }

  @override
  bool shouldRepaint(LocationScenePainter oldDelegate) =>
      oldDelegate.colors != colors;
}
