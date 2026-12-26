import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/app.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/features/dev/component_catalog_screen.dart';
import 'package:homemade/features/device/device_registry.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// Waits for the work the store started on its own.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  setUpAll(loadAppFonts);

  group('the store', () {
    late FakePreferencesRepository remote;
    late MemoryLocalStore local;
    late DeviceRegistry devices;
    late PreferencesStore store;

    PreferencesStore newStore() =>
        PreferencesStore(remote: remote, store: local, devices: devices);

    Map<String, Object?> copy([String userId = 'user-anna']) =>
        jsonDecode(local.values[PreferencesStore.storeKey(userId)]!)
            as Map<String, Object?>;

    setUp(() async {
      remote = FakePreferencesRepository();
      local = MemoryLocalStore();
      devices = DeviceRegistry(remote: FakeDeviceRepository(), store: local);
      await devices.sync(anna.id);
      store = newStore();
    });

    test('starts with the default values', () {
      expect(store.value, const Preferences());
      expect(store.value.hubLabels, HubHouseLabels.icons);
      expect(store.value.palette, AppPalette.teal);
      expect(store.value.themeMode, ThemeMode.system);
      expect(store.value.categoryChart, CategoryChartKind.bars);
    });

    test('puts the device over the account', () async {
      remote
        ..account = {
          'hub.labels': 'text',
          'appearance.palette': 'dollari',
          'appearance.theme': 'dark',
        }
        ..device = {'appearance.palette': 'mauriziani'};
      await store.load(anna.id);
      expect(
        store.value,
        const Preferences(
          hubLabels: HubHouseLabels.text,
          palette: AppPalette.mauriziani,
          themeMode: ThemeMode.dark,
        ),
      );
    });

    test('takes the default for an unknown value', () async {
      remote.account = {
        'hub.labels': 'neon',
        'appearance.palette': 3,
        'appearance.theme': null,
      };
      await store.load(anna.id);
      expect(store.value, const Preferences());
    });

    test('sends a choice and leaves the other keys alone', () async {
      remote.account = {'other.key': 'kept', 'appearance.theme': 'dark'};
      await store.load(anna.id);
      store.chooseHubLabels(HubHouseLabels.text);
      // At once, in memory.
      expect(store.value.hubLabels, HubHouseLabels.text);
      await _settle();
      expect(remote.writes, [
        {'other.key': 'kept', 'appearance.theme': 'dark', 'hub.labels': 'text'},
      ]);
      expect(copy()['pending'], isEmpty);
    });

    test('tries once more when the row changed', () async {
      await store.load(anna.id);
      remote.conflicts = 1;
      store.choosePalette(AppPalette.dollari);
      await _settle();
      expect(remote.account, {'appearance.palette': 'dollari'});

      remote
        ..writes.clear()
        ..conflicts = 2;
      store.choosePalette(AppPalette.teal);
      await _settle();
      expect(remote.writes, isEmpty);
      expect(copy()['pending'], {'appearance.palette': 'teal'});
    });

    test('keeps a choice to send without network', () async {
      await store.load(anna.id);
      remote.error = offline;
      store
        ..choosePalette(AppPalette.dollari)
        ..choosePalette(AppPalette.mauriziani);
      await _settle();
      expect(copy()['pending'], {'appearance.palette': 'mauriziani'});

      // At the next start: the copy, then the choice goes.
      store = newStore();
      remote
        ..error = null
        ..account = {'appearance.palette': 'dollari'};
      await store.load(anna.id);
      await _settle();
      expect(store.value.palette, AppPalette.mauriziani);
      expect(remote.account, {'appearance.palette': 'mauriziani'});
      expect(copy()['pending'], isEmpty);
    });

    test('a read that started before a choice does not undo it', () async {
      remote
        ..account = {'appearance.palette': 'dollari'}
        ..readGate = Completer<void>();
      final load = store.load(anna.id);
      await _settle();
      store.choosePalette(AppPalette.mauriziani);
      remote.readGate!.complete();
      await load;
      await _settle();
      expect(store.value.palette, AppPalette.mauriziani);
      expect(remote.account, {'appearance.palette': 'mauriziani'});
    });

    test(
      'restores the copy before any answer, and each account has its own',
      () async {
        await store.load(anna.id);
        store.choosePalette(AppPalette.dollari);
        await _settle();

        store = newStore();
        remote.error = offline;
        await store.restore(anna.id);
        expect(store.value.palette, AppPalette.dollari);
        await store.load(anna.id);
        expect(store.value.palette, AppPalette.dollari);

        await store.load('user-bruno');
        expect(store.value, const Preferences());

        store.forget();
        await store.restore(anna.id);
        expect(store.value.palette, AppPalette.dollari);
      },
    );

    test('a broken copy is as none', () async {
      local.values[PreferencesStore.storeKey(anna.id)] = '{broken';
      await store.restore(anna.id);
      expect(store.value, const Preferences());
    });

    test('after "Esci" has the default values, and keeps the copy', () async {
      await store.load(anna.id);
      store.choosePalette(AppPalette.dollari);
      await _settle();
      store.forget();
      expect(store.value, const Preferences());
      expect(copy()['values'], {'appearance.palette': 'dollari'});
      // Without a session nothing is chosen.
      store.choosePalette(AppPalette.mauriziani);
      expect(store.value, const Preferences());
    });
  });

  group('the app', () {
    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(HomemadeApp)));

    testWidgets('starts with the preferences of the account', (tester) async {
      await pumpApp(
        tester,
        window: const Size(390, 844),
        preferences: FakePreferencesRepository(
          account: {
            'hub.labels': 'text',
            'appearance.palette': 'dollari',
            'appearance.theme': 'dark',
          },
        ),
      );
      final house = find.byType(HubHouse);
      expect(tester.widget<HubHouse>(house).labels, HubHouseLabels.text);
      expect(
        Theme.of(tester.element(house)).colorScheme.primary,
        dollariDark.primary,
      );
    });

    testWidgets('starts without them when the read fails', (tester) async {
      await pumpApp(
        tester,
        preferences: FakePreferencesRepository()..error = serverError,
      );
      expect(
        container(tester).read(appearanceControllerProvider),
        const Appearance(),
      );
      expect(container(tester).read(startupGateProvider).value.locked, false);
    });

    testWidgets('sends what is left when it comes back', (tester) async {
      final remote = FakePreferencesRepository()..error = offline;
      await pumpApp(tester, preferences: remote);
      container(tester)
          .read(hubLabelsProvider.notifier)
          .choose(HubHouseLabels.text);
      await tester.pumpAndSettle();
      expect(remote.writes, isEmpty);

      remote.error = null;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(remote.account, {'hub.labels': 'text'});
    });

    testWidgets('has the default ones after "Esci"', (tester) async {
      final auth = FakeAuthRepository();
      await pumpApp(
        tester,
        auth: auth,
        preferences: FakePreferencesRepository(
          account: {'appearance.palette': 'dollari'},
        ),
      );
      final scope = container(tester);
      expect(
        scope.read(appearanceControllerProvider).palette,
        AppPalette.dollari,
      );
      await scope.read(startupGateProvider).signOut();
      await tester.pumpAndSettle();
      expect(scope.read(appearanceControllerProvider), const Appearance());
      expect(scope.read(hubLabelsProvider), HubHouseLabels.icons);
    });

    testWidgets('the catalog saves nothing', (tester) async {
      final remote = FakePreferencesRepository();
      final store = MemoryLocalStore();
      await pumpApp(
        tester,
        location: '/dev/components',
        preferences: remote,
        store: store,
      );
      await tester.tap(find.byKey(const ValueKey('palette-dollari')));
      await tester.tap(find.text('Scuro'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(ComponentCatalogScreen)))
            .colorScheme
            .primary,
        dollariDark.primary,
      );
      expect(remote.writes, isEmpty);
      for (final value in store.values.values) {
        expect(value, isNot(contains('dollari')));
      }
    });
  });

  group('I3, the labels of the house', () {
    testWidgets('changes the preview, the hub and the account', (tester) async {
      final semantics = tester.ensureSemantics();
      final remote = FakePreferencesRepository();
      final router = await pumpApp(
        tester,
        location: '/settings/appearance',
        window: const Size(390, 844),
        preferences: remote,
      );
      expect(find.byType(AppearanceScreen), findsOneWidget);
      HubHouseLabels preview() => tester
          .widget<HubHouse>(
            find.descendant(
              of: find.byType(AppearanceScreen),
              matching: find.byType(HubHouse),
            ),
          )
          .labels;
      expect(preview(), HubHouseLabels.icons);
      // The preview is not read.
      expect(find.semantics.byLabel(HubHouse.imageLabel), findsNothing);
      expect(
        tester.getSemantics(find.text('Icone')),
        isSemantics(
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          label: 'Icone',
          isSelected: true,
        ),
      );

      await tester.ensureVisible(find.text('Testo'));
      await tester.tap(find.text('Testo'));
      await tester.pumpAndSettle();
      expect(preview(), HubHouseLabels.text);
      expect(
        tester.getSemantics(find.text('Testo')),
        isSemantics(
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          label: 'Testo',
          isSelected: true,
        ),
      );
      expect(remote.account, {'hub.labels': 'text'});

      router.go('/');
      await tester.pumpAndSettle();
      expect(
        tester.widget<HubHouse>(find.byType(HubHouse)).labels,
        HubHouseLabels.text,
      );
      semantics.dispose();
    });
  });

  group('I3', () {
    testWidgets('changes the whole app and the account', (tester) async {
      final semantics = tester.ensureSemantics();
      final remote = FakePreferencesRepository();
      await pumpApp(
        tester,
        location: '/settings/appearance',
        window: const Size(390, 844),
        preferences: remote,
      );
      ColorScheme scheme() =>
          Theme.of(tester.element(find.byType(AppearanceScreen))).colorScheme;
      expect(scheme().primary, tealLight.primary);
      expect(find.text('Turchese, la base'), findsOneWidget);
      expect(
        find.semantics.byLabel(RegExp('Dollari\nVerde banconota')),
        findsOneWidget,
      );

      await tester.tap(find.text('Dollari'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Scuro'));
      await tester.tap(find.text('Scuro'));
      await tester.pumpAndSettle();
      expect(scheme().primary, dollariDark.primary);
      expect(
        tester.getSemantics(find.text('Scuro')),
        isSemantics(
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          label: 'Scuro',
          isSelected: true,
        ),
      );
      expect(remote.account, {
        'appearance.palette': 'dollari',
        'appearance.theme': 'dark',
      });
      semantics.dispose();
    });
  });

  testWidgets('a label of the theme stays on one line', (tester) async {
    for (final (width, tick) in const [(360.0, false), (600.0, true)]) {
      await pumpApp(
        tester,
        location: '/settings/appearance',
        window: Size(width, 800),
      );
      // Automatico is the default.
      final label = tester.renderObject<RenderParagraph>(
        find.text('Automatico'),
      );
      expect(label.size.height, 20, reason: '$width');
      expect(
        find.descendant(
          of: find.byType(SegmentedButton<ThemeMode>),
          matching: find.byIcon(Symbols.check_rounded),
        ),
        tick ? findsOneWidget : findsNothing,
        reason: '$width',
      );
    }
  });

  testWidgets('I3 fits with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final location in ['/settings/appearance']) {
      for (final window in const [Size(320, 560), Size(390, 844)]) {
        await pumpApp(tester, location: location, window: window);
        expect(tester.takeException(), isNull, reason: '$location $window');
      }
    }
  });
}
