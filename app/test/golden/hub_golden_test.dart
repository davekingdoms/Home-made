@Tags(['golden'])
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_header.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/features/dev/component_catalog.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/hub/hub_view.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// Windows, in dp: a phone, a low one, and the ones of a tablet.
const _phone = Size(390, 844);
const _short = Size(390, 560);
const _medium = Size(700, 1000);
const _expanded = Size(1280, 800);

/// When the numbers are read, on an invented day.
final _now = DateTime(2031, 12, 6, 9, 40);

/// The hub (B1, `docs/spec/hub.md`) in Teal dark, with invented numbers, one
/// pixel per dp.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  void prepare(WidgetTester tester, Size window) {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, window);
  }

  /// The screen, with the numbers of [data]; [then] changes it after the
  /// first drawing.
  void screen(
    String name, {
    HubData? data,
    Size window = _phone,
    ThemeMode themeMode = ThemeMode.dark,
    double textScale = 1,
    void Function(FakeHubRepository hub)? before,
    Future<void> Function(WidgetTester tester, FakeHubRepository hub)? then,
    double statusBar = 0,
    bool secure = true,
    Map<String, Object?> preferences = const {},
  }) {
    testWidgets(name, (tester) async {
      prepare(tester, window);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.padding = FakeViewPadding(top: statusBar);
      addTearDown(tester.view.resetPadding);
      final hub = FakeHubRepository(data);
      before?.call(hub);
      await pumpApp(
        tester,
        hub: hub,
        // The name saved on the device, for the avatar before the numbers.
        accounts: FakeAccountRepository(
          status: readyAccount.copyWith(displayName: 'Anna'),
        ),
        now: _now,
        // A city: the sky of the morning.
        store: MemoryLocalStore(location: testCityChoice),
        lock: FakeDeviceLock(secure: secure, unlocks: true),
        preferences: FakePreferencesRepository(account: preferences),
      );
      ProviderScope.containerOf(tester.element(find.byType(HubScreen)))
          .read(appearanceControllerProvider.notifier)
          .chooseThemeMode(themeMode);
      await tester.pumpAndSettle();
      await then?.call(tester, hub);

      await expectLater(
        find.byType(HubScreen),
        matchesGoldenFile('goldens/$name.png'),
      );
      hub.gate?.complete();
      await tester.pumpAndSettle();
    });
  }

  screen('hub_compact_2members');
  screen('hub_compact_1member', data: hubData(activeMembers: 1));
  screen('hub_compact_3members', data: hubData(activeMembers: 3));
  screen(
    'hub_compact_before_start',
    data: hubData(startDate: DateTime(2032), unclassified: 0),
  );
  screen(
    'hub_compact_no_bank',
    data: hubData(
      hasBank: false,
      unclassified: 0,
      spendingByMonth: List.filled(hubMonths, 0),
      netBalanceCents: 0,
    ),
  );
  screen('hub_compact_loading', before: (hub) => hub.gate = Completer<void>());
  screen(
    'hub_compact_offline',
    then: (tester, hub) async {
      hub.error = offline;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    },
  );
  screen('hub_compact_not_updated', before: (hub) => hub.error = offline);
  screen('hub_compact_text_130', textScale: 2);
  screen('hub_compact_light', themeMode: ThemeMode.light);
  // Low enough to lose the house with the status bar of a phone.
  screen(
    'hub_compact_short',
    window: _short,
    statusBar: 24,
    then: (tester, _) async => expect(find.byType(HubHouse), findsNothing),
  );
  screen('hub_medium', window: _medium);
  screen('hub_expanded_1section', window: _expanded);

  // The notices.
  screen('hub_compact_notice_lock', secure: false);
  screen(
    'hub_compact_notices_3',
    data: hubData(bankProblems: const [syncFailed, consentExpiring]),
    secure: false,
  );
  screen(
    'hub_compact_notices_text_130',
    data: hubData(bankProblems: const [syncFailed, consentExpiring]),
    secure: false,
    textScale: 2,
  );
  screen('hub_compact_labels_text', preferences: const {'hub.labels': 'text'});
  screen(
    'hub_compact_short_notice',
    window: _short,
    secure: false,
    then: (tester, _) async => expect(find.byType(HubHouse), findsNothing),
  );
  screen(
    'hub_expanded_notices_3',
    data: hubData(bankProblems: const [syncFailed, consentExpiring]),
    secure: false,
    window: _expanded,
  );
  screen(
    'hub_expanded_notices_4',
    data: hubData(
      bankProblems: const [syncFailed, consentExpired, consentExpiring],
    ),
    secure: false,
    window: _expanded,
  );

  /// The view with [count] sections of example.
  void sections(String name, int count, {Size window = _phone}) {
    testWidgets(name, (tester) async {
      prepare(tester, window);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(AppPalette.teal, Brightness.dark),
          home: Scaffold(
            body: HubView(
              header: const HubHeader(
                date: 'Sab 6 dic',
                householdName: 'Casa Esempio',
                name: 'Anna',
              ),
              sections: exampleHubSections.take(count).toList(),
              unclassified: 8,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }

  sections('hub_compact_2sections', 2);
  sections('hub_compact_3sections', 3);
  sections('hub_compact_4sections', 4);
  sections('hub_expanded_4sections', 4, window: _expanded);
}
