import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/tokens.dart';

/// A room of the hub house (`docs/spec/hub.md`).
enum HubRoom {
  /// Upper left: Finance, the only lit room of phase 1.
  studio,

  /// Upper right.
  camera,

  /// Lower left.
  cucina,

  /// Lower right, with the door.
  ingresso;

  /// Corners of the room on the open front of the house, in model units:
  /// lower left, lower right, upper right, upper left.
  List<Offset> get quad {
    const middle = HubHouseModel.partition;
    final (left, right) = switch (this) {
      studio || cucina => (-HubHouseModel.wall, middle),
      camera || ingresso => (middle, HubHouseModel.width + HubHouseModel.wall),
    };
    final (bottom, top) = switch (this) {
      studio || camera => (HubHouseModel.floor2, HubHouseModel.ceiling2),
      cucina || ingresso => (0.0, HubHouseModel.ceiling1),
    };
    const front = HubHouseModel.depth;
    return [
      HubHouseModel.project(left, bottom, front),
      HubHouseModel.project(right, bottom, front),
      HubHouseModel.project(right, top, front),
      HubHouseModel.project(left, top, front),
    ];
  }

  /// The box around [quad].
  Rect get bounds => _boundsOf(quad);
}

/// Colour of a shape, from the house colours of the palette.
typedef HouseInk = Color Function(CasaColors colors);

/// A shape of the hub house, in model units. A null [fill] or [stroke] is
/// not painted; the fill comes first.
class HouseShape {
  const new(
    this.path, {
    this.fill,
    this.opacity = 1,
    this.stroke,
    this.strokeWidth = 0,
    this.cap = StrokeCap.butt,
    this.join = StrokeJoin.miter,
    this.vertices = const [],
  });

  final Path path;
  final HouseInk? fill;

  /// Opacity of the fill.
  final double opacity;

  final HouseInk? stroke;
  final double strokeWidth;
  final StrokeCap cap;
  final StrokeJoin join;

  /// Corners of a polygon; empty for the other shapes.
  final List<Offset> vertices;

  void paint(Canvas canvas, CasaColors colors) {
    if (fill case final fill?) {
      final color = fill(colors);
      // The snow, when it does not snow.
      if (color.a > 0) {
        canvas.drawPath(
          path,
          Paint()..color = color.withValues(alpha: color.a * opacity),
        );
      }
    }
    if (stroke case final stroke?) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = stroke(colors)
          ..strokeWidth = strokeWidth
          ..strokeCap = cap
          ..strokeJoin = join,
      );
    }
  }
}

/// The hub house of phase 1 as a 3D model (`docs/spec/stile.md`, section
/// 9.1): the only source of its measures, rooms and shapes.
///
/// In the model x goes right, y up and z towards the viewer; the front, at
/// z = [depth], is open like that of a doll's house. [project] draws it with
/// an oblique projection: the front as it is, the depth at 45°, reduced.
abstract final class HubHouseModel {
  /// How much the depth is reduced, on both axes.
  static const double obliqueness = 0.34;

  /// Inner width and depth.
  static const double width = 200;
  static const double depth = 56;

  /// Thickness of the walls and of the partition.
  static const double wall = 8;

  /// Height of the foundation, under y = 0.
  static const double foundation = 6;

  /// Ceiling of the ground floor, floor and ceiling of the first floor, top
  /// of the walls.
  static const double ceiling1 = 66;
  static const double slab = 8;
  static const double floor2 = ceiling1 + slab;
  static const double ceiling2 = floor2 + 66;
  static const double top = ceiling2 + slab;

  /// The partition between the rooms, under the ridge.
  static const double partition = width / 2;

  static const double ridgeX = width / 2;
  static const double roofOverhang = 8;
  static const double roofThickness = 5;
  static final double roofSlope = math.tan(38 * math.pi / 180);
  static final double ridgeY = top + (width + 2 * wall) / 2 * roofSlope;

  /// The point of the drawing of a point of the model.
  static Offset project(double x, double y, double z) {
    const k = obliqueness;
    return Offset(x + (depth - z) * k, -y - (depth - z) * k);
  }

