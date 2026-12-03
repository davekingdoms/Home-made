import 'package:homemade/theme/oklab.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Time of the day the hub house is drawn in.
enum CasaTime {
  night,

  /// Dawn and sunset share the same colours.
  dawn,

  day,
}

/// Colours of the hub house, computed with the rule of section 9.2 of
/// `docs/spec/stile.md` from the Teal roles at night.
///
/// Phase 1 only draws the night ([CasaColors.of] with its default time); day
/// and dawn are ready for the variable sky of phase 1b.
@immutable
class CasaColors extends ThemeExtension<CasaColors> {
  const new(
    this._colors, {
    required this.nightSky,
    required this.nightSkyLow,
    required this.litBack,
    required this.litSide,
    required this.litFloor,
  });

  /// The house colours of [palette] at [time].
  factory of(AppPalette palette, [CasaTime time = CasaTime.night]) {
    final colors = {
      for (final role in CasaRole.values)
        role: compute(role, palette, time).toColor(),
    };
    return CasaColors(
      colors,
      nightSky: casaNightSky[palette]!,
      nightSkyLow: casaNightSkyLow[palette]!,
      litBack: lit(colors[CasaRole.buioFondo]!, casaLitBackAmount),
      litSide: lit(colors[CasaRole.buioLato]!, casaLitSideAmount),
      litFloor: lit(colors[CasaRole.buioPav]!, casaLitFloorAmount),
    );
  }

  final Map<CasaRole, Color> _colors;

  /// The night sky of the palette (section 9.2), behind the house at night;
  /// the variable sky of phase 1b computes the others.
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
    Color? litBack,
    Color? litSide,
    Color? litFloor,
  }) => CasaColors(
    {..._colors, ...?colors},
    nightSky: nightSky ?? this.nightSky,
    nightSkyLow: nightSkyLow ?? this.nightSkyLow,
    litBack: litBack ?? this.litBack,
    litSide: litSide ?? this.litSide,
    litFloor: litFloor ?? this.litFloor,
  );

  @override
  CasaColors lerp(CasaColors? other, double t) {
    if (other == null) return this;
    return CasaColors(
      {
        for (final role in CasaRole.values)
          role: Color.lerp(this[role], other[role], t)!,
      },
      nightSky: Color.lerp(nightSky, other.nightSky, t)!,
      nightSkyLow: Color.lerp(nightSkyLow, other.nightSkyLow, t)!,
      litBack: Color.lerp(litBack, other.litBack, t)!,
      litSide: Color.lerp(litSide, other.litSide, t)!,
      litFloor: Color.lerp(litFloor, other.litFloor, t)!,
    );
  }
}

extension CasaColorsContext on BuildContext {
  /// The [CasaColors] of the current theme.
  CasaColors get casaColors => Theme.of(this).extension<CasaColors>()!;
}
