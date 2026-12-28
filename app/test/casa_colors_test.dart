import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/oklab.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/spec.dart';

/// Every colour written in the tokens: the eight combinations, the fixed
/// colours and the house.
List<Color> _tokenColors() => [
  for (final (palette, brightness) in combinations)
    ...tokensOf(palette, brightness).byRole.values,
  ...casaTealNight.values,
  ...casaNightSkyLow.values,
  casaLight,
  casaLitGlass,
  casaLampShade,
  nastroGiallo,
  nastroNero,
  counterBadgeDark,
  onCounterBadgeDark,
  casaSunset,
  casaSunsetSky,
  casaSnowDay,
  casaSnowDusk,
  casaSnowNight,
];

/// Opaque sRGB colours spread over the whole cube, greys included.
List<Color> _colorGrid() => [
  for (var r = 0; r <= 255; r += 17)
    for (var g = 0; g <= 255; g += 17)
      for (var b = 0; b <= 255; b += 17) Color.fromARGB(255, r, g, b),
  for (var v = 0; v <= 255; v++) Color.fromARGB(255, v, v, v),
];

Color _opaque(Color color) => color.withValues(alpha: 1);

/// Matches an angle in radians equal to [expected], whole turns apart.
Matcher _sameAngleAs(double expected) => predicate<double>((angle) {
  final turns = (angle - expected) / (2 * math.pi);
  return (turns - turns.roundToDouble()).abs() < 1e-6;
}, 'the same angle as $expected');

