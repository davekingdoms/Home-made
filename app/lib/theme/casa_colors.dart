import 'package:homemade/theme/oklab.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Time of the day the hub house is drawn in (`docs/spec/stile.md`,
/// section 9.4).
enum CasaTime {
  night,

  /// Dawn and [sunset] share the same colours; the sun rises on the left and
  /// sets on the right.
  dawn,

  day,

  sunset;

  /// Whether the sun is low: dawn or sunset.
  bool get isTwilight => this == dawn || this == sunset;
}

/// Colours of the hub house, computed with the rule of section 9.2 of
/// `docs/spec/stile.md` from the Teal roles at night.
///
/// The theme carries the night ([CasaColors.of] with its default time); the
/// hub asks [at] for the colours of the real time of the day.
@immutable
class CasaColors extends ThemeExtension<CasaColors> {
  const new(
    this._colors, {
    required this.palette,
    required this.time,
    required this.nightSky,
    required this.nightSkyLow,
    required this.sky,
    required this.litBack,
    required this.litSide,
    required this.litFloor,
    required this.glowOpacity,
    required this.sun,
  });

  /// The house colours of [palette] at [time].
  factory of(AppPalette palette, [CasaTime time = CasaTime.night]) {
    final colors = {
      for (final role in CasaRole.values)
        role: compute(role, palette, time).toColor(),
    };
    return CasaColors(
      colors,
      palette: palette,
      time: time,
      nightSky: casaNightSky[palette]!,
      nightSkyLow: casaNightSkyLow[palette]!,
      sky: CasaSky.of(palette, time),
      litBack: lit(colors[CasaRole.buioFondo]!, casaLitBackAmount),
      litSide: lit(colors[CasaRole.buioLato]!, casaLitSideAmount),
      litFloor: lit(colors[CasaRole.buioPav]!, casaLitFloorAmount),
      glowOpacity: switch (time) {
        CasaTime.night => casaGlowOpacity,
        CasaTime.dawn || CasaTime.sunset => casaGlowOpacityDawn,
        CasaTime.day => casaGlowOpacityDay,
      },
      sun: sunOf(palette, time),
    );
  }

  final Map<CasaRole, Color> _colors;

  final AppPalette palette;
  final CasaTime time;

  /// The sky behind the house at [time].
  final CasaSky sky;

  /// Opacity of the glow of the yellow light in a lit room.
  final double glowOpacity;

  /// The sun, by day and at dawn and sunset: the accent of the palette
  /// towards white, and towards orange when it is low.
  final Color sun;

  static final Map<(AppPalette, CasaTime), CasaColors> _cache = {};

  /// The colours of the same palette at [time], computed once.
  CasaColors at(CasaTime time) => time == this.time
      ? this
      : _cache.putIfAbsent((palette, time), () => CasaColors.of(palette, time));

  /// How far the sun leans towards white, and then towards
  /// [casaSunsetSky] when it is low.
  static const double sunWhite = 0.55;
  static const double sunOrange = 0.35;

  /// The colour of the sun of [palette] at [time].
  static Color sunOf(AppPalette palette, CasaTime time) {
    final white = Oklab.lerp(
      compute(CasaRole.accento, palette, time),
      Oklab.fromColor(const Color(0xFFFFFFFF)),
      sunWhite,
    );
    if (!time.isTwilight) return white.fittedToSrgb().toColor();
    return Oklab.lerp(
      white,
      Oklab.fromColor(casaSunsetSky),
      sunOrange,
    ).fittedToSrgb().toColor();
  }

  /// The night sky of the palette (section 9.2), behind the house at night
  /// and in the scene of A11.
  final Color nightSky;

  /// The bottom of the night sky, which fades to it from [nightSky].
  final Color nightSkyLow;

  /// The back wall, the side wall and the floor of a lit room: the dark
  /// roles of the palette under the yellow light.
  final Color litBack;
  final Color litSide;
  final Color litFloor;

