import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:homemade/design/hub_house_model.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A star: its centre and its radius.
typedef HubStar = ({Offset center, double radius});

/// A tree on the hill: where it is on the width and the radius of its crown.
typedef HubFarTree = ({double x, double radius});

/// Where everything of the hub house goes on a card, in dp
/// (`docs/spec/stile.md`, section 9.1): the house scaled to fit, the moon,
/// the stars, the tufts of grass and the far trees.
///
/// Stars, tufts and far trees are placed by a generator that starts from the
/// size of the card: the same size always gives the same scene.
class HubHouseScene {
  factory of(Size size) {
    final (scale, origin) = _placeHouse(size);
    final moonRadius = 13 * math.max(1, size.shortestSide / 406).toDouble();
    final moon = Offset(size.width * 0.74, math.max(40, size.height * 0.11));
    double x(double model) => origin.dx + model * scale;
    double y(double model) => origin.dy + model * scale;
    final random = _Mulberry32(size.width.round() * 7919 + size.height.round());
    return HubHouseScene._(
      size: size,
      scale: scale,
      origin: origin,
      moon: moon,
      moonRadius: moonRadius,
      stars: _placeStars(random, size, y(_hill), moon, moonRadius),
      tufts: _placeTufts(
        random,
        size,
        lawn: y(_lawn),
        house: Rect.fromLTRB(
          x(HubHouseModel.bodyLeft),
          double.negativeInfinity,
          x(HubHouseModel.bodyRight),
          y(10),
        ),
      ),
      farTrees: _placeFarTrees(
        random,
        size,
        scale: scale,
        left: x(HubHouseModel.bodyLeft - 30),
        right: x(HubHouseModel.bodyRight + 40),
      ),
    );
  }

  const new _({
    required this.size,
    required this.scale,
    required this.origin,
    required this.moon,
    required this.moonRadius,
    required this.stars,
    required this.tufts,
    required this.farTrees,
  });

  /// Size of the card.
  final Size size;

  /// Scale of the house.
  final double scale;

  /// Where the origin of the model falls on the card.
  final Offset origin;

  final Offset moon;
  final double moonRadius;
  final List<HubStar> stars;
  final List<Offset> tufts;
  final List<HubFarTree> farTrees;

  /// Heights of the model where the hill, the lawn and the front strip of
  /// the ground start, and where the tufts do.
  static const double _hill = -62;
  static const double _meadow = -36;
  static const double _frontStrip = 14;
  static const double _lawn = -20;

  /// Room on the two sides of the house.
  static const double _sideRoom = 168;

  /// Scale of the tufts, which follows the house up to a point.
  double get tuftScale => scale.clamp(0.8, 1.6);

  /// The point of the card of a point of the drawing of the model.
  Offset place(Offset model) => origin + model * scale;

  /// Where the label of the studio hooks on, outside the room: its right
  /// side and the middle of its height.
  Offset get studioLabelAnchor =>
      place(HubHouseModel.studioLabelAnchor).translate(-8, 0);

  /// The part of the card that opens the studio.
  Rect get studioZone {
    final room = HubRoom.studio.bounds;
    final topLeft = place(room.topLeft);
    final bottomRight = place(room.bottomRight);
    return Rect.fromLTRB(
      topLeft.dx - 6,
      topLeft.dy,
      bottomRight.dx,
      bottomRight.dy,
    );
  }

  static (double, Offset) _placeHouse(Size size) {
    final house = HubHouseModel.bounds;
    final left = HubHouseModel.bodyLeft;
    final right = HubHouseModel.bodyRight;
    final scale = math.max<double>(
      0,
      math.min(
        (size.width - _sideRoom) / (right - left),
        size.height * 0.74 / house.height,
      ),
    );
    return (
      scale,
      Offset(
        size.width / 2 - (left + right) / 2 * scale,
        size.height - size.height * 0.07 - house.bottom * scale,
      ),
    );
  }

  /// Stars above the hill and away from the moon, as dense on any card.
  static List<HubStar> _placeStars(
    _Mulberry32 random,
    Size size,
    double hill,
    Offset moon,
    double moonRadius,
  ) {
    const radii = [1.1, 1.2, 1.3, 1.4, 1.6];
    final count = (size.width * hill / 7000).floor();
    final stars = <HubStar>[];
    for (var i = 0; i < 4000 && stars.length < count; i++) {
      final center = Offset(
        random.between(10, size.width - 10),
        random.between(10, hill - 12),
      );
      if ((center - moon).distance < moonRadius + 18) continue;
      if (stars.any((star) => (star.center - center).distance < 30)) continue;
      stars.add((center: center, radius: random.oneOf(radii)));
    }
    return stars;
  }