void main() {
  group('OKLab', () {
    test('sRGB to OKLab and back loses nothing', () {
      for (final color in [..._tokenColors(), ..._colorGrid()]) {
        expect(
          Oklab.fromColor(color).toColor(),
          _opaque(color),
          reason: '$color',
        );
      }
    });

    test('black, white and greys have no chroma', () {
      expect(Oklab.fromColor(Colors.black).l, closeTo(0, 1e-6));
      expect(Oklab.fromColor(Colors.white).l, closeTo(1, 1e-6));
      for (var v = 0; v <= 255; v += 15) {
        final grey = Oklab.fromColor(Color.fromARGB(255, v, v, v));
        expect(grey.chroma, lessThan(1e-4), reason: '$v');
      }
    });

    test('rotating the hue keeps lightness and chroma', () {
      final color = Oklab.fromColor(tealDark.primaryContainer);
      final rotated = color.rotated(math.pi / 3);

      expect(rotated.l, closeTo(color.l, 1e-12));
      expect(rotated.chroma, closeTo(color.chroma, 1e-12));
      expect(rotated.hue, _sameAngleAs(color.hue + math.pi / 3));
    });

    test('fitting to sRGB only reduces the chroma', () {
      // More chroma than sRGB can show at this lightness.
      final vivid = Oklab.fromLch(0.7, 0.4, 2.5);
      expect(vivid.isInSrgbGamut, isFalse);

      final fitted = vivid.fittedToSrgb();
      expect(fitted.isInSrgbGamut, isTrue);
      expect(fitted.l, closeTo(vivid.l, 1e-12));
      expect(fitted.hue, _sameAngleAs(vivid.hue));
      expect(fitted.chroma, lessThan(vivid.chroma));
      // As much chroma as fits: a little more is already out.
      expect(
        Oklab.fromLch(
          fitted.l,
          fitted.chroma + 0.005,
          fitted.hue,
        ).isInSrgbGamut,
        isFalse,
      );

      final inside = Oklab.fromColor(tealDark.primary);
      expect(inside.fittedToSrgb(), inside);
    });
  });

  group('house colours', () {
    final spec = readCasaRoles();

    test('the roles are those of section 9.2, in order', () {
      expect(CasaRole.values.map((role) => role.name), spec.keys);
      expect(spec, hasLength(39));
      expect(
        casaTealNight.map((role, color) => MapEntry(role.name, color)),
        spec,
      );
    });

    test('the night sky of each palette is the one of section 9.2', () {
      expect(readNightSky(), {
        for (final MapEntry(key: palette, value: sky) in casaNightSky.entries)
          palette.label: sky,
      });
      for (final palette in AppPalette.values) {
        expect(CasaColors.of(palette).nightSky, casaNightSky[palette]);
      }
    });

    test('the bottom of the night sky is the one of section 9.2', () {
      expect(readNightSkyLow(), {
        for (final MapEntry(key: palette, value: sky)
            in casaNightSkyLow.entries)
          palette.label: sky,
      });
      for (final palette in AppPalette.values) {
        expect(CasaColors.of(palette).nightSkyLow, casaNightSkyLow[palette]);
      }
    });

    test('the hill turns with the palette', () {
      expect(
        {
          for (final palette in AppPalette.values)
            palette: CasaColors.of(palette)[CasaRole.collina],
        },
        {
          AppPalette.teal: const Color(0xFF162A2C),
          AppPalette.dollari: const Color(0xFF20291D),
          AppPalette.mauriziani: const Color(0xFF282331),
          AppPalette.brescia: const Color(0xFF322124),
        },
      );
    });

    test('a lit room is its dark roles under the yellow light', () {
      const expected = <AppPalette, List<Color>>{
        AppPalette.teal: [
          Color(0xFF857645),
          Color(0xFF6A613C),
          Color(0xFF9B874C),
        ],
        AppPalette.dollari: [
          Color(0xFF88753B),
          Color(0xFF6E6032),
          Color(0xFF9F8641),
        ],
        AppPalette.mauriziani: [
          Color(0xFF8B7248),
          Color(0xFF725D3F),
          Color(0xFFA28450),
        ],
        AppPalette.brescia: [
          Color(0xFF90713F),
          Color(0xFF775B36),
          Color(0xFFA78246),
        ],
      };
      for (final MapEntry(key: palette, value: colors) in expected.entries) {
        final casa = CasaColors.of(palette);
        expect(
          [casa.litBack, casa.litSide, casa.litFloor],
          colors,
          reason: palette.name,
        );
      }
    });

    test('Teal at night gives exactly the roles of section 9.2', () {
      final casa = CasaColors.of(AppPalette.teal);
      for (final role in CasaRole.values) {
        expect(casa[role], spec[role.name], reason: role.name);
      }
      expect(CasaColors.paletteHueShift(AppPalette.teal), 0);
    });

    test('almost grey roles are not rotated', () {
      const turn = math.pi / 2;
      final greys = [
        for (var v = 0; v <= 255; v += 51)
          Oklab.fromColor(Color.fromARGB(255, v, v, v)),
        // Barely tinted, under the threshold.
        const Oklab(0.5, 0.005, -0.004),
        Oklab.fromLch(0.3, CasaColors.greyChroma - 0.0001, 1),
      ];
      for (final grey in greys) {
        expect(CasaColors.rotateHue(grey, turn), grey, reason: '$grey');
      }

      // Above the threshold the hue turns.
      final tinted = Oklab.fromLch(0.3, CasaColors.greyChroma + 0.0001, 1);
      final rotated = CasaColors.rotateHue(tinted, turn);
      expect(rotated, isNot(tinted));
      expect(rotated.hue, _sameAngleAs(tinted.hue + turn));
    });

    test('the other palettes turn the hue by that of their primary', () {
      for (final palette in AppPalette.values.skip(1)) {
        final shift = CasaColors.paletteHueShift(palette);
        final primaryHue = Oklab.fromColor(paletteTokens[palette]!.dark.primary)
            .hue;
        final tealHue = Oklab.fromColor(tealDark.primary).hue;
        expect(shift, closeTo(primaryHue - tealHue, 1e-12));
        expect(shift, isNot(0));

        for (final role in CasaRole.values) {
          final teal = CasaColors.compute(
            role,
            AppPalette.teal,
            CasaTime.night,
          );
          final night = CasaColors.compute(role, palette, CasaTime.night);
          final reason = '${palette.name} ${role.name}';

          // Same lightness; same chroma, or less to stay inside sRGB.
          expect(night.l, closeTo(teal.l, 1e-9), reason: reason);
          expect(
            night.chroma,
            lessThanOrEqualTo(teal.chroma + 1e-9),
            reason: reason,
          );
          expect(night.hue, _sameAngleAs(teal.hue + shift), reason: reason);
        }
      }
    });

    test('no colour is out of the sRGB gamut', () {
      for (final palette in AppPalette.values) {
        for (final time in CasaTime.values) {
          for (final role in CasaRole.values) {
            final color = CasaColors.compute(role, palette, time);
            final reason = '${palette.name} ${time.name} ${role.name}';

            expect(color.isInSrgbGamut, isTrue, reason: reason);
            // Rounding to 8 bits moves it by less than a step.
            final rounded = Oklab.fromColor(color.toColor());
            expect(rounded.l, closeTo(color.l, 0.005), reason: reason);
            expect(rounded.a, closeTo(color.a, 0.005), reason: reason);
            expect(rounded.b, closeTo(color.b, 0.005), reason: reason);
          }
        }
      }
    });

    test('day is lighter, with the lightness of the rule', () {
      for (final palette in AppPalette.values) {
        for (final role in CasaRole.values) {
          final night = CasaColors.compute(role, palette, CasaTime.night);
          final day = CasaColors.compute(role, palette, CasaTime.day);
          final reason = '${palette.name} ${role.name}';

          expect(day.l, closeTo(0.20 + 0.80 * night.l, 1e-9), reason: reason);
          expect(
            day.chroma,
            lessThanOrEqualTo(night.chroma + 1e-9),
            reason: reason,
          );
        }
      }
    });

    test('dawn is between night and day, 12% towards the sunset colour', () {
      final sunset = Oklab.fromColor(casaSunset);
      for (final palette in AppPalette.values) {
        for (final role in CasaRole.values) {
          final night = CasaColors.compute(role, palette, CasaTime.night);
          final day = CasaColors.compute(role, palette, CasaTime.day);
          final dawn = CasaColors.compute(role, palette, CasaTime.dawn);
          final expected = Oklab.lerp(
            Oklab.lerp(night, day, 0.5),
            sunset,
            CasaColors.sunsetAmount,
          );
          final reason = '${palette.name} ${role.name}';

          expect(CasaColors.sunsetAmount, 0.12);
          expect(dawn.l, closeTo(expected.l, 1e-9), reason: reason);
          expect(dawn.hue, _sameAngleAs(expected.hue), reason: reason);
          expect(
            dawn.chroma,
            lessThanOrEqualTo(expected.chroma + 1e-9),
            reason: reason,
          );
        }
      }
    });

    test('the theme extension reads, copies and blends the roles', () {
      final teal = CasaColors.of(AppPalette.teal);
      final dollari = CasaColors.of(AppPalette.dollari);

      expect(teal.lerp(dollari, 0)[CasaRole.tetto], teal[CasaRole.tetto]);
      expect(teal.lerp(dollari, 1)[CasaRole.tetto], dollari[CasaRole.tetto]);
      expect(teal.lerp(null, 0.5), same(teal));

      final copy = teal.copyWith(colors: {CasaRole.tetto: Colors.black});
      expect(copy[CasaRole.tetto], Colors.black);
      expect(copy[CasaRole.muro], teal[CasaRole.muro]);

      for (final read in <Color Function(CasaColors)>[
        (casa) => casa.nightSky,
        (casa) => casa.nightSkyLow,
        (casa) => casa.litBack,
        (casa) => casa.litSide,
        (casa) => casa.litFloor,
      ]) {
        expect(read(teal.lerp(dollari, 0)), read(teal));
        expect(read(teal.lerp(dollari, 1)), read(dollari));
        expect(read(copy), read(teal));
      }
      final recoloured = teal.copyWith(
        nightSkyLow: Colors.black,
        litBack: Colors.red,
        litSide: Colors.green,
        litFloor: Colors.blue,
      );
      expect(recoloured.nightSkyLow, Colors.black);
      expect(recoloured.litBack, Colors.red);
      expect(recoloured.litSide, Colors.green);
      expect(recoloured.litFloor, Colors.blue);
    });
  });

  group('weather', () {
    test('bad weather keeps 40% of the chroma of the sky and half of the '
        'bands', () {
      for (final palette in AppPalette.values) {
        for (final time in CasaTime.values) {
          final clear = CasaSky.of(palette, time);
          for (final weather in CasaWeather.values.where((w) => w.isBad)) {
            final bad = CasaSky.of(palette, time, weather);
            for (final (a, b) in [
              (clear.top, bad.top),
              (clear.bottom, bad.bottom),
              (clear.band1, bad.band1),
            ]) {
              final before = Oklab.fromColor(a);
              final after = Oklab.fromColor(b);
              expect(after.l, closeTo(before.l, 0.01));
              expect(after.chroma, closeTo(before.chroma * 0.4, 0.01));
            }
            expect(bad.bandOpacity, clear.bandOpacity * 0.5);
          }
        }
      }
    });

    test('clouds are lighter than the sky, snow has its own colour', () {
      for (final time in CasaTime.values) {
        final casa = CasaColors.of(AppPalette.teal, time, CasaWeather.snow);
        final top = Oklab.fromColor(casa.sky.top);
        expect(Oklab.fromColor(casa.weatherColors.cloud).l, greaterThan(top.l));
        expect(casa.weatherColors.snow, switch (time) {
          CasaTime.day => casaSnowDay,
          CasaTime.dawn || CasaTime.sunset => casaSnowDusk,
          CasaTime.night => casaSnowNight,
        });
      }
    });

    test('each weather is computed once, the theme stays clear', () {
      final night = CasaColors.of(AppPalette.teal);
      expect(night.weather, CasaWeather.clear);
      final rain = night.at(CasaTime.day, CasaWeather.rain);
      expect(rain.weather, CasaWeather.rain);
      expect(night.at(CasaTime.day, CasaWeather.rain), same(rain));
      expect(night.at(CasaTime.night), same(night));
    });
  });

  group('sky', () {
    test('sunset has the colours of dawn', () {
      for (final palette in AppPalette.values) {
        for (final role in CasaRole.values) {
          expect(
            CasaColors.compute(role, palette, CasaTime.sunset),
            CasaColors.compute(role, palette, CasaTime.dawn),
          );
        }
      }
    });

    test('at night the sky is the one of section 9.2, with the bands', () {
      for (final palette in AppPalette.values) {
        final casa = CasaColors.of(palette);
        expect(casa.sky.top, casaNightSky[palette]);
        expect(casa.sky.bottom, casaNightSkyLow[palette]);
        expect(casa.sky.band1, casa[CasaRole.banda1]);
        expect(casa.sky.band2, casa[CasaRole.banda2]);
        expect(casa.sky.bandOpacity, 1);
        expect(casa.glowOpacity, 0.18);
      }
    });

    test('by day the sky has the hue of the bands, 0.60 on top and 0.80 '
        'below', () {
      for (final palette in AppPalette.values) {
        final sky = CasaSky.of(palette, CasaTime.day);
        final band = CasaColors.compute(
          CasaRole.banda1,
          palette,
          CasaTime.night,
        );
        final top = Oklab.fromColor(sky.top);
        final bottom = Oklab.fromColor(sky.bottom);
        expect(top.l, closeTo(0.60, 0.005), reason: palette.name);
        expect(bottom.l, closeTo(0.80, 0.005), reason: palette.name);
        expect(top.hue, closeTo(band.hue, 0.02), reason: palette.name);
        expect(sky.bandOpacity, 0.5);
      }
      expect(CasaColors.of(AppPalette.teal, CasaTime.day).glowOpacity, 0.08);
    });

    test('at dawn and sunset the sky leans to the orange, more below', () {
      final orange = Oklab.fromColor(casaSunsetSky);
      for (final palette in AppPalette.values) {
        final night = CasaSky.of(palette, CasaTime.night);
        final day = CasaSky.of(palette, CasaTime.day);
        final dawn = CasaSky.of(palette, CasaTime.dawn);
        for (final (pick, amount) in <(Color Function(CasaSky), double)>[
          ((sky) => sky.top, 0.10),
          ((sky) => sky.bottom, 0.22),
        ]) {
          final expected = Oklab.lerp(
            Oklab.lerp(
              Oklab.fromColor(pick(night)),
              Oklab.fromColor(pick(day)),
              0.5,
            ),
            orange,
            amount,
          );
          expect(
            Oklab.fromColor(pick(dawn)).l,
            closeTo(expected.l, 0.005),
            reason: palette.name,
          );
        }
        expect(CasaSky.of(palette, CasaTime.sunset), dawn);
        expect(dawn.bandOpacity, 0.7);
      }
      expect(CasaColors.of(AppPalette.teal, CasaTime.dawn).glowOpacity, 0.12);
    });

    test('the colours at another time are computed once', () {
      final teal = CasaColors.of(AppPalette.teal);
      expect(teal.at(CasaTime.night), same(teal));
      expect(teal.at(CasaTime.day), same(teal.at(CasaTime.day)));
      expect(teal.at(CasaTime.day).time, CasaTime.day);
      expect(teal.at(CasaTime.day).palette, AppPalette.teal);
    });

    test('the sun is lighter than the accent, and orange when low', () {
      final day = Oklab.fromColor(
        CasaColors.of(AppPalette.teal, CasaTime.day).sun,
      );
      final dawn = Oklab.fromColor(
        CasaColors.of(AppPalette.teal, CasaTime.dawn).sun,
      );
      expect(day.l, greaterThan(0.9));
      expect(dawn.b, greaterThan(day.b));
    });
  });
}