  /// Below this chroma a role is almost grey and keeps its hue.
  static const double greyChroma = 0.008;

  /// How far dawn and sunset lean towards [casaSunset].
  static const double sunsetAmount = 0.12;

  /// The colour of [role].
  Color operator [](CasaRole role) => _colors[role]!;

  /// The colour of [role] for [palette] at [time], before it is rounded to
  /// 8 bits per channel. Always inside the sRGB gamut.
  static Oklab compute(CasaRole role, AppPalette palette, CasaTime time) {
    final night = rotateHue(
      Oklab.fromColor(casaTealNight[role]!),
      paletteHueShift(palette),
    );
    if (time == CasaTime.night) return night;

    final day = daylight(night);
    if (time == CasaTime.day) return day;
    // Dawn and sunset.

    final between = Oklab.lerp(night, day, 0.5);
    final sunset = Oklab.fromColor(casaSunset);
    return Oklab.lerp(between, sunset, sunsetAmount).fittedToSrgb();
  }

  /// Hue of the primary of [palette] minus the hue of the Teal primary, in
  /// radians. The primaries are the night ones, as the base roles are.
  static double paletteHueShift(AppPalette palette) =>
      Oklab.fromColor(paletteTokens[palette]!.dark.primary).hue -
      Oklab.fromColor(tealDark.primary).hue;

  /// [color] with the hue turned by [radians], same lightness and chroma
  /// (less chroma if sRGB cannot show it). Almost grey colours are not
  /// turned.
  static Oklab rotateHue(Oklab color, double radians) {
    if (color.chroma < greyChroma) return color;
    return color.rotated(radians).fittedToSrgb();
  }

  /// The day version of a night colour: lighter, same chroma.
  static Oklab daylight(Oklab night) =>
      night.withLightness(0.20 + 0.80 * night.l).fittedToSrgb();

  /// The [dark] colour of a room under the yellow light, [amount] of the way
  /// to [casaLight] in OKLab (section 9.1).
  static Color lit(Color dark, double amount) => Oklab.lerp(
    Oklab.fromColor(dark),
    Oklab.fromColor(casaLight),
    amount,
  ).fittedToSrgb().toColor();

  @override
  CasaColors copyWith({
    Map<CasaRole, Color>? colors,
    Color? nightSky,
    Color? nightSkyLow,
    CasaSky? sky,
    Color? litBack,
    Color? litSide,
    Color? litFloor,
    double? glowOpacity,
    Color? sun,
  }) => CasaColors(
    {..._colors, ...?colors},
    palette: palette,
    time: time,
    nightSky: nightSky ?? this.nightSky,
    nightSkyLow: nightSkyLow ?? this.nightSkyLow,
    sky: sky ?? this.sky,
    litBack: litBack ?? this.litBack,
    litSide: litSide ?? this.litSide,
    litFloor: litFloor ?? this.litFloor,
    glowOpacity: glowOpacity ?? this.glowOpacity,
    sun: sun ?? this.sun,
  );

  @override
  CasaColors lerp(CasaColors? other, double t) {
    if (other == null) return this;
    return CasaColors(
      {
        for (final role in CasaRole.values)
          role: Color.lerp(this[role], other[role], t)!,
      },
      palette: t < 0.5 ? palette : other.palette,
      time: t < 0.5 ? time : other.time,
      nightSky: Color.lerp(nightSky, other.nightSky, t)!,
      nightSkyLow: Color.lerp(nightSkyLow, other.nightSkyLow, t)!,
      sky: CasaSky.lerp(sky, other.sky, t),
      litBack: Color.lerp(litBack, other.litBack, t)!,
      litSide: Color.lerp(litSide, other.litSide, t)!,
      litFloor: Color.lerp(litFloor, other.litFloor, t)!,
      glowOpacity: glowOpacity + (other.glowOpacity - glowOpacity) * t,
      sun: Color.lerp(sun, other.sun, t)!,
    );
  }
}