  /// Where the label of the studio hooks on: the outer side of its wall, at
  /// the middle of its height.
  static final Offset studioLabelAnchor = project(
    -wall,
    (floor2 + ceiling2) / 2,
    depth,
  );

  static final _HouseBuilder _house = _HouseBuilder()..build();

  /// The shapes, from the back to the front.
  static final List<HouseShape> shapes = _house._shapes;

  /// The [shapes] without the tape in front of the kennel: the section
  /// Animali is open (`docs/spec/hub.md`, section 9.2).
  static final List<HouseShape> shapesWithoutTape = [
    ...shapes.take(_house.tapeStart),
    ...shapes.skip(_house.tapeEnd),
  ];

  /// How many of [shapes] are behind the dog: it walks in front of the house
  /// and behind the kennel, its tape and the tree in front (section 9.1).
  static final int dogLayer = _house.dogLayer;

  /// How many of [shapes] are behind the dog that sleeps: it is in the
  /// studio, in front of the desk and behind the cut walls.
  static final int asleepDogLayer = _house.asleepDogLayer;

  /// Where the dog sleeps: the left end of its frame on the carpet, beside
  /// the chair.
  static final Offset asleepDogPlace = project(51, floor2, depth - 5);

  /// The dog walks with its feet on the ground at this depth: a little in
  /// front of the house, behind the front of the kennel.
  static const double dogDepth = depth + 4;

  /// Height of a frame of the walk of the dog (`PetSprite`): about
  /// as tall as the kennel, as a Labrador next to its kennel.
  static const double dogHeight = 30;

  /// The box around the polygons of the house, its garden included.
  static final Rect bounds = _boundsOf(
    shapes.expand((shape) => shape.vertices),
  );

  /// The box of the kennel in the drawing.
  static final Rect kennel = _boundsOf([
    project(width + 31, -foundation, depth + 17),
    project(width + 59, -foundation + 32, depth - 9),
  ]);

  /// Left and right side of the house itself, without the trees and the
  /// kennel, with some air.
  static final double bodyLeft = project(-wall, 0, depth).dx - 6;
  static final double bodyRight = project(width + wall, 0, 0).dx + 6;
}

