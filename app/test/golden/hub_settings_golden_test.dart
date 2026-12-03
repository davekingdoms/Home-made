@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/features/auth/unlock_shield.dart';
import 'package:homemade/features/hub/hub_notices_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// The sheet of the notices (B2), the settings of the hub (I10) and the
/// appearance (I3) on a phone, in Teal, one pixel per dp.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  void screen(
    String name, {
    required String location,
    String theme = 'dark',
    String labels = 'icons',
    double textScale = 1,
    Future<void> Function(WidgetTester tester)? then,
  }) {
    testWidgets(name, (tester) async {
      WidgetsApp.debugAllowBannerOverride = false;
      addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        location: location,
        window: const Size(390, 844),
        hub: FakeHubRepository(
          hubData(bankProblems: const [syncFailed, consentExpiring]),
        ),
        lock: FakeDeviceLock(unlocks: true),
        preferences: FakePreferencesRepository(
          account: {'appearance.theme': theme, 'hub.labels': labels},
        ),
        now: DateTime(2031, 12, 6, 9, 40),
      );
      await then?.call(tester);
      await expectLater(
        find.byType(UnlockShield),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byType(HubMoreNotices));
    await tester.pumpAndSettle();
    expect(find.byType(HubNoticesSheet), findsOneWidget);
  }

  screen('b2_sheet_3', location: '/', then: openSheet);
  screen('b2_sheet_text_200', location: '/', textScale: 2, then: openSheet);
  screen('i10_icons', location: '/settings/hub');
  screen('i10_text', location: '/settings/hub', labels: 'text');
  screen('i10_text_200', location: '/settings/hub', textScale: 2);
  screen('i3_teal_dark', location: '/settings/appearance');
  screen('i3_light', location: '/settings/appearance', theme: 'light');
}