/// The sky behind the hub house at a time of the day (`docs/spec/stile.md`,
/// section 9.4): a gradient from [top] to [bottom] and two diagonal bands.
@immutable
class CasaSky {
  const new({
    required this.top,
    required this.bottom,
    required this.band1,
    required this.band2,
    required this.bandOpacity,
  });

  /// The sky of [palette] at [time]. The night is the one of section 9.2;
  /// the day has the hue of the bands, lighter; dawn and sunset are halfway,
  /// with some orange.
  factory of(AppPalette palette, CasaTime time) {
    final hue = CasaColors.compute(
      CasaRole.banda1,
      palette,
      CasaTime.night,
    ).hue;
    final night = [
      Oklab.fromColor(casaNightSky[palette]!),
      Oklab.fromColor(casaNightSkyLow[palette]!),
      CasaColors.compute(CasaRole.banda1, palette, CasaTime.night),
      CasaColors.compute(CasaRole.banda2, palette, CasaTime.night),
    ];
    final day = [
      for (final (l, c) in dayLightnessChroma)
        Oklab.fromLch(l, c, hue).fittedToSrgb(),
    ];
    Color color(int i) => switch (time) {
      // The tokens as they are, without a round trip through OKLab.
      CasaTime.night when i == 0 => casaNightSky[palette]!,
      CasaTime.night when i == 1 => casaNightSkyLow[palette]!,
      CasaTime.night => night[i].toColor(),
      CasaTime.day => day[i].toColor(),
      CasaTime.dawn || CasaTime.sunset => Oklab.lerp(
        Oklab.lerp(night[i], day[i], 0.5),
        Oklab.fromColor(casaSunsetSky),
        orange[i],
      ).fittedToSrgb().toColor(),
    };
    return CasaSky(
      top: color(0),
      bottom: color(1),
      band1: color(2),
      band2: color(3),
      bandOpacity: switch (time) {
        CasaTime.night => 1,
        CasaTime.day => dayBandOpacity,
        CasaTime.dawn || CasaTime.sunset => dawnBandOpacity,
      },
    );
  }

  /// The colour between [a] and [b] at [t].
  factory lerp(CasaSky a, CasaSky b, double t) => CasaSky(
    top: Color.lerp(a.top, b.top, t)!,
    bottom: Color.lerp(a.bottom, b.bottom, t)!,
    band1: Color.lerp(a.band1, b.band1, t)!,
    band2: Color.lerp(a.band2, b.band2, t)!,
    bandOpacity: a.bandOpacity + (b.bandOpacity - a.bandOpacity) * t,
  );

  /// Lightness and chroma by day of the top, the bottom and the two bands.
  static const List<(double, double)> dayLightnessChroma = [
    (0.60, 0.055),
    (0.80, 0.036),
    (0.64, 0.05),
    (0.69, 0.045),
  ];

  /// How far top, bottom and the two bands lean towards [casaSunsetSky] at
  /// dawn and sunset.
  static const List<double> orange = [0.10, 0.22, 0.12, 0.16];

  /// The bands are only hinted at by day, half seen at dawn and sunset.
  static const double dayBandOpacity = 0.5;
  static const double dawnBandOpacity = 0.7;

  final Color top;
  final Color bottom;
  final Color band1;
  final Color band2;
  final double bandOpacity;

  @override
  bool operator ==(Object other) =>
      other is CasaSky &&
      other.top == top &&
      other.bottom == bottom &&
      other.band1 == band1 &&
      other.band2 == band2 &&
      other.bandOpacity == bandOpacity;

  @override
  int get hashCode => Object.hash(top, bottom, band1, band2, bandOpacity);
}

extension CasaColorsContext on BuildContext {
  /// The [CasaColors] of the current theme.
  CasaColors get casaColors => Theme.of(this).extension<CasaColors>()!;
}
