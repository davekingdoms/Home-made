@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/location/location_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone and an expanded window, where the column is
/// centred.
const _phone = Size(390, 844);
const _expanded = Size(1280, 800);

/// A fixed today, invented.
final _now = DateTime(2031, 3, 15, 10);

/// A window [size] dp wide and high, one pixel per dp, in [brightness]:
/// the app follows the system and starts in Teal.
void _window(
  WidgetTester tester,
  Size size, {
  Brightness brightness = Brightness.dark,
}) {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  setWindow(tester, size);
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// Pumps A11 on a device that never went through it, with the invented
/// cities.
Future<void> _pumpLocation(WidgetTester tester) =>
    pumpApp(tester, store: MemoryLocalStore(locationChosen: false), now: _now);

/// Opens the phase of the cities and writes [text], without the keyboard.
Future<void> _search(WidgetTester tester, String text) async {
  await tester.tap(find.text(chooseCityLabel));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), text);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

/// Location (A11) in Teal with the text at 100% (`docs/spec/accesso.md`,
/// section 9): the first phase, dark and light, on a phone and on an
/// expanded window; the phase of the cities with "Citt" and the three
/// invented cities, and with nothing found. Never the real list.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  group('the first phase', () {
    for (final MapEntry(key: name, value: window) in {
      'phone': _phone,
      'expanded': _expanded,
    }.entries) {
      testWidgets('$name window', (tester) async {
        _window(tester, window);
        await _pumpLocation(tester);

        await expectLater(
          find.byType(LocationScreen),
          matchesGoldenFile('goldens/location_ask_${name}_dark.png'),
        );
      });
    }

    testWidgets('in the light theme, the night scene, phone window', (
      tester,
    ) async {
      _window(tester, _phone, brightness: Brightness.light);
      await _pumpLocation(tester);

      await expectLater(
        find.byType(LocationScreen),
        matchesGoldenFile('goldens/location_ask_phone_light.png'),
      );
    });
  });

  group('the phase of the cities', () {
    testWidgets('"Citt" and three cities, phone window', (tester) async {
      _window(tester, _phone);
      await _pumpLocation(tester);
      await _search(tester, 'Citt');

      await expectLater(
        find.byType(LocationScreen),
        matchesGoldenFile('goldens/location_cities_phone_dark.png'),
      );
    });

    testWidgets('nothing found, phone window', (tester) async {
      _window(tester, _phone);
      await _pumpLocation(tester);
      await _search(tester, 'Zz');

      await expectLater(
        find.byType(LocationScreen),
        matchesGoldenFile('goldens/location_cities_none_phone_dark.png'),
      );
    });
  });
}
