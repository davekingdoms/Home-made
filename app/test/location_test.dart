import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/location_scene.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/location/location_access.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/location/location_screen.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/features/startup/startup_state.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// A fixed today, invented.
final _now = DateTime(2031, 3, 15, 10);

/// The app on a device that never went through A11, for an account that has
/// done every other step: it opens A11.
Future<({MemoryLocalStore store, FakeLocationAccess access})> _pump(
  WidgetTester tester, {
  FakeLocationAccess? access,
  FakeCitySource? cities,
}) async {
  final store = MemoryLocalStore(locationChosen: false);
  final locationAccess = access ?? FakeLocationAccess();
  final router = await pumpApp(
    tester,
    store: store,
    locationAccess: locationAccess,
    cities: cities,
    now: _now,
  );
  expect(router.location, '/location');
  return (store: store, access: locationAccess);
}

/// Opens the phase of the cities from the first one.
Future<void> _openCities(WidgetTester tester) async {
  await tester.tap(find.text(chooseCityLabel));
  await tester.pumpAndSettle();
}

Finder get _searchField => find.byType(TextField);

void main() {
  usePhoneWindow();

  group('the first phase', () {
    testWidgets('shows the scene, the texts and the two buttons', (
      tester,
    ) async {
      await _pump(tester);

      expect(find.byType(LocationScene), findsOneWidget);
      expect(find.text(locationTitle), findsOneWidget);
      expect(find.text(locationText), findsOneWidget);
      expect(find.text(allowLabel), findsOneWidget);
      expect(find.text(chooseCityLabel), findsOneWidget);
      expect(find.text(locationLaterText), findsOneWidget);
      // No bar, no menu.
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('the scene is hidden from the screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);

      final scene = tester.getSemantics(find.byType(LocationScene));
      expect(scene.label, isNot(contains('casa')));
      expect(find.bySemanticsLabel(locationTitle), findsOneWidget);
      semantics.dispose();
    });

    for (final result in [
      LocationAccessResult.granted,
      LocationAccessResult.alreadyGranted,
    ]) {
      testWidgets('"Consenti" ${result.name}: the hub, the permission saved', (
        tester,
      ) async {
        final (:store, :access) = await _pump(
          tester,
          access: FakeLocationAccess(result: result),
        );

        await tester.tap(find.text(allowLabel));
        await tester.pumpAndSettle();

        expect(access.requests, 1);
        expect(find.byType(HubScreen), findsOneWidget);
        expect(store.locationChoice?.kind, LocationChoiceKind.device);
        expect(store.locationChoice?.city, isNull);
      });
    }

    for (final result in [
      LocationAccessResult.denied,
      LocationAccessResult.deniedForever,
      LocationAccessResult.failed,
    ]) {
      testWidgets('"Consenti" ${result.name}: the phase of the cities', (
        tester,
      ) async {
        final (:store, access: _) = await _pump(
          tester,
          access: FakeLocationAccess(result: result),
        );

        await tester.tap(find.text(allowLabel));
        await tester.pumpAndSettle();

        expect(find.text(cityTitle), findsOneWidget);
        expect(_searchField, findsOneWidget);
        // Not done: only a city or "Salta" end the step.
        expect(store.locationChoice, isNull);
      });
    }

    testWidgets('"Consenti" is off while the system asks', (tester) async {
      final access = FakeLocationAccess()..gate = Completer<void>();
      await _pump(tester, access: access);

      await tester.tap(find.text(allowLabel));
      await tester.pump();

      final allow = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(allowLabel),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      expect(allow.onPressed, isNull);
      await tester.tap(find.text(allowLabel), warnIfMissed: false);
      expect(access.requests, 1);

      access.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(HubScreen), findsOneWidget);
    });

    testWidgets('"Scegli una città" opens the cities without asking', (
      tester,
    ) async {
      final (store: _, :access) = await _pump(tester);

      await _openCities(tester);

      expect(find.text(cityTitle), findsOneWidget);
      expect(access.requests, 0);
    });

    testWidgets('back of Android leaves A11 as it is', (tester) async {
      final (:store, access: _) = await _pump(tester);

      await systemBack(tester);

      expect(find.text(locationTitle), findsOneWidget);
      expect(store.locationChoice, isNull);
    });
  });

  group('A11 at 390 × 844', () {
    setUpAll(loadAppFonts);

    testWidgets('keeps the measures of the board', (tester) async {
      setWindow(tester, const Size(390, 844));
      await _pump(tester);

      final scene = tester.getRect(find.byType(LocationScene));
      expect(scene, const Rect.fromLTWH(16, 64, 358, 200));
      final allow = tester.getRect(
        find.ancestor(
          of: find.text(allowLabel),
          matching: find.byType(FilledButton),
        ),
      );
      expect(allow.height, LocationScreen.allowHeight);
      final choose = tester.getRect(
        find.ancestor(
          of: find.text(chooseCityLabel),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(choose.height, LocationScreen.chooseHeight);
      expect(choose.top - allow.bottom, 12);
      // The buttons stay at the bottom: the note 24 above the edge.
      final note = tester.getRect(find.text(locationLaterText));
      expect(844 - note.bottom, 24);
      expect(note.top - choose.bottom, 16);
    });

    testWidgets('the phase of the cities keeps the measures of the board', (
      tester,
    ) async {
      setWindow(tester, const Size(390, 844));
      await _pump(tester);
      await _openCities(tester);
      await tester.enterText(_searchField, 'Citt');
      await tester.pumpAndSettle();

      final field = tester.getRect(
        find.ancestor(of: _searchField, matching: find.byType(Container)).first,
      );
      expect(field, const Rect.fromLTWH(16, 72, 358, 56));
      final row = tester.getRect(
        find.ancestor(
          of: find.text('Cittaprova'),
          matching: find.byType(InkWell),
        ),
      );
      expect(row.top, field.bottom + 16);
      expect(row.height, 64);
      final skip = tester.getRect(
        find.ancestor(
          of: find.text(skipLabel),
          matching: find.byType(TextButton),
        ),
      );
      expect(skip.height, 48);
      expect(844 - skip.bottom, 24);
    });
  });

  group('the phase of the cities', () {
    testWidgets('the field has the focus and its label', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _openCities(tester);

      final field = tester.widget<TextField>(_searchField);
      expect(field.focusNode?.hasFocus ?? field.autofocus, isTrue);
      expect(field.textCapitalization, TextCapitalization.sentences);
      expect(field.textInputAction, TextInputAction.search);
      expect(find.bySemanticsLabel(citySearchLabel), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('"Citt" finds the three cities, as a group of buttons', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _openCities(tester);

      await tester.enterText(_searchField, 'Citt');
      await tester.pumpAndSettle();

      for (final city in testCities) {
        expect(find.text(city.name), findsOneWidget);
      }
      expect(find.text('Regione di prova · Italia'), findsNWidgets(2));
      expect(find.bySemanticsLabel(cityResultsLabel), findsOneWidget);
      final row = tester.getSemantics(find.text('Cittaprova Marina'));
      expect(row.label, contains('Regione di prova · Italia'));
      expect(row.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });

    testWidgets('a city ends the step: saved, then the hub', (tester) async {
      final (:store, access: _) = await _pump(tester);
      await _openCities(tester);
      await tester.enterText(_searchField, 'val di');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cittaprova Alta in Val di Prova'));
      await tester.pumpAndSettle();

      expect(find.byType(HubScreen), findsOneWidget);
      final choice = store.locationChoice;
      expect(choice?.kind, LocationChoiceKind.city);
      expect(choice?.city?.id, 1003);
      expect(choice?.city?.detail, 'Altra regione di prova · Italia');
      expect(choice?.city?.latitude, 46.5);
      expect(choice?.savedAt, _now);
    });

    testWidgets('"Salta" ends the step', (tester) async {
      final (:store, access: _) = await _pump(tester);
      await _openCities(tester);

      await tester.tap(find.text(skipLabel));
      await tester.pumpAndSettle();

      expect(find.byType(HubScreen), findsOneWidget);
      expect(store.locationChoice?.kind, LocationChoiceKind.skipped);
    });

    testWidgets('one character shows no list', (tester) async {
      await _pump(tester);
      await _openCities(tester);

      await tester.enterText(_searchField, 'C');
      await tester.pumpAndSettle();

      expect(find.text('Cittaprova'), findsNothing);
      expect(find.text(noCityFound), findsNothing);
    });

    testWidgets('nothing found says so', (tester) async {
      await _pump(tester);
      await _openCities(tester);

      await tester.enterText(_searchField, 'Zz');
      await tester.pumpAndSettle();

      expect(find.text(noCityFound), findsOneWidget);
    });

    testWidgets('"Cancella la ricerca" shows with some text, and clears it', (
      tester,
    ) async {
      await _pump(tester);
      await _openCities(tester);
      expect(find.byTooltip(clearSearchLabel), findsNothing);

      await tester.enterText(_searchField, 'Citt');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(clearSearchLabel));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(_searchField).controller?.text, isEmpty);
      expect(find.text('Cittaprova'), findsNothing);
      expect(find.byTooltip(clearSearchLabel), findsNothing);
    });

    testWidgets('the list loads only with this phase, with an indicator', (
      tester,
    ) async {
      final cities = FakeCitySource()..gate = Completer<void>();
      await _pump(tester, cities: cities);
      expect(cities.loads, 0);

      await tester.tap(find.text(chooseCityLabel));
      await tester.pump();
      await tester.pump();
      expect(cities.loads, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      cities.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a list that fails to load says so, and "Riprova" reads it '
        'again; "Salta" stays', (tester) async {
      final cities = FakeCitySource()..error = Exception('asset');
      await _pump(tester, cities: cities);
      await _openCities(tester);

      expect(find.text(cityLoadFailed), findsOneWidget);
      expect(find.text(skipLabel), findsOneWidget);

      cities.error = null;
      await tester.tap(find.text(retryLabel));
      await tester.pumpAndSettle();
      expect(cities.loads, 2);
      expect(find.text(cityLoadFailed), findsNothing);

      await tester.enterText(_searchField, 'Citt');
      await tester.pumpAndSettle();
      expect(find.text('Cittaprova'), findsOneWidget);
    });

    testWidgets('back returns to the first phase, without saving', (
      tester,
    ) async {
      final (:store, access: _) = await _pump(tester);
      await _openCities(tester);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text(locationTitle), findsOneWidget);

      await _openCities(tester);
      await systemBack(tester);
      expect(find.text(locationTitle), findsOneWidget);
      expect(store.locationChoice, isNull);
    });

    testWidgets('the title stands 56 from the edge', (tester) async {
      await _pump(tester);
      await _openCities(tester);

      expect(tester.getTopLeft(find.text(cityTitle)).dx, 56);
      expect(
        tester.getSize(find.byType(AppBar)).height,
        greaterThanOrEqualTo(64),
      );
    });
  });

  group('A11 and the startup', () {
    testWidgets('the screen asked for opens after A11', (tester) async {
      final store = MemoryLocalStore(locationChosen: false);
      final router = await pumpApp(
        tester,
        location: '/settings',
        store: store,
        now: _now,
      );
      expect(router.location, '/location');

      await tester.tap(find.text(chooseCityLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(skipLabel));
      await tester.pumpAndSettle();

      expect(router.location, '/settings');
    });

    testWidgets('a cold start at /location with the step done is the hub', (
      tester,
    ) async {
      final router = await pumpApp(tester, location: '/location');

      expect(router.location, '/');
      expect(find.byType(HubScreen), findsOneWidget);
    });

    testWidgets('a save that fails still leads to the hub', (tester) async {
      final store = MemoryLocalStore(locationChosen: false)
        ..locationWriteError = Exception('write');
      await pumpApp(tester, store: store, now: _now);

      await tester.tap(find.text(chooseCityLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(skipLabel));
      await tester.pumpAndSettle();

      expect(find.byType(HubScreen), findsOneWidget);
      expect(store.locationChoice, isNull);
    });
  });

  group('with the text at 200%', () {
    setUpAll(loadAppFonts);

    for (final size in [const Size(360, 640), const Size(1280, 800)]) {
      testWidgets('both phases cut nothing at $size', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          window: size,
          store: MemoryLocalStore(locationChosen: false),
        );
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text(chooseCityLabel));
        await tester.pumpAndSettle();
        await _openCities(tester);
        await tester.enterText(_searchField, 'Citt');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text(skipLabel));
        await tester.pumpAndSettle();
        expect(find.text(skipLabel).hitTestable(), findsOneWidget);
      });
    }
  });

  test('the gate key of the choice is its own, out of the accounts', () {
    expect(StartupGate.locationChoiceKey, isNot(startsWith('startup.')));
    expect(const StartupState.location().step, StartupStep.location);
  });
}
