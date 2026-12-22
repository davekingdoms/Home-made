import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/features/hub/sky/weather_license.dart';
import 'package:homemade/features/location/location_access.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/location/location_screen.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/location_settings_screen.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// A day of the invented household, at 10 in the morning.
final _now = DateTime(2031, 3, 15, 10);

/// A device that chose [choice] in A11, or skipped it.
MemoryLocalStore _store([LocationChoice? choice]) {
  final store = MemoryLocalStore();
  if (choice != null) {
    store.values[StartupGate.locationChoiceKey] = jsonEncode(choice.toJson());
  }
  return store;
}

final _device = LocationChoice.device(savedAt: _now);

final _city = LocationChoice.city(
  const ChosenCity(
    id: 1001,
    name: 'Cittaprova',
    detail: 'Regione di prova · Italia',
    latitude: 45.46,
    longitude: 9.19,
  ),
  savedAt: _now,
);

/// The house of the preview of I3.
HubHouse _preview(WidgetTester tester) => tester.widget<HubHouse>(
  find.descendant(
    of: find.byType(AppearanceScreen),
    matching: find.byType(HubHouse),
  ),
);

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Switch _skySwitch(WidgetTester tester) => tester.widget<Switch>(
  find.descendant(
    of: find.ancestor(
      of: find.text(skySwitchLabel),
      matching: find.byType(MergeSemantics),
    ),
    matching: find.byType(Switch),
  ),
);

void main() {
  usePhoneWindow();

  group('I3, the sky', () {
    testWidgets('on with a city: the preview has the sky of the hour', (
      tester,
    ) async {
      final store = _store(_city);
      // From the hub, which reads the sky and the weather.
      final router = await pumpApp(tester, store: store, now: _now);
      unawaited(router.push('/settings/appearance'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(skySwitchLabel));
      await tester.pumpAndSettle();

      expect(_skySwitch(tester).value, isTrue);
      expect(find.text('Cittaprova'), findsOneWidget);
      expect(_preview(tester).time, isNot(CasaTime.night));
      // Any weather but the clear sky moves: the settling would not end.
      expect(_preview(tester).weather, CasaWeather.clear);

      await _tapVisible(tester, find.text(skySwitchLabel));
      expect(_skySwitch(tester).value, isFalse);
      expect(store.values[StartupGate.skyKey], 'off');
      expect(_preview(tester).time, CasaTime.night);

      await _tapVisible(tester, find.text(skySwitchLabel));
      expect(_skySwitch(tester).value, isTrue);
      expect(_preview(tester).time, isNot(CasaTime.night));
    });

    testWidgets('off after "Salta": on opens Posizione', (tester) async {
      final router = await pumpApp(
        tester,
        location: '/settings/appearance',
        store: _store(),
        now: _now,
      );
      await tester.ensureVisible(find.text(skySwitchLabel));
      await tester.pumpAndSettle();
      expect(_skySwitch(tester).value, isFalse);
      expect(find.text(noChoiceLabel), findsOneWidget);
      expect(_preview(tester).time, CasaTime.night);

      await _tapVisible(tester, find.text(skySwitchLabel));
      expect(find.byType(LocationSettingsScreen), findsOneWidget);

      // Back without a choice: still off.
      router.pop();
      await tester.pumpAndSettle();
      expect(_skySwitch(tester).value, isFalse);
    });

    testWidgets('"Posizione" shows the device and opens I3.1', (tester) async {
      await pumpApp(
        tester,
        location: '/settings/appearance',
        store: _store(_device),
        now: _now,
      );

      await _tapVisible(tester, find.text('Questo dispositivo'));
      expect(find.byType(LocationSettingsScreen), findsOneWidget);
    });
  });

  group('I3.1, Posizione', () {
    Future<({MemoryLocalStore store, FakeLocationAccess access})> pump(
      WidgetTester tester, {
      LocationChoice? choice,
      LocationAccessResult result = LocationAccessResult.granted,
    }) async {
      final store = _store(choice);
      final access = FakeLocationAccess(result: result);
      await pumpApp(
        tester,
        location: locationSettingsPath,
        store: store,
        locationAccess: access,
        now: _now,
      );
      return (store: store, access: access);
    }

    bool selected(WidgetTester tester, LocationChoiceKind kind) =>
        tester
            .widget<RadioGroup<LocationChoiceKind>>(
              find.byType(RadioGroup<LocationChoiceKind>),
            )
            .groupValue ==
        kind;

    testWidgets('the device asks the permission, then turns the sky on', (
      tester,
    ) async {
      final (:store, :access) = await pump(tester);
      expect(selected(tester, LocationChoiceKind.skipped), isTrue);

      await _tapVisible(tester, find.text(deviceChoiceLabel));
      expect(access.requests, 1);
      expect(store.locationChoice?.kind, LocationChoiceKind.device);
      expect(selected(tester, LocationChoiceKind.device), isTrue);
      expect(find.text(permissionDeniedText), findsNothing);
    });

    testWidgets('denied, it says so and opens the settings of Android', (
      tester,
    ) async {
      final (:store, :access) = await pump(
        tester,
        result: LocationAccessResult.denied,
      );

      await _tapVisible(tester, find.text(deviceChoiceLabel));
      expect(store.locationChoice?.kind, LocationChoiceKind.skipped);
      expect(find.text(permissionDeniedText), findsOneWidget);

      await _tapVisible(tester, find.text(openSettingsLabel));
      expect(access.settingsOpened, 1);
    });

    testWidgets('a city opens the search of A11, then comes back', (
      tester,
    ) async {
      final (:store, access: _) = await pump(tester);

      await _tapVisible(tester, find.text(cityChoiceLabel));
      expect(find.byType(CitySearchPhase), findsOneWidget);
      expect(find.text(skipLabel), findsNothing);

      await tester.enterText(find.byType(TextField), 'Cittaprova Marina');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cittaprova Marina').last);
      await tester.pumpAndSettle();

      expect(find.byType(CitySearchPhase), findsNothing);
      expect(store.locationChoice?.city?.name, 'Cittaprova Marina');
      expect(selected(tester, LocationChoiceKind.city), isTrue);
      expect(find.textContaining('Cittaprova Marina'), findsOneWidget);
    });

    testWidgets('back from the search stays on Posizione', (tester) async {
      await pump(tester);
      await _tapVisible(tester, find.text(cityChoiceLabel));
      expect(find.byType(CitySearchPhase), findsOneWidget);

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).last,
      );
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(find.byType(CitySearchPhase), findsNothing);
      expect(find.byType(LocationSettingsScreen), findsOneWidget);
    });

    testWidgets('"Nessuna" turns the sky off', (tester) async {
      final (:store, access: _) = await pump(tester, choice: _device);
      expect(selected(tester, LocationChoiceKind.device), isTrue);

      await _tapVisible(tester, find.text(noChoiceLabel));
      expect(store.locationChoice?.kind, LocationChoiceKind.skipped);
      expect(selected(tester, LocationChoiceKind.skipped), isTrue);
    });
  });

  test('the licences have the attribution of MET Norway', () async {
    registerWeatherLicense();
    final entries = await LicenseRegistry.licenses.toList();
    final met = entries.where((entry) => entry.packages.contains('MET Norway'));
    expect(met, isNotEmpty);
    expect(
      met.first.paragraphs.map((paragraph) => paragraph.text).join('\n'),
      allOf(contains('api.met.no'), contains('CC BY 4.0')),
    );
  });
}
