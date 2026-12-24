@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    String location, {
    FakePushMessaging? push,
    FakeAppReleaseRepository? releases,
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(
      tester,
      location: location,
      now: DateTime(2031, 11, 21, 9, 40),
      window: const Size(390, 844),
      push: push,
      releases: releases,
    );
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/${name}_phone_dark.png'),
  );

  testWidgets('I11: Notifiche, blocked by Android', (tester) async {
    await pump(
      tester,
      '/settings/notifications',
      push: FakePushMessaging(isAllowed: false, allowsWhenAsked: false),
    );
    await golden('notifications');
  });

  testWidgets('B1: a new version of the app', (tester) async {
    await pump(
      tester,
      '/',
      releases: FakeAppReleaseRepository(
        AppRelease(
          build: 2,
          name: '1.1.0',
          url: Uri.https('example.com', '/app'),
        ),
      ),
    );
    await golden('hub_new_version');
  });
}