Rect _boundsOf(Iterable<Offset> points) {
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (final point in points) {
    left = math.min(left, point.dx);
    top = math.min(top, point.dy);
    right = math.max(right, point.dx);
    bottom = math.max(bottom, point.dy);
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

HouseInk _role(CasaRole role) =>
    (colors) => colors[role];

// The roles of the house.
final HouseInk _ombra = _role(CasaRole.ombra);
final HouseInk _muro = _role(CasaRole.muro);
final HouseInk _muroOmbra = _role(CasaRole.muroOmbra);
final HouseInk _muroLuce = _role(CasaRole.muroLuce);
final HouseInk _cornice = _role(CasaRole.cornice);
final HouseInk _tetto = _role(CasaRole.tetto);
final HouseInk _tettoOmbra = _role(CasaRole.tettoOmbra);
final HouseInk _timpano = _role(CasaRole.timpano);
final HouseInk _buioFondo = _role(CasaRole.buioFondo);
final HouseInk _buioLato = _role(CasaRole.buioLato);
final HouseInk _buioPav = _role(CasaRole.buioPav);
final HouseInk _arredoChiaro = _role(CasaRole.arredoChiaro);
final HouseInk _arredoLuce = _role(CasaRole.arredoLuce);
final HouseInk _mobile = _role(CasaRole.mobile);
final HouseInk _mobileScuro = _role(CasaRole.mobileScuro);
final HouseInk _vetroSpento = _role(CasaRole.vetroSpento);
final HouseInk _porta = _role(CasaRole.porta);
final HouseInk _accento = _role(CasaRole.accento);
final HouseInk _accento2 = _role(CasaRole.accento2);
final HouseInk _verde = _role(CasaRole.verde);
final HouseInk _verdeLuce = _role(CasaRole.verdeLuce);
final HouseInk _cucciaTetto = _role(CasaRole.cucciaTetto);

// The yellow light of the lit room.
Color _litBack(CasaColors colors) => colors.litBack;
Color _litSide(CasaColors colors) => colors.litSide;
Color _litFloor(CasaColors colors) => colors.litFloor;
Color _litGlass(CasaColors colors) => casaLitGlass;
Color _glow(CasaColors colors) =>
    casaLight.withValues(alpha: colors.glowOpacity);
Color _lampShade(CasaColors colors) => casaLampShade;

// Snow settled on the house, only when it snows (section 9.4).
const Color _noSnow = Color(0x00000000);
Color _snowTop(CasaColors colors) =>
    colors.weather == CasaWeather.snow ? colors.weatherColors.snow : _noSnow;
Color _snowShade(CasaColors colors) => colors.weather == CasaWeather.snow
    ? colors.weatherColors.snowShade
    : _noSnow;
Color _snowSide(CasaColors colors) => colors.weather == CasaWeather.snow
    ? colors.weatherColors.snowSide
    : _noSnow;

// The construction-site tape, the same in every palette.
Color _tapeYellow(CasaColors colors) => nastroGiallo;
Color _tapeBlack(CasaColors colors) => nastroNero;

const double _shadowOpacity = 0.45;

/// Collects the shapes of the house in drawing order.
class _HouseBuilder {
  // Short names of the measures, as they come up in every line.
  static const double _w = HubHouseModel.width;
  static const double _d = HubHouseModel.depth;
  static const double _t = HubHouseModel.wall;
  static const double _ground = -HubHouseModel.foundation;
  static const double _y1 = HubHouseModel.ceiling1;
  static const double _y2 = HubHouseModel.floor2;
  static const double _y3 = HubHouseModel.ceiling2;
  static const double _top = HubHouseModel.top;
  static const double _xm = HubHouseModel.partition;

  final List<HouseShape> _shapes = [];

  /// How many shapes come before the kennel.
  int dogLayer = 0;

  /// How many shapes come before the end of the studio.
  int asleepDogLayer = 0;

  /// Where the tape in front of the kennel starts and ends.
  int tapeStart = 0;
  int tapeEnd = 0;

  Offset _p(double x, double y, double z) => HubHouseModel.project(x, y, z);

  void _poly(
    List<Offset> points,
    HouseInk fill, {
    double opacity = 1,
    HouseInk? stroke,
    double strokeWidth = 0,
    StrokeJoin join = StrokeJoin.miter,
  }) => _shapes.add(
    HouseShape(
      Path()..addPolygon(points, true),
      fill: fill,
      opacity: opacity,
      stroke: stroke,
      strokeWidth: strokeWidth,
      join: join,
      vertices: points,
    ),
  );

  /// A face at a fixed z.
  void _qz(
    double x0,
    double x1,
    double y0,
    double y1,
    double z,
    HouseInk fill, {
    HouseInk? stroke,
    double strokeWidth = 0,
    StrokeJoin join = StrokeJoin.miter,
  }) => _poly(
    [_p(x0, y0, z), _p(x1, y0, z), _p(x1, y1, z), _p(x0, y1, z)],
    fill,
    stroke: stroke,
    strokeWidth: strokeWidth,
    join: join,
  );

  /// A face at a fixed x.
  void _qx(
    double x,
    double z0,
    double z1,
    double y0,
    double y1,
    HouseInk fill, {
    HouseInk? stroke,
    double strokeWidth = 0,
  }) => _poly(
    [_p(x, y0, z0), _p(x, y0, z1), _p(x, y1, z1), _p(x, y1, z0)],
    fill,
    stroke: stroke,
    strokeWidth: strokeWidth,
  );

  /// A face at a fixed y.
  void _qy(
    double x0,
    double x1,
    double z0,
    double z1,
    double y,
    HouseInk fill, {
    double opacity = 1,
  }) => _poly(
    [_p(x0, y, z0), _p(x1, y, z0), _p(x1, y, z1), _p(x0, y, z1)],
    fill,
    opacity: opacity,
  );

  void _box(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1, {
    required HouseInk top,
    required HouseInk front,
    required HouseInk side,
  }) {
    _qx(x1, z0, z1, y0, y1, side);
    _qz(x0, x1, y0, y1, z1, front);
    _qy(x0, x1, z0, z1, y1, top);
  }

  /// A line with round ends.
  void _seg(Offset from, Offset to, HouseInk ink, double width) => _shapes.add(
    HouseShape(
      Path()
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy),
      stroke: ink,
      strokeWidth: width,
      cap: StrokeCap.round,
    ),
  );

  void _ellipse(
    Offset center,
    double rx,
    double ry,
    HouseInk fill, {
    double opacity = 1,
  }) => _shapes.add(
    HouseShape(
      Path()..addOval(
        Rect.fromCenter(center: center, width: 2 * rx, height: 2 * ry),
      ),
      fill: fill,
      opacity: opacity,
    ),
  );

  /// An ellipse turned by [degrees] around its centre.
  void _leaf(
    Offset center,
    double rx,
    double ry,
    double degrees,
    HouseInk fill,
  ) {
    final oval = Path()
      ..addOval(
        Rect.fromCenter(center: Offset.zero, width: 2 * rx, height: 2 * ry),
      );
    final angle = degrees * math.pi / 180;
    final cos = math.cos(angle);
    final sin = math.sin(angle);
    // Column by column: the turn, then the shift to the centre.
    final turn = Float64List.fromList([
      ...[cos, sin, 0, 0],
      ...[-sin, cos, 0, 0],
      ...[0, 0, 1, 0],
      ...[center.dx, center.dy, 0, 1],
    ]);
    _shapes.add(HouseShape(oval.transform(turn), fill: fill));
  }

  void _room(double x0, double x1, double y0, double y1, {required bool lit}) {
    _qz(x0, x1, y0, y1, 0, lit ? _litBack : _buioFondo);
    _qx(x0, 0, _d, y0, y1, lit ? _litSide : _buioLato);
    _qy(x0, x1, 0, _d, y0, lit ? _litFloor : _buioPav);
  }

  void _tree(double x, double z, double height, double r) {
    final base = _p(x, _ground, z);
    final c = base.translate(0, -height);
    _ellipse(
      base.translate(r * 0.9, -r * 0.15),
      r * 0.95,
      r * 0.42,
      _ombra,
      opacity: _shadowOpacity,
    );
    _seg(base, c.translate(0, r * 0.4), _mobileScuro, math.max(3, r / 3.2));
    _ellipse(c, r, r, _verde);
    _shapes.add(
      HouseShape(
        Path()
          ..moveTo(c.dx - r, c.dy)
          ..arcToPoint(c.translate(0, -r), radius: Radius.circular(r))
          ..arcToPoint(
            c.translate(-r * 0.35, r * 0.55),
            radius: Radius.circular(r),
            clockwise: false,
          )
          ..close(),
        fill: _verdeLuce,
        opacity: 0.9,
      ),
    );
  }

  /// A shape of the snow: never counted in the box of the house, so that
  /// the house keeps its size under any weather.
  void _snow(List<Offset> points, HouseInk fill) =>
      _shapes.add(HouseShape(Path()..addPolygon(points, true), fill: fill));

  /// The snow on the crown of a tree of [_tree].
  void _treeSnow(double x, double z, double height, double r) {
    final base = _p(x, _ground, z);
    final c = base.translate(0, -height);
    _shapes.add(
      HouseShape(
        Path()
          ..moveTo(c.dx - r * 0.98, c.dy - r * 0.12)
          ..arcToPoint(
            Offset(c.dx + r * 0.98, c.dy - r * 0.12),
            radius: Radius.circular(r),
          )
          ..quadraticBezierTo(
            c.dx + r * 0.55,
            c.dy - r * 0.32,
            c.dx + r * 0.2,
            c.dy - r * 0.18,
          )
          ..quadraticBezierTo(
            c.dx - r * 0.3,
            c.dy - r * 0.42,
            c.dx - r * 0.98,
            c.dy - r * 0.12,
          )
          ..close(),
        fill: _snowTop,
      ),
    );
  }

  List<HouseShape> build() {
    _tree(_w + 44, -34, 46, 17);
    _treeSnow(_w + 44, -34, 46, 17);
    _groundShadow();
    _groundFloor();
    _studio();
    asleepDogLayer = _shapes.length;
    _upperRight();
    _front();
    _rightWall();
    _roof();
    dogLayer = _shapes.length;
    _kennel();
    tapeStart = _shapes.length;
    _tape();
    tapeEnd = _shapes.length;
    _chimneyAndKennelSnow();
    _tree(-26, _d + 44, 40, 16);
    _treeSnow(-26, _d + 44, 40, 16);
    return _shapes;
  }

  /// The light comes from the front left.
  void _groundShadow() => _poly(
    [
      _p(_w + _t, _ground, _d),
      _p(_w + _t + 26, _ground, _d - 10),
      _p(_w + _t + 26, _ground, -_t - 10),
      _p(-_t, _ground, -_t - 10),
      _p(-_t, _ground, -_t),
    ],
    _ombra,
    opacity: _shadowOpacity,
  );

  void _groundFloor() {
    _room(0, _xm - _t / 2, 0, _y1, lit: false);
    _room(_xm + _t / 2, _w, 0, _y1, lit: false);
    // Door at the back of the hall, with its knob and frame.
    _qz(_w - 58, _w - 32, 0, 44, 0, _porta);
    _ellipse(_p(_w - 37, 22, 0), 2.2, 2.2, _accento);
    _qz(_w - 61, _w - 29, 44, 47, 0, _cornice);
  }

  void _studio() {
    _room(0, _xm - _t / 2, _y2, _y3, lit: true);
    _ellipse(_p(36, _y2 + 40, 10), 40, 30, _glow);

    // Window on the left wall.
    _qx(0, 12, 44, _y2 + 26, _y2 + 54, _litGlass);
    _seg(_p(0, _y2 + 40, 12), _p(0, _y2 + 40, 44), _litSide, 2);
    _seg(_p(0, _y2 + 26, 28), _p(0, _y2 + 54, 28), _litSide, 2);
    _qx(0, 10, 46, _y2 + 23, _y2 + 26, _mobile);

    // Carpet.
    _qy(16, 76, 24, _d - 2, _y2 + 0.5, _accento2, opacity: 0.22);

    // Desk: back leg, top, front legs.
    const dx0 = 20.0;
    const dx1 = 72.0;
    const dz0 = 14.0;
    const dz1 = 32.0;
    const dy = _y2 + 24;
    _seg(
      _p(dx1 - 3, _y2, dz0 + 3),
      _p(dx1 - 3, dy - 4, dz0 + 3),
      _mobileScuro,
      3,
    );
    _box(
      dx0,
      dx1,
      dy - 4,
      dy,
      dz0,
      dz1,
      top: _mobile,
      front: _mobileScuro,
      side: _mobileScuro,
    );
    for (final x in [dx0 + 3, dx1 - 3]) {
      _seg(_p(x, _y2, dz1 - 3), _p(x, dy - 4, dz1 - 3), _mobileScuro, 3);
    }

    // Monitor, its screen towards the viewer.
    _seg(_p(46, dy, 20), _p(46, dy + 5, 20), _mobileScuro, 3);
    _qz(
      33,
      59,
      dy + 5,
      dy + 21,
      19,
      _accento,
      stroke: _mobileScuro,
      strokeWidth: 2.5,
      join: StrokeJoin.round,
    );

    // Lamp: its arm and the shade.
    final lampBase = _p(25, dy, 22);
    final lampTop = _p(25, dy + 18, 22);
    _shapes.add(
      HouseShape(
        Path()
          ..moveTo(lampBase.dx, lampBase.dy)
          ..lineTo(lampBase.dx - 3, lampBase.dy - 11)
          ..lineTo(lampTop.dx + 3, lampTop.dy),
        stroke: _mobileScuro,
        strokeWidth: 2.4,
        join: StrokeJoin.round,
      ),
    );
    _poly([
      lampTop.translate(-2, 2),
      lampTop.translate(11, 2),
      lampTop.translate(8, -6),
      lampTop.translate(1, -6),
    ], _lampShade);

    // Piggy bank: body, snout, ear, slot, legs.
    final pig = _p(66, dy + 5, 24);
    _ellipse(pig, 7.5, 5.2, _accento);
    _ellipse(pig.translate(-7, -0.5), 2.4, 2.4, _accento2);
    _poly([
      pig.translate(2, -4),
      pig.translate(4.5, -8.5),
      pig.translate(5.5, -3.5),
    ], _accento2);
    _seg(pig.translate(-2, -4.6), pig.translate(2, -4.6), _mobileScuro, 1.2);
    for (final dx in [-4.0, 3.0]) {
      _seg(pig.translate(dx, 4.5), pig.translate(dx, 6.5), _accento2, 1.8);
    }

    // Chair, its back towards the viewer: back legs, seat, front legs, back.
    const cx0 = 38.0;
    const cx1 = 54.0;
    const cz0 = 34.0;
    const cz1 = 46.0;
    const cy = _y2 + 16;
    for (final x in [cx1 - 2, cx0 + 2]) {
      _seg(_p(x, _y2, cz0 + 2), _p(x, cy, cz0 + 2), _mobileScuro, 2.6);
    }
    _box(
      cx0,
      cx1,
      cy - 3,
      cy,
      cz0,
      cz1,
      top: _mobile,
      front: _mobileScuro,
      side: _mobileScuro,
    );
    for (final x in [cx0 + 2, cx1 - 2]) {
      _seg(_p(x, _y2, cz1 - 2), _p(x, cy - 3, cz1 - 2), _mobileScuro, 2.6);
    }
    _box(
      cx0,
      cx1,
      cy,
      cy + 20,
      cz1 - 3,
      cz1,
      top: _mobileScuro,
      front: _mobile,
      side: _mobileScuro,
    );

    // Plant in the front corner: its pot and five leaves.
    _box(
      4,
      18,
      _y2,
      _y2 + 12,
      _d - 16,
      _d - 2,
      top: _arredoLuce,
      front: _arredoChiaro,
      side: _arredoChiaro,
    );
    final pot = _p(11, _y2 + 12, _d - 9);
    for (final (degrees, length, ink) in [
      (-38.0, 22.0, _verde),
      (34.0, 21.0, _verde),
      (-14.0, 27.0, _verdeLuce),
      (12.0, 26.0, _verdeLuce),
      (0.0, 30.0, _verde),
    ]) {
      final angle = degrees * math.pi / 180;
      final half = length * 0.5;
      _leaf(
        pot.translate(math.sin(angle) * half, -math.cos(angle) * half),
        3.2,
        half,
        degrees,
        ink,
      );
    }
  }

  /// The empty room, with a dark window at the back.
  void _upperRight() {
    _room(_xm + _t / 2, _w, _y2, _y3, lit: false);
    _qz(
      _w - 66,
      _w - 34,
      _y2 + 12,
      _y2 + 36,
      0,
      _vetroSpento,
      stroke: _mobileScuro,
      strokeWidth: 2,
    );
    _seg(_p(_w - 50, _y2 + 12, 0), _p(_w - 50, _y2 + 36, 0), _mobileScuro, 1.6);
    _seg(_p(_w - 66, _y2 + 24, 0), _p(_w - 34, _y2 + 24, 0), _mobileScuro, 1.6);
    _qz(_w - 69, _w - 31, _y2 + 8, _y2 + 12, 0, _cornice);
  }

  /// The cut sections of the open front and the gable.
  void _front() {
    for (final (x0, x1, y0, y1) in const [
      (-_t, 0.0, _ground, _top),
      (_w, _w + _t, _ground, _top),
      (_xm - _t / 2, _xm + _t / 2, 0.0, _top),
      (-_t, _w + _t, _y1, _y2),
      (-_t, _w + _t, _y3, _top),
      (-_t, _w + _t, _ground, 0.0),
    ]) {
      _qz(x0, x1, y0, y1, _d, _cornice);
    }
    _poly([
      _p(-_t, _top, _d),
      _p(_w + _t, _top, _d),
      _p(HubHouseModel.ridgeX, HubHouseModel.ridgeY, _d),
    ], _timpano);
  }

  /// The outer wall on the right, with two windows.
  void _rightWall() {
    const x = _w + _t;
    _qx(x, -_t, _d, _ground, _top, _muro);
    for (final y in const [22.0, _y2 + 22]) {
      _qx(
        x,
        14,
        42,
        y,
        y + 26,
        _vetroSpento,
        stroke: _mobileScuro,
        strokeWidth: 2,
      );
      _seg(_p(x, y + 13, 14), _p(x, y + 13, 42), _mobileScuro, 1.6);
      _seg(_p(x, y, 28), _p(x, y + 26, 28), _mobileScuro, 1.6);
      _qx(x, 11, 45, y - 4, y, _cornice);
    }
  }

  void _roof() {
    const overhang = HubHouseModel.roofOverhang;
    const thickness = HubHouseModel.roofThickness;
    const xr = HubHouseModel.ridgeX;
    final yr = HubHouseModel.ridgeY;
    final slope = HubHouseModel.roofSlope;
    final eaves = _top - overhang * slope;
    const right = _w + _t + overhang;
    const left = -_t - overhang;
    const front = _d + overhang;
    const back = -_t - overhang;

    // Left slope: only a strip of it shows. Then the right one and its eaves.
    _poly([
      _p(xr, yr, back),
      _p(xr, yr, front),
      _p(left, eaves, front),
      _p(left, eaves, back),
    ], _tettoOmbra);
    _poly([
      _p(xr, yr, back),
      _p(xr, yr, front),
      _p(right, eaves, front),
      _p(right, eaves, back),
    ], _tetto);
    _qx(right, back, front, eaves - thickness, eaves, _tettoOmbra);
    // Front edge of the two slopes.
    for (final (x, ink) in [(left, _cornice), (right, _muroLuce)]) {
      _poly([
        _p(x, eaves, front),
        _p(xr, yr, front),
        _p(xr, yr - thickness * 1.45, front),
        _p(x, eaves - thickness, front),
      ], ink);
    }

    // Snow on the right slope, thick on the front edges and on the eaves.
    _snow([
      _p(xr, yr + 0.5, back),
      _p(xr, yr + 0.5, front),
      _p(right, eaves + 0.5, front),
      _p(right, eaves + 0.5, back),
    ], _snowTop);
    for (final x in const [right, left]) {
      _snow([
        _p(x, eaves + 0.5, front),
        _p(xr, yr + 0.5, front),
        _p(xr, yr - 2.5, front),
        _p(x, eaves - 2, front),
      ], _snowShade);
    }
    _snow([
      _p(right, eaves + 0.5, back),
      _p(right, eaves + 0.5, front),
      _p(right, eaves - 2, front),
      _p(right, eaves - 2, back),
    ], _snowSide);

    // Chimney on the right slope.
    double roofAt(double x) => yr - (x - xr) * slope;
    const x0 = xr + 28;
    const x1 = xr + 44;
    const z0 = 14.0;
    const z1 = 28.0;
    final y = yr + 4;
    _poly([
      _p(x1, roofAt(x1), z0),
      _p(x1, roofAt(x1), z1),
      _p(x1, y, z1),
      _p(x1, y, z0),
    ], _muroOmbra);
    _poly([
      _p(x0, roofAt(x0), z1),
      _p(x1, roofAt(x1), z1),
      _p(x1, y, z1),
      _p(x0, y, z1),
    ], _muroLuce);
    _qy(x0, x1, z0, z1, y, _muro);
  }

  void _kennel() {
    const x0 = _w + 34;
    const x1 = _w + 56;
    const z0 = _d - 6;
    const z1 = _d + 14;
    const wallTop = _ground + 18;
    const middle = (x0 + x1) / 2;
    const ridge = wallTop + 14;
    _poly(
      [
        _p(x1, _ground, z0),
        _p(x1 + 10, _ground, z0 - 4),
        _p(x1 + 10, _ground, z1 - 4),
        _p(x1, _ground, z1),
      ],
      _ombra,
      opacity: _shadowOpacity,
    );
    _box(
      x0,
      x1,
      _ground,
      wallTop,
      z0,
      z1,
      top: _muro,
      front: _muroLuce,
      side: _muroOmbra,
    );
    final door = _p(middle, _ground, z1);
    _shapes.add(
      HouseShape(
        Path()
          ..moveTo(door.dx - 5, door.dy)
          ..relativeLineTo(0, -8)
          ..relativeArcToPoint(
            const Offset(10, 0),
            radius: const Radius.circular(5),
          )
          ..relativeLineTo(0, 8)
          ..close(),
        fill: _mobileScuro,
      ),
    );
    _poly([
      _p(middle, ridge, z0 - 3),
      _p(middle, ridge, z1 + 3),
      _p(x1 + 3, wallTop - 1, z1 + 3),
      _p(x1 + 3, wallTop - 1, z0 - 3),
    ], _cucciaTetto);
    _poly([
      _p(x0, wallTop, z1),
      _p(x1, wallTop, z1),
      _p(middle, ridge - 1, z1),
    ], _muroLuce);
    for (final x in const [x0 - 3, x1 + 3]) {
      _poly([
        _p(x, wallTop - 1, z1 + 3),
        _p(middle, ridge, z1 + 3),
        _p(middle, ridge - 2.5, z1 + 3),
        _p(x, wallTop - 3.5, z1 + 3),
      ], _verdeLuce);
    }
  }

  /// The snow on the chimney and on the roof of the kennel.
  void _chimneyAndKennelSnow() {
    const x0 = HubHouseModel.ridgeX + 28;
    const x1 = HubHouseModel.ridgeX + 44;
    const z0 = 14.0;
    const z1 = 28.0;
    final y = HubHouseModel.ridgeY + 4;
    _snow([
      _p(x0 - 1, y + 0.2, z0 - 1),
      _p(x1 + 1, y + 0.2, z0 - 1),
      _p(x1 + 1, y + 0.2, z1 + 1),
      _p(x0 - 1, y + 0.2, z1 + 1),
      _p(x0 - 1, y + 3, z1 + 1),
      _p(x1 + 1, y + 3, z1 + 1),
      _p(x1 + 1, y + 3, z0 - 1),
    ], _snowTop);

    const kx0 = _w + 34;
    const kx1 = _w + 56;
    const kz0 = _d - 6;
    const kz1 = _d + 14;
    const wallTop = _ground + 18;
    const middle = (kx0 + kx1) / 2;
    const ridge = wallTop + 14;
    _snow([
      _p(middle, ridge + 1, kz0 - 3),
      _p(middle, ridge + 1, kz1 + 3),
      _p(kx1 + 3, wallTop, kz1 + 3),
      _p(kx1 + 3, wallTop, kz0 - 3),
    ], _snowTop);
    _snow([
      _p(kx0 - 3, wallTop, kz1 + 3),
      _p(middle, ridge + 1, kz1 + 3),
      _p(kx1 + 3, wallTop, kz1 + 3),
      _p(kx1 + 3, wallTop - 2.2, kz1 + 3),
      _p(middle, ridge - 1.6, kz1 + 3),
      _p(kx0 - 3, wallTop - 2.2, kz1 + 3),
    ], _snowShade);
  }

  /// The construction-site tape in front of the kennel, while the section
  /// Animali is being built: two stakes and a yellow band with black
  /// stripes, a little lower on the right.
  void _tape() {
    const z = _d + 23;
    const left = _w + 27;
    const right = _w + 65;
    const bottom = 9.0;
    const top = 13.0;
    const sag = 1.2;
    const stripes = 7;
    for (final x in const [left, right]) {
      _seg(_p(x, _ground, z), _p(x, top + 3, z), _mobileScuro, 2.2);
    }
    _poly([
      _p(left, bottom, z),
      _p(right, bottom - sag, z),
      _p(right, top - sag, z),
      _p(left, top, z),
    ], _tapeYellow);
    double drop(double x) => -sag * (x - left) / (right - left);
    for (var i = 0; i < stripes; i++) {
      final a = left + (right - left) * (i + 0.15) / stripes;
      final b = a + (right - left) * 0.45 / stripes;
      _poly([
        _p(a + 1.6, bottom + drop(a), z),
        _p(b + 1.6, bottom + drop(b), z),
        _p(b, top + drop(b), z),
        _p(a, top + drop(a), z),
      ], _tapeBlack);
    }
  }
}
