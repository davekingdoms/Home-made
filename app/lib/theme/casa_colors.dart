import 'dart:math' as math;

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

/// Weather of the sky of the hub house (`docs/spec/stile.md`, section 9.4).
enum CasaWeather {
  clear,
  cloudy,
  rain,
  fog,
  snow;

  /// Any weather but [clear] greys the sky.
  bool get isBad => this != clear;

  /// The moon, the sun and the stars show only with [clear] and [cloudy].
  bool get showsSky => this == clear || this == cloudy;

  /// Clouds pass with [cloudy], [rain] and [snow].
  bool get hasClouds => this == cloudy || this == rain || this == snow;

  /// Whether something moves in the sky: anything but [clear].
  bool get moves => this != clear;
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
    required this.weatherColors,
    this.weather = CasaWeather.clear,
  });

  /// The house colours of [palette] at [time], under [weather].
  factory of(
    AppPalette palette, [
    CasaTime time = CasaTime.night,
    CasaWeather weather = CasaWeather.clear,
  ]) {
    final sky = CasaSky.of(palette, time, weather);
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
      sky: sky,
      litBack: lit(colors[CasaRole.buioFondo]!, casaLitBackAmount),
      litSide: lit(colors[CasaRole.buioLato]!, casaLitSideAmount),
      litFloor: lit(colors[CasaRole.buioPav]!, casaLitFloorAmount),
      glowOpacity: switch (time) {
        CasaTime.night => casaGlowOpacity,
        CasaTime.dawn || CasaTime.sunset => casaGlowOpacityDawn,
        CasaTime.day => casaGlowOpacityDay,
      },
      sun: sunOf(palette, time),
      weather: weather,
      weatherColors: CasaWeatherColors.of(sky, time),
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

  /// The weather the sky is drawn with.
  final CasaWeather weather;

  /// Clouds, rain, snow and fog of [weather] at [time].
  final CasaWeatherColors weatherColors;

  static final Map<(AppPalette, CasaTime, CasaWeather), CasaColors> _cache = {};

  /// The colours of the same palette at [time] under [weather], computed
  /// once.
  CasaColors at(CasaTime time, [CasaWeather weather = CasaWeather.clear]) =>
      time == this.time && weather == this.weather
      ? this
      : _cache.putIfAbsent((
          palette,
          time,
          weather,
        ), () => CasaColors.of(palette, time, weather));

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
    weather: weather,
    weatherColors: weatherColors,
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
      weather: t < 0.5 ? weather : other.weather,
      weatherColors: CasaWeatherColors.lerp(
        weatherColors,
        other.weatherColors,
        t,
      ),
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
  /// with some orange. Under bad [weather] it loses most of its chroma.
  factory of(
    AppPalette palette,
    CasaTime time, [
    CasaWeather weather = CasaWeather.clear,
  ]) {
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
    Color greyed(int i) => weather.isBad
        ? Oklab.fromColor(color(i)).scaledChroma(badWeatherChroma).toColor()
        : color(i);
    final bands = switch (time) {
      CasaTime.night => 1.0,
      CasaTime.day => dayBandOpacity,
      CasaTime.dawn || CasaTime.sunset => dawnBandOpacity,
    };
    return CasaSky(
      top: greyed(0),
      bottom: greyed(1),
      band1: greyed(2),
      band2: greyed(3),
      bandOpacity: weather.isBad ? bands * badWeatherBands : bands,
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

  /// With bad weather the sky keeps this much of its chroma, and the bands
  /// this much of their opacity.
  static const double badWeatherChroma = 0.4;
  static const double badWeatherBands = 0.5;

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

/// Colours of the weather in the sky of the hub house (`docs/spec/stile.md`,
/// section 9.4), from the sky they are drawn on.
@immutable
class CasaWeatherColors {
  const new({
    required this.cloudFar,
    required this.cloud,
    required this.drop,
    required this.snow,
    required this.snowShade,
    required this.snowSide,
    required this.fog,
  });

  /// The colours on [sky] at [time]: clouds a tone lighter than the sky,
  /// drops greyer and lighter than its bottom, snow of its own, a little of
  /// the sky in its shade, fog lighter than the bottom.
  factory of(CasaSky sky, CasaTime time) {
    final top = Oklab.fromColor(sky.top);
    final bottom = Oklab.fromColor(sky.bottom);
    final day = time == CasaTime.day;
    final night = time == CasaTime.night;
    final snow = switch (time) {
      CasaTime.day => casaSnowDay,
      CasaTime.dawn || CasaTime.sunset => casaSnowDusk,
      CasaTime.night => casaSnowNight,
    };
    Color towardsSky(double amount) =>
        Oklab.lerp(Oklab.fromColor(snow), top, amount).fittedToSrgb().toColor();
    return CasaWeatherColors(
      cloudFar: _lighter(Oklab.lerp(top, bottom, 0.5), 0.05),
      cloud: _lighter(top, night ? 0.08 : 0.10),
      drop: _lighter(bottom.scaledChroma(dropChroma), day ? 0.14 : 0.22),
      snow: snow,
      snowShade: towardsSky(snowShadeSky),
      snowSide: towardsSky(snowSideSky),
      fog: _lighter(bottom, day ? 0.07 : 0.12),
    );
  }

  /// The colour between [a] and [b] at [t].
  factory lerp(CasaWeatherColors a, CasaWeatherColors b, double t) =>
      CasaWeatherColors(
        cloudFar: Color.lerp(a.cloudFar, b.cloudFar, t)!,
        cloud: Color.lerp(a.cloud, b.cloud, t)!,
        drop: Color.lerp(a.drop, b.drop, t)!,
        snow: Color.lerp(a.snow, b.snow, t)!,
        snowShade: Color.lerp(a.snowShade, b.snowShade, t)!,
        snowSide: Color.lerp(a.snowSide, b.snowSide, t)!,
        fog: Color.lerp(a.fog, b.fog, t)!,
      );

  /// How much of the top of the sky the snow takes in its shade and on its
  /// sides.
  static const double snowShadeSky = 0.35;
  static const double snowSideSky = 0.55;

  /// The drops keep this much of the chroma of the bottom of the sky.
  static const double dropChroma = 0.5;

  /// Lightness is not raised past this.
  static const double maxLightness = 0.97;

  static Color _lighter(Oklab color, double amount) => color
      .withLightness(math.min(maxLightness, color.l + amount))
      .fittedToSrgb()
      .toColor();

  /// The far clouds, at 70%, and the near ones, at 95%.
  final Color cloudFar;
  final Color cloud;

  /// The rain, at 75%.
  final Color drop;

  /// Snow where the light falls, in the shade and on the sides.
  final Color snow;
  final Color snowShade;
  final Color snowSide;

  /// The banks of fog.
  final Color fog;
}

extension CasaColorsContext on BuildContext {
  /// The [CasaColors] of the current theme.
  CasaColors get casaColors => Theme.of(this).extension<CasaColors>()!;
}
