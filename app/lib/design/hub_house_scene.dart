import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:homemade/design/hub_house_model.dart';
import 'package:homemade/design/pet_sprite.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A star: its centre and its radius.
typedef HubStar = ({Offset center, double radius});

/// A tree on the hill: where it is on the width and the radius of its crown.
typedef HubFarTree = ({double x, double radius});

/// The dog of the house at a moment of its walk (section 9.1).
@immutable
class HubDogStep {
  const new({
    required this.sprite,
    required this.frame,
    required this.position,
    required this.leftToRight,
  });

  /// The walk, with its image already read.
  final PetSprite sprite;

  /// The frame shown, from 0.
  final int frame;

  /// How far along the lawn: 0 just out of the card on the side it comes
  /// from, 1 just out on the other side.
  final double position;

  final bool leftToRight;

  @override
  bool operator ==(Object other) =>
      other is HubDogStep &&
      other.sprite == sprite &&
      other.frame == frame &&
      other.position == position &&
      other.leftToRight == leftToRight;

  @override
  int get hashCode => Object.hash(sprite, frame, position, leftToRight);
}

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
    final seed = size.width.round() * 7919 + size.height.round();
    final random = _Mulberry32(seed);
    // The weather has a generator of its own: the rest of the scene stays
    // where it was before the weather.
    final weather = _Mulberry32(seed ^ 0x5EED);
    final unit = math.max(1, size.shortestSide / 406).toDouble();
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
      weatherUnit: unit,
      drops: _placeDrops(weather, size),
      flakes: _placeFlakes(weather, size, unit),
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
    required this.weatherUnit,
    required this.drops,
    required this.flakes,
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

  /// Size of clouds, drops and flakes: 1 up to a phone card, then larger.
  final double weatherUnit;

  /// Where each drop of rain starts, in a pattern that repeats every
  /// [_dropPeriod] down the card.
  final List<Offset> drops;

  /// The snowflakes, in a pattern that repeats every [_flakePeriod].
  final List<HubStar> flakes;

  static const double _dropStep = 18;
  static const double _dropPeriod = 48;
  static const double _flakeStep = 24;
  static const double _flakePeriod = 36;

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

  /// The part of the card where the kennel is.
  Rect get kennelZone => Rect.fromPoints(
    place(HubHouseModel.kennel.topLeft),
    place(HubHouseModel.kennel.bottomRight),
  );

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

  /// Columns of drops, each starting at its own height.
  static List<Offset> _placeDrops(_Mulberry32 random, Size size) {
    final drops = <Offset>[];
    for (var i = 0; i <= (size.width / _dropStep).floor(); i++) {
      final x = 6 + i * _dropStep + random.between(-5, 5);
      final offset = random.between(0, _dropPeriod);
      for (var j = -1; j <= (size.height / _dropPeriod).floor(); j++) {
        drops.add(Offset(x, j * _dropPeriod + offset));
      }
    }
    return drops;
  }

  /// Columns of flakes, a little scattered, of three sizes.
  static List<HubStar> _placeFlakes(
    _Mulberry32 random,
    Size size,
    double unit,
  ) {
    const radii = [1.1, 1.4, 1.7];
    final flakes = <HubStar>[];
    for (var i = 0; i <= (size.width / _flakeStep).floor(); i++) {
      final x = 8 + i * _flakeStep + random.between(-8, 8);
      final offset = random.between(0, _flakePeriod);
      for (var j = -1; j <= (size.height / _flakePeriod).floor(); j++) {
        flakes.add((
          center: Offset(x + random.between(-6, 6), j * _flakePeriod + offset),
          radius: random.oneOf(radii) * unit,
        ));
      }
    }
    return flakes;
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

  /// Height of a frame of the dog, in dp.
  double get dogHeight => HubHouseModel.dogHeight * scale;

  /// Where the feet of the dog are, from the top of the card.
  double get dogFeet => place(
    HubHouseModel.project(0, -HubHouseModel.foundation, HubHouseModel.dogDepth),
  ).dy;

  /// How fast [dog] walks, in dp a second.
  double dogSpeed(PetSprite dog) =>
      dogHeight * dog.stride * PetSprite.framesPerSecond;

  /// How far [dog] walks to cross the card and go out of it, in dp: from
  /// just out of one side to just out of the other. [image] is its own.
  double dogWalk(PetSprite dog, ui.Image image) =>
      size.width + dogHeight * dog.aspectOf(image);

  /// At dawn and sunset the dog gets this much of the orange of the sky
  /// (section 9.1).
  static const double dogWarmth = 0.12;

  /// Saturation of the dog under a cloudy sky or in the fog.
  static const double dogCloudySaturation = 0.75;

  /// At night the dog changes brightness ([PetSprite.nightBrightness]), is
  /// greyer and gets this much of the low night
  /// sky of the palette.
  static const double dogNightSaturation = 0.6;
  static const double dogNightTint = 0.25;

  /// Paints the scene [seconds] into the motion of the weather, with [dog]
  /// on the lawn and the [tape] in front of the kennel.
  void paint(
    Canvas canvas,
    CasaColors colors, {
    double seconds = 0,
    HubDogStep? dog,
    bool tape = true,
  }) {
    final weather = colors.weather;
    _paintSky(canvas, colors);
    if (weather.showsSky) {
      if (colors.time == CasaTime.night) {
        _paintStarsAndMoon(canvas, colors);
      } else {
        _paintSun(canvas, colors);
      }
    }
    if (weather.hasClouds) _paintClouds(canvas, colors, seconds);
    _paintGround(canvas, colors);
    if (weather == CasaWeather.fog) _paintFog(canvas, colors, seconds);
    if (weather == CasaWeather.rain) _paintRain(canvas, colors, seconds);
    if (weather == CasaWeather.snow) _paintSnow(canvas, colors, seconds);
    final shapes = tape
        ? HubHouseModel.shapes
        : HubHouseModel.shapesWithoutTape;
    final behind = dog == null ? shapes.length : HubHouseModel.dogLayer;
    _paintShapes(canvas, colors, shapes.take(behind));
    if (dog != null) {
      _paintDog(canvas, colors, dog);
      _paintShapes(canvas, colors, shapes.skip(behind));
    }
  }

  void _paintShapes(
    Canvas canvas,
    CasaColors colors,
    Iterable<HouseShape> shapes,
  ) {
    canvas
      ..save()
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    for (final shape in shapes) {
      shape.paint(canvas, colors);
    }
    canvas.restore();
  }

  void _paintDog(Canvas canvas, CasaColors colors, HubDogStep dog) {
    final image = dog.sprite.image;
    if (image == null) return;
    final height = dogHeight;
    final width = height * dog.sprite.aspectOf(image);
    final travelled = (size.width + width) * dog.position;
    final rect = Rect.fromLTWH(
      dog.leftToRight ? travelled - width : size.width - travelled,
      dogFeet - height,
      width,
      height,
    );
    canvas.save();
    // The frames face right: going left, the dog is mirrored.
    if (!dog.leftToRight) {
      canvas
        ..translate(rect.center.dx, 0)
        ..scale(-1, 1)
        ..translate(-rect.center.dx, 0);
    }
    canvas
      ..drawImageRect(
        image,
        dog.sprite.frameRect(image, dog.frame),
        rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = _dogFilter(colors, dog.sprite),
      )
      ..restore();
  }

  /// The colours of the dog are its own: the same by day, a little warmer
  /// at dawn and sunset, dimmed by the night, a little greyer under the clouds
  /// and in the fog.
  static ColorFilter? _dogFilter(CasaColors colors, PetSprite sprite) {
    final night = colors.time == CasaTime.night;
    final cloudy = colors.weather != CasaWeather.clear;
    final (tint, amount) = switch (colors.time) {
      CasaTime.night => (colors.nightSkyLow, dogNightTint),
      CasaTime.dawn || CasaTime.sunset => (casaSunsetSky, dogWarmth),
      CasaTime.day => (null, 0.0),
    };
    if (tint == null && !cloudy) return null;
    final s = night
        ? dogNightSaturation
        : cloudy
        ? dogCloudySaturation
        : 1.0;
    final brightness = night ? sprite.nightBrightness : 1.0;
    final lift = night ? sprite.nightLift * 255 : 0.0;
    // Luminance of the sRGB channels.
    const luma = [0.2126, 0.7152, 0.0722];
    final channels = tint == null ? null : [tint.r, tint.g, tint.b];
    final brightest = channels?.reduce(math.max) ?? 1;
    double tinted(int row) => channels == null || brightest == 0
        ? 1
        : 1 - amount * (1 - channels[row] / brightest);
    return ColorFilter.matrix([
      for (var row = 0; row < 3; row++) ...[
        for (var column = 0; column < 3; column++)
          ((row == column ? s : 0) + (1 - s) * luma[column]) *
              tinted(row) *
              brightness,
        0,
        lift * tinted(row),
      ],
      ...[0, 0, 0, 1, 0],
    ]);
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
    // Behind the clouds a third of the stars shows.
    final shown = colors.weather == CasaWeather.cloudy
        ? (stars.length / 3).floor()
        : stars.length;
    for (final star in stars.take(shown)) {
      canvas.drawCircle(star.center, star.radius, starPaint);
    }
    // A disc cut by a second one in the colour of the sky behind it.
    canvas
      ..drawCircle(moon, moonRadius, Paint()..color = colors[CasaRole.accento])
      ..drawCircle(
        moon.translate(moonRadius * 0.46, -moonRadius * 0.38),
        moonRadius * 0.85,
        Paint()
          ..color = colors.weather == CasaWeather.clear
              ? colors.sky.band1
              : colors.sky.top,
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
            casaSunsetSky.withValues(
              alpha: colors.weather == CasaWeather.clear
                  ? _horizonGlow
                  : _horizonGlowCloudy,
            ),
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
  static const double _horizonGlowCloudy = 0.2;

  void _paintGround(Canvas canvas, CasaColors colors) {
    double y(double model) => origin.dy + model * scale;
    final width = size.width;
    final snowy = colors.weather == CasaWeather.snow;
    final snow = colors.weatherColors;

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
      if (snowy) {
        final top = base - r * 1.9;
        canvas.drawPath(
          Path()
            ..moveTo(tree.x - r * 0.95, top - r * 0.2)
            ..arcToPoint(
              Offset(tree.x + r * 0.95, top - r * 0.2),
              radius: Radius.circular(r),
            )
            ..quadraticBezierTo(
              tree.x,
              top - r * 0.55,
              tree.x - r * 0.95,
              top - r * 0.2,
            )
            ..close(),
          Paint()..color = snow.snowShade,
        );
      }
    }
    _paintWave(
      canvas,
      colors[CasaRole.terra],
      y: y(_meadow),
      amplitude: 3 * scale,
      phase: 1.7,
      period: width * 1.1,
    );
    if (snowy) {
      _paintWave(
        canvas,
        snow.snowSide.withValues(alpha: 0.7),
        y: y(_hill),
        amplitude: 4 * scale,
        phase: 0.3,
        period: width * 0.9,
      );
      _paintWave(
        canvas,
        snow.snowShade.withValues(alpha: 0.9),
        y: y(_meadow),
        amplitude: 3 * scale,
        phase: 1.7,
        period: width * 1.1,
      );
    }
    _paintWave(
      canvas,
      colors[CasaRole.terraFronte].withValues(alpha: snowy ? 0.2 : 0.6),
      y: y(_frontStrip),
      amplitude: 2 * scale,
      phase: 0.9,
      period: width * 1.3,
    );

    final ts = tuftScale;
    final grass = Paint()
      ..style = PaintingStyle.stroke
      ..color = colors[CasaRole.verdeLuce].withValues(alpha: snowy ? 0.25 : 1)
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

  /// The clouds: a far row, lighter and slower, and a near one. With
  /// clouds only, one more passes under the moon or the sun.
  void _paintClouds(Canvas canvas, CasaColors colors, double seconds) {
    final w = size.width;
    final h = size.height;
    final unit = weatherUnit;
    final cloudy = colors.weather == CasaWeather.cloudy;
    final far = Path();
    for (final (x, y, k) in _farClouds) {
      _addCloud(far, Offset(w * x, h * y), 12 * unit * k);
    }
    final near = Path();
    for (final (x, y, k) in cloudy ? _nearClouds : _nearStormClouds) {
      _addCloud(near, Offset(w * x, h * y), 16 * unit * k);
    }
    if (cloudy) {
      final astro = colors.time == CasaTime.night ? moon : sunAt(colors.time);
      _addCloud(
        near,
        Offset(astro.dx - w * 0.02, astro.dy + h * 0.045),
        16 * unit * 0.8,
      );
    }
    canvas
      ..save()
      ..translate(_swing(seconds, 90, 18, -18), 0)
      ..drawPath(
        far,
        Paint()..color = colors.weatherColors.cloudFar.withValues(alpha: 0.7),
      )
      ..restore()
      ..save()
      ..translate(_swing(seconds, 60, -24, 24), 0)
      ..drawPath(
        near,
        Paint()..color = colors.weatherColors.cloud.withValues(alpha: 0.95),
      )
      ..restore();
  }

  /// Where the clouds are, as fractions of the card, and how large.
  static const List<(double, double, double)> _farClouds = [
    (0.08, 0.20, 1.0),
    (0.42, 0.15, 0.9),
    (0.80, 0.24, 1.1),
    (1.12, 0.18, 0.9),
  ];
  static const List<(double, double, double)> _nearClouds = [
    (0.18, 0.10, 1.0),
    (0.66, 0.07, 1.3),
    (0.98, 0.15, 0.95),
  ];
  static const List<(double, double, double)> _nearStormClouds = [
    (0.10, 0.08, 1.2),
    (0.45, 0.05, 1.4),
    (0.80, 0.09, 1.3),
    (1.10, 0.06, 1.2),
  ];

  /// A cloud of three puffs on a flat bottom; one path, so that the puffs
  /// do not darken where they overlap.
  static void _addCloud(Path path, Offset c, double r) {
    path
      ..addOval(Rect.fromCircle(center: c, radius: r))
      ..addOval(
        Rect.fromCircle(
          center: c.translate(r * 1.1, r * 0.25),
          radius: r * 0.8,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: c.translate(-r * 1.05, r * 0.3),
          radius: r * 0.72,
        ),
      )
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(c.dx - r * 1.75, c.dy + r * 0.25, r * 3.6, r * 0.75),
          Radius.circular(r * 0.37),
        ),
      );
  }

  /// Fog over the meadow: a veil from the hill down and four banks that
  /// drift.
  void _paintFog(Canvas canvas, CasaColors colors, double seconds) {
    double y(double model) => origin.dy + model * scale;
    final fog = colors.weatherColors.fog;
    final veil = Rect.fromLTRB(0, y(-120), size.width, size.height);
    canvas
      ..drawRect(
        veil,
        Paint()
          ..shader = ui.Gradient.linear(
            veil.topLeft,
            veil.bottomLeft,
            [
              fog.withValues(alpha: 0),
              fog.withValues(alpha: 0.55),
              fog.withValues(alpha: 0.15),
            ],
            [0, 0.45, 1],
          ),
      )
      ..save()
      ..translate(_swing(seconds, 30, -30, 30), 0);
    final w = size.width;
    for (final (model, height, opacity, shift) in _fogBanks) {
      final h = height * scale;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * shift - w * 0.3, y(model) - h / 2, w * 1.6, h),
          Radius.circular(h / 2),
        ),
        Paint()..color = fog.withValues(alpha: opacity),
      );
    }
    canvas.restore();
  }

  /// The banks of fog: height of the model, thickness, opacity and shift
  /// on the width.
  static const List<(double, double, double, double)> _fogBanks = [
    (-74, 26, 0.7, -0.1),
    (-52, 22, 0.75, 0.15),
    (-30, 30, 0.65, -0.05),
    (-8, 20, 0.45, 0.2),
  ];

  /// Rain falling a little slanted, a whole period every half second.
  void _paintRain(Canvas canvas, CasaColors colors, double seconds) {
    final progress = (seconds % _rainSeconds) / _rainSeconds;
    final path = Path();
    for (final drop in drops) {
      path
        ..moveTo(drop.dx, drop.dy)
        ..relativeLineTo(-2, 9);
    }
    canvas
      ..save()
      ..translate(-10 * progress, -_dropPeriod * (1 - progress))
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = colors.weatherColors.drop.withValues(alpha: 0.75)
          ..strokeWidth = 1.2 * weatherUnit
          ..strokeCap = StrokeCap.round,
      )
      ..restore();
  }

  /// Snow falling slowly, a whole period every three seconds, and swaying.
  void _paintSnow(Canvas canvas, CasaColors colors, double seconds) {
    final progress = (seconds % _snowSeconds) / _snowSeconds;
    final path = Path();
    for (final flake in flakes) {
      path.addOval(Rect.fromCircle(center: flake.center, radius: flake.radius));
    }
    canvas
      ..save()
      ..translate(
        _swing(seconds, _swaySeconds / 2, -3, 3),
        -_flakePeriod * (1 - progress),
      )
      ..drawPath(
        path,
        Paint()..color = colors.weatherColors.snow.withValues(alpha: 0.9),
      )
      ..restore();
  }

  static const double _rainSeconds = 0.5;
  static const double _snowSeconds = 3;
  static const double _swaySeconds = 4;

  /// Back and forth from [from] to [to] in [seconds] each way.
  static double _swing(double time, double seconds, double from, double to) {
    final phase = (time % (2 * seconds)) / seconds;
    final along = phase <= 1 ? phase : 2 - phase;
    return from + (to - from) * along;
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

/// Paints a [HubHouseScene], again at each frame of [frames] when the
/// weather moves and at each step of [dog] while it walks.
class HubHousePainter extends CustomPainter {
  new(this.scene, this.colors, {this.frames, this.dog, this.tape = true})
    : super(repaint: Listenable.merge([frames, dog]));

  final HubHouseScene scene;
  final CasaColors colors;

  /// The frame of the motion of the weather, at [framesPerSecond].
  final ValueListenable<int>? frames;

  /// The dog, while it is on the lawn.
  final ValueListenable<HubDogStep?>? dog;

  /// Whether the tape is in front of the kennel.
  final bool tape;

  /// The weather moves by steps of 1/24 of a second (section 9.4).
  static const int framesPerSecond = 24;

  @override
  void paint(Canvas canvas, Size size) => scene.paint(
    canvas,
    colors,
    seconds: (frames?.value ?? 0) / framesPerSecond,
    dog: dog?.value,
    tape: tape,
  );

  @override
  bool shouldRepaint(HubHousePainter oldDelegate) =>
      oldDelegate.scene.size != scene.size ||
      oldDelegate.colors != colors ||
      oldDelegate.frames != frames ||
      oldDelegate.dog != dog ||
      oldDelegate.tape != tape;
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