  /// Tufts on the lawn, out of [house], as dense on any card.
  static List<Offset> _placeTufts(
    _Mulberry32 random,
    Size size, {
    required double lawn,
    required Rect house,
  }) {
    final count = (size.width * (size.height - lawn) / 2600).floor();
    final tufts = <Offset>[];
    for (var i = 0; i < 4000 && tufts.length < count; i++) {
      final tuft = Offset(
        random.between(8, size.width - 8),
        random.between(lawn + 6, size.height - 6),
      );
      if (tuft.dx > house.left &&
          tuft.dx < house.right &&
          tuft.dy < house.bottom) {
        continue;
      }
      if (tufts.any((other) => (other - tuft).distance < 26)) continue;
      tufts.add(tuft);
    }
    return tufts;
  }

  /// Trees on the hill, on the two sides of the house.
  static List<HubFarTree> _placeFarTrees(
    _Mulberry32 random,
    Size size, {
    required double scale,
    required double left,
    required double right,
  }) {
    final count = math.max(2, (size.width / 130).floor());
    final trees = <HubFarTree>[];
    for (var i = 0; i < 2000 && trees.length < count; i++) {
      final x = random.between(14, size.width - 14);
      if (x > left && x < right) continue;
      if (trees.any((tree) => (tree.x - x).abs() < 44)) continue;
      trees.add((x: x, radius: random.between(5, 8) * math.max(0.8, scale)));
    }
    return trees;
  }

  /// Where the sun is at [time] (section 9.4): by day where the moon is at
  /// night; at dawn on the left and at sunset on the right, lower, and above
  /// the roof.
  Offset sunAt(CasaTime time) {
    if (!time.isTwilight) return moon;
    final roof = place(HubHouseModel.bounds.topLeft).dy - moonRadius * 2.4;
    return Offset(
      size.width * (time == CasaTime.dawn ? 0.26 : 0.74),
      math.max(moon.dy, math.min(size.height * 0.36, roof)),
    );
  }

  void paint(Canvas canvas, CasaColors colors) {
    _paintSky(canvas, colors);
    if (colors.time == CasaTime.night) {
      _paintStarsAndMoon(canvas, colors);
    } else {
      _paintSun(canvas, colors);
    }
    _paintGround(canvas, colors);
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    for (final shape in HubHouseModel.shapes) {
      shape.paint(canvas, colors);
    }
    canvas.restore();
  }

