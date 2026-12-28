import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/app.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/auth/unlock_screen.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/device/device_registry.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/period_sheet.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/features/notifications/push_registration.dart';
import 'package:homemade/features/settings/notifications_screen.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(HomemadeApp)));

void _leaveAndReturn(WidgetTester tester) => tester.binding
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

final _install = Uri.https('example.com', '/app');
final _next = AppRelease(build: 1010, name: '1.1.0', url: _install);

void main() {
  setUpAll(loadAppFonts);
  usePhoneWindow();

  group('the address', () {
    testWidgets('goes to the server once notifications are allowed', (
      tester,
    ) async {
      final push = FakePushMessaging(isAllowed: false);
      final devices = FakeDeviceRepository();
      final store = MemoryLocalStore();
      await pumpApp(tester, push: push, devices: devices, store: store);
      expect(push.asked, 1);
      expect(devices.addresses.keys, devices.rows.keys);
      expect(devices.addresses.values, ['address-1']);

      push
        ..address = 'address-2'
        ..registered.add('address-2');
      await tester.pumpAndSettle();
      expect(devices.addresses.values, ['address-2']);
    });

    testWidgets('is asked on its own only once', (tester) async {
      final push = FakePushMessaging(isAllowed: false, allowsWhenAsked: false);
      final devices = FakeDeviceRepository();
      await pumpApp(
        tester,
        push: push,
        devices: devices,
        store: MemoryLocalStore()..values[PushRegistration.askedKey] = 'true',
      );
      expect(push.asked, 0);
      expect(devices.addresses.values, [null]);

      // Allowed in the settings of Android meanwhile.
      push.isAllowed = true;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(devices.addresses.values, ['address-1']);
    });

    testWidgets('waits for the unlock', (tester) async {
      final push = FakePushMessaging(isAllowed: false);
      final lock = FakeDeviceLock(secure: true);
      await pumpApp(tester, push: push, lock: lock);
      expect(find.byType(UnlockScreen), findsOne);
      expect(push.asked, 0);
      lock.answer(UnlockResult.unlocked);
      await tester.pumpAndSettle();
      expect(push.asked, 1);
    });

    testWidgets('goes away with "Esci"', (tester) async {
      final push = FakePushMessaging();
      final store = MemoryLocalStore();
      await pumpApp(tester, push: push, store: store);
      await _container(tester).read(startupGateProvider).signOut();
      await tester.pumpAndSettle();
      expect(push.unregistered, 1);
      expect(store.values, isNot(contains(DeviceRegistry.storeKey)));
      expect(store.values, isNot(contains(PushRegistration.leavingKey)));
    });

    testWidgets('goes away later after "Esci" without network', (tester) async {
      final push = FakePushMessaging()..online = false;
      final store = MemoryLocalStore();
      await pumpApp(tester, push: push, store: store);
      await _container(tester).read(startupGateProvider).signOut();
      await tester.pumpAndSettle();
      expect(push.unregistered, 0);
      expect(store.values, contains(PushRegistration.leavingKey));

      push.online = true;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(push.unregistered, 1);
      expect(store.values, isNot(contains(PushRegistration.leavingKey)));
    });

    testWidgets('a build without Firebase asks nothing', (tester) async {
      final push = FakePushMessaging(configured: false, isAllowed: false);
      final devices = FakeDeviceRepository();
      await pumpApp(tester, push: push, devices: devices);
      expect(push.asked, 0);
      expect(devices.addresses, isEmpty);
    });
  });

  group('a tap', () {
    testWidgets('on what the others did opens its screen', (tester) async {
      final push = FakePushMessaging();
      final router = await pumpApp(tester, push: push);
      for (final path in [
        '/finance/transactions',
        '/finance/summary/balances',
        '/finance/accounts',
        '/finance/summary/savings/salvadanaio-1',
        '/settings/household',
        '/settings/shares',
        '/settings/finance/categories',
        '/settings/finance/tags',
      ]) {
        final view = _container(tester)
            .read(transactionsViewControllerProvider)
            .view;
        push.opened.add(path);
        await tester.pumpAndSettle();
        expect(router.location, path);
        expect(
          _container(tester).read(transactionsViewControllerProvider).view,
          view,
        );
      }
    });

    testWidgets('on an animal opens it, only with the feature on', (
      tester,
    ) async {
      final push = FakePushMessaging();
      final router = await pumpApp(
        tester,
        push: push,
        flavor: 'dev',
        development: FakeDevelopmentFeaturesRepository({
          DevelopmentFeature.pets,
        }),
      );
      for (final path in ['/pets/micia', '/pets']) {
        push.opened.add(path);
        await tester.pumpAndSettle();
        expect(router.location, path);
      }

      await _container(tester)
          .read(developmentFeaturesProvider.notifier)
          .choose(DevelopmentFeature.pets, on: false);
      await tester.pumpAndSettle();
      push.opened.add('/pets/micia');
      await tester.pumpAndSettle();
      expect(router.location, '/');
    });

    testWidgets('on the new movements opens the ones to classify', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        push: FakePushMessaging(link: '/finance/transactions?view=inbox'),
      );
      expect(router.location, '/finance/transactions');
      expect(
        _container(tester).read(transactionsViewControllerProvider).view,
        TransactionsView.inbox,
      );
    });

    testWidgets('on the month that is over opens it in Analisi', (
      tester,
    ) async {
      final push = FakePushMessaging(
        link: '/finance/analytics?month=2031-09&view=personal',
      );
      final router = await pumpApp(
        tester,
        push: push,
        now: DateTime(2031, 10, 1, 9),
      );
      AnalysisState state() =>
          _container(tester).read(analysisControllerProvider);
      expect(router.location, analysisPath);
      expect(state().period.label, 'Settembre 2031');
      expect(state().view, AnalysisView.personal);

      // Another one, with the Analisi already open and its sheet above.
      await tester.tap(find.text('Settembre 2031').first);
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisPeriodSheet), findsOneWidget);
      push.opened.add('/finance/analytics?view=personal');
      await tester.pumpAndSettle();
      expect(router.location, analysisPath);
      expect(find.byType(AnalysisPeriodSheet), findsNothing);
      expect(state().period.label, 'Ottobre 2031');
      expect(state().view, AnalysisView.personal);

      // And with the Report above.
      router.go(reportsPath);
      await tester.pumpAndSettle();
      push.opened.add('/finance/analytics?month=2031-08&view=personal');
      await tester.pumpAndSettle();
      expect(router.location, analysisPath);
      expect(state().period.label, 'Agosto 2031');
      push.opened.add('/finance/analytics?view=personal');
      await tester.pumpAndSettle();

      // Neither a month to come nor something else.
      for (final month in ['2031-11', '2031-13', 'altro']) {
        push.opened.add('/finance/analytics?month=$month');
        await tester.pumpAndSettle();
        expect(state().period.label, 'Ottobre 2031');
      }
    });

    testWidgets('on a new version opens where to install it', (tester) async {
      final push = FakePushMessaging();
      final links = <Uri>[];
      final router = await pumpApp(tester, push: push, openedLinks: links);
      push.opened
        ..add('$_install')
        ..add('http://example.com/altro')
        ..add('intent://altro');
      await tester.pumpAndSettle();
      expect(links, [_install]);
      expect(router.location, '/');
    });

    testWidgets('one that comes with the app in view updates the hub', (
      tester,
    ) async {
      final push = FakePushMessaging();
      final hub = FakeHubRepository();
      await pumpApp(tester, push: push, hub: hub);
      final reads = hub.reads.length;
      push.arrived.add(null);
      await tester.pumpAndSettle();
      expect(hub.reads.length, greaterThan(reads));
    });
  });

  group('the notice of a new version', () {
    testWidgets('opens the page, and "×" hides it until the next one', (
      tester,
    ) async {
      final releases = FakeAppReleaseRepository(_next);
      final links = <Uri>[];
      final settings = FakeSystemSettings(build: 1009);
      await pumpApp(
        tester,
        releases: releases,
        openedLinks: links,
        systemSettings: settings,
      );
      expect(find.text('Nuova versione disponibile'), findsOne);
      expect(find.text('Tocca per installare la 1.1.0.'), findsOne);
      await tester.tapAt(
        tester.getTopLeft(find.byType(HubNotice)) + const Offset(80, 32),
      );
      expect(links, [_install]);

      await tester.tap(find.byTooltip('Nascondi'));
      await tester.pumpAndSettle();
      expect(find.byType(HubNotice), findsNothing);
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HubNotice), findsNothing);

      releases.latest = const AppRelease(build: 1011, name: '1.2.0');
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Home-made 1.2.0'), findsOne);
    });

    testWidgets('is not there for the version installed', (tester) async {
      await pumpApp(
        tester,
        releases: FakeAppReleaseRepository(_next),
        systemSettings: FakeSystemSettings(build: 1010),
      );
      expect(find.byType(HubNotice), findsNothing);
    });

    testWidgets('comes after the problems, in the sheet', (tester) async {
      await pumpApp(
        tester,
        releases: FakeAppReleaseRepository(_next),
        lock: FakeDeviceLock(),
      );
      expect(find.text('Proteggi Home-made'), findsOne);
      await tester.tap(find.byType(HubMoreNotices));
      await tester.pumpAndSettle();
      expect(find.text('Nuova versione disponibile'), findsOne);
      await tester.tap(find.byTooltip('Nascondi'));
      await tester.pumpAndSettle();
      expect(find.text('Nuova versione disponibile'), findsNothing);
    });

    testWidgets('fits a narrow phone with a large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        window: const Size(320, 640),
        releases: FakeAppReleaseRepository(_next),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.widgetWithIcon(IconButton, Symbols.close_rounded)),
        const Size.square(48),
      );
    });
  });

  group('I11', () {
    const path = '/settings/notifications';

    testWidgets('turns a group off for the account', (tester) async {
      final preferences = FakePreferencesRepository();
      final router = await pumpApp(
        tester,
        location: '/settings',
        push: FakePushMessaging(),
        preferences: preferences,
      );
      expect(find.text('Tutte attive'), findsOne);
      await tester.tap(find.text('Notifiche'));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        path,
      );
      expect(find.byType(Switch), findsNWidgets(9));
      expect(find.text('Animali'), findsNothing);
      await tester.tap(find.text('Nuovi movimenti'));
      await tester.pumpAndSettle();
      expect(preferences.account['notifications.movements'], 'off');
      await systemBack(tester);
      expect(find.text('1 spenta'), findsOne);
    });

    testWidgets('sends to Android when it blocks them', (tester) async {
      final push = FakePushMessaging(isAllowed: false, allowsWhenAsked: false);
      final settings = FakeSystemSettings();
      await pumpApp(
        tester,
        location: path,
        push: push,
        systemSettings: settings,
      );
      await tester.tap(find.text('Android blocca le notifiche'));
      await tester.pumpAndSettle();
      // Refused in the dialog: the settings stay closed.
      expect(settings.notificationsOpened, 0);

      push.canAsk = false;
      await tester.tap(find.text('Android blocca le notifiche'));
      await tester.pumpAndSettle();
      expect(settings.notificationsOpened, 1);

      push.isAllowed = true;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Android blocca le notifiche'), findsNothing);
    });

    testWidgets('has the animals only with the feature on', (tester) async {
      final settings = FakeSystemSettings();
      final preferences = FakePreferencesRepository(
        account: const {'notifications.pets': 'off'},
      );
      await pumpApp(
        tester,
        location: path,
        push: FakePushMessaging(),
        preferences: preferences,
        systemSettings: settings,
        flavor: 'dev',
        development: FakeDevelopmentFeaturesRepository({
          DevelopmentFeature.pets,
        }),
      );
      final features = _container(tester)
          .read(developmentFeaturesProvider.notifier);
      await features.refresh();
      await tester.pumpAndSettle();
      expect(settings.channels, {'pets': 'Animali'});
      expect(find.byType(Switch), findsNWidgets(10));
      await systemBack(tester);
      expect(find.text('1 spenta'), findsOne);

      await features.choose(DevelopmentFeature.pets, on: false);
      await tester.pumpAndSettle();
      expect(settings.channels, isEmpty);
      expect(find.text('Tutte attive'), findsOne);
    });

    testWidgets('keeps the channel of the animals at the start', (
      tester,
    ) async {
      final settings = FakeSystemSettings();
      await pumpApp(
        tester,
        push: FakePushMessaging(),
        store: MemoryLocalStore()
          ..values[developmentFeaturesKey(anna.id)] = 'pets',
        systemSettings: settings,
        flavor: 'dev',
        development: FakeDevelopmentFeaturesRepository({
          DevelopmentFeature.pets,
        }),
      );
      expect(settings.channels, {'pets': 'Animali'});
      expect(settings.channelsRemoved, 0);

      await _container(tester).read(startupGateProvider).signOut();
      await tester.pumpAndSettle();
      expect(settings.channels, isEmpty);
    });

    testWidgets('never has the animals in the real app', (tester) async {
      final settings = FakeSystemSettings();
      await pumpApp(
        tester,
        location: path,
        push: FakePushMessaging(),
        systemSettings: settings,
        flavor: 'prod',
        development: FakeDevelopmentFeaturesRepository({
          DevelopmentFeature.pets,
        }),
      );
      expect(settings.channels, isEmpty);
      expect(find.byType(Switch), findsNWidgets(9));
    });

    test('its subtitle in I1', () {
      expect(notificationsSubtitle(const {}, allowed: true), 'Tutte attive');
      expect(
        notificationsSubtitle(NotificationGroup.values.toSet(), allowed: true),
        '10 spente',
      );
      expect(
        notificationsSubtitle(const {}, allowed: false),
        'Bloccate da Android',
      );
    });
  });
}
