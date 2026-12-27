@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/reports_screen.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/analysis_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/pump_app.dart';

/// Report (G2) against its board: the list, a trip, the expenses for the 730
/// and the sheet "Esporta". Invented numbers, Teal dark.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester, {
    String location = reportsPath,
    double textScale = 1,
    Size window = const Size(390, 844),
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, window);
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(tester, location: location, now: analysisNow);
  }

  Future<void> matches(WidgetTester tester, String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/reports_$name.png'),
  );

  testWidgets('G2', (tester) async {
    await open(tester);
    await matches(tester, 'phone_dark');
  });

  testWidgets('G2, light', (tester) async {
    await open(tester, brightness: Brightness.light);
    await matches(tester, 'phone_light');
  });

  testWidgets('G2.1, a trip', (tester) async {
    await open(tester, location: tagReportPath('tag-weekend-al-lago'));
    await matches(tester, 'tag_phone_dark');
  });

  testWidgets('G2.2, the 730', (tester) async {
    await open(tester, location: deductionsPath);
    await matches(tester, 'deductions_phone_dark');
  });

  testWidgets('G2.2 at 200%', (tester) async {
    await open(
      tester,
      location: deductionsPath,
      textScale: 2,
      window: const Size(360, 1400),
    );
    await matches(tester, 'deductions_large_text');
  });

  testWidgets('G2.3, the sheet', (tester) async {
    await open(tester);
    await tester.tap(find.text(exportTitle));
    await tester.pumpAndSettle();
    await matches(tester, 'export_phone_dark');
  });

  testWidgets('G2 on a tablet', (tester) async {
    await open(tester, window: const Size(1280, 800));
    await matches(tester, 'tablet_dark');
  });
}