  /// The sky is drawn 358 × 300 and covers the card, centred.
  void _paintSky(Canvas canvas, CasaColors colors) {
    const sky = Rect.fromLTWH(0, 0, 358, 300);
    final cover = math.max(size.width / sky.width, size.height / sky.height);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(
        (size.width - sky.width * cover) / 2,
        (size.height - sky.height * cover) / 2,
      )
      ..scale(cover)
      ..drawRect(
        sky,
        Paint()
          ..shader = ui.Gradient.linear(sky.topLeft, sky.bottomLeft, [
            colors.sky.top,
            colors.sky.bottom,
          ]),
      );
    final bands = colors.sky.bandOpacity;
    void band(double x, double y, Offset pivot, Color color) => canvas
      ..save()
      ..translate(pivot.dx, pivot.dy)
      ..rotate(math.pi / 4)
      ..translate(-pivot.dx, -pivot.dy)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, 130, 560),
          const Radius.circular(65),
        ),
        Paint()..color = color,
      )
      ..restore();
    band(
      150,
      -200,
      const Offset(215, 80),
      colors.sky.band1.withValues(alpha: bands),
    );
    band(
      250,
      -120,
      const Offset(315, 160),
      colors.sky.band2.withValues(alpha: 0.7 * bands),
    );
    canvas.restore();
  }

  void _paintStarsAndMoon(Canvas canvas, CasaColors colors) {
    final starPaint = Paint()..color = colors[CasaRole.stelle];
    for (final star in stars) {
      canvas.drawCircle(star.center, star.radius, starPaint);
    }
    // A disc cut by a second one in the colour of the band behind it.
    canvas
      ..drawCircle(moon, moonRadius, Paint()..color = colors[CasaRole.accento])
      ..drawCircle(
        moon.translate(moonRadius * 0.46, -moonRadius * 0.38),
        moonRadius * 0.85,
        Paint()..color = colors.sky.band1,
      );
  }

  /// The sun with two halos and, when it is low, an orange glow on the
  /// horizon.
  void _paintSun(Canvas canvas, CasaColors colors) {
    final sun = sunAt(colors.time);
    if (colors.time.isTwilight) {
      final horizon = Offset(sun.dx, origin.dy + _hill * scale);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(horizon, size.longestSide * 0.9, [
            casaSunsetSky.withValues(alpha: _horizonGlow),
            casaSunsetSky.withValues(alpha: 0),
          ]),
      );
    }
    canvas
      ..drawCircle(
        sun,
        moonRadius * 2.1,
        Paint()..color = colors.sun.withValues(alpha: 0.18),
      )
      ..drawCircle(
        sun,
        moonRadius * 1.45,
        Paint()..color = colors.sun.withValues(alpha: 0.22),
      )
      ..drawCircle(sun, moonRadius, Paint()..color = colors.sun);
  }

  /// Opacity of the orange glow on the horizon at dawn and sunset.
  static const double _horizonGlow = 0.34;

  void _paintGround(Canvas canvas, CasaColors colors) {
    double y(double model) => origin.dy + model * scale;
    final width = size.width;

    _paintWave(
      canvas,
      colors[CasaRole.collina],
      y: y(_hill),
      amplitude: 4 * scale,
      phase: 0.3,
      period: width * 0.9,
    );
    for (final tree in farTrees) {
      final r = tree.radius;
      final base =
          y(_hill) +
          4 * scale * math.sin(2 * math.pi * tree.x / (width * 0.9) + 0.3) +
          2 * scale;
      canvas
        ..drawLine(
          Offset(tree.x, base),
          Offset(tree.x, base - r * 1.6),
          Paint()
            ..color = colors[CasaRole.mobileScuro]
            ..strokeWidth = math.max(1.5, r / 4),
        )
        ..drawCircle(
          Offset(tree.x, base - r * 1.9),
          r,
          Paint()..color = colors[CasaRole.pianta],
        );
    }
    _paintWave(
      canvas,
      colors[CasaRole.terra],
      y: y(_meadow),
      amplitude: 3 * scale,
      phase: 1.7,
      period: width * 1.1,
    );
    _paintWave(
      canvas,
      colors[CasaRole.terraFronte].withValues(alpha: 0.6),
      y: y(_frontStrip),
      amplitude: 2 * scale,
      phase: 0.9,
      period: width * 1.3,
    );

    final ts = tuftScale;
    final grass = Paint()
      ..style = PaintingStyle.stroke
      ..color = colors[CasaRole.verdeLuce]
      ..strokeWidth = 1.6 * ts
      ..strokeCap = StrokeCap.round;
    for (final tuft in tufts) {
      canvas.drawPath(
        Path()
          ..moveTo(tuft.dx - 2 * ts, tuft.dy)
          ..relativeLineTo(2 * ts, -6 * ts)
          ..relativeLineTo(2 * ts, 6 * ts),
        grass,
      );
    }
  }

  /// The ground from a wave of 49 points down to the bottom of the card.
  void _paintWave(
    Canvas canvas,
    Color color, {
    required double y,
    required double amplitude,
    required double phase,
    required double period,
  }) {
    final points = [
      for (final x in [for (var i = 0; i <= 48; i++) size.width * i / 48])
        Offset(x, y + amplitude * math.sin(2 * math.pi * x / period + phase)),
      Offset(size.width, size.height),
      Offset(0, size.height),
    ];
    canvas.drawPath(Path()..addPolygon(points, true), Paint()..color = color);
  }
}

/// Paints a [HubHouseScene].
class HubHousePainter extends CustomPainter {
  new(this.scene, this.colors);

  final HubHouseScene scene;
  final CasaColors colors;

  @override
  void paint(Canvas canvas, Size size) => scene.paint(canvas, colors);

  @override
  bool shouldRepaint(HubHousePainter oldDelegate) =>
      oldDelegate.scene.size != scene.size || oldDelegate.colors != colors;
}

/// A small generator of pseudo-random numbers (mulberry32), which gives the
/// same numbers on every device, unlike the one of `dart:math`.
class _Mulberry32 {
  new(int seed) : _state = seed & _mask;

  static const int _mask = 0xFFFFFFFF;

  int _state;

  /// A number from 0 to 1, 1 excluded.
  double next() {
    _state = (_state + 0x6D2B79F5) & _mask;
    var t = _state;
    t = ((t ^ (t >> 15)) * (t | 1)) & _mask;
    t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & _mask)) & _mask;
    return (t ^ (t >> 14)) / 0x100000000;
  }

  double between(double from, double to) => from + (to - from) * next();

  T oneOf<T>(List<T> values) => values[(next() * values.length).floor()];
}
