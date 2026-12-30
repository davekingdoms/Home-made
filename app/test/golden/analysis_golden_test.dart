@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/analysis_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/fakes.dart';
import '../helpers/history_fakes.dart';
import '../helpers/pump_app.dart';

/// Analisi (G1) against its board: Comune, Personale, the donut with the
/// amounts and with the percentages, three members a year later, and its
/// sheets. Invented numbers, Teal dark.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester, {
    FakeAnalysisRepository? analysis,
    double height = 1900,
    CategoryChartKind chart = CategoryChartKind.bars,
    double textScale = 1,
    Size? window,
    Brightness brightness = Brightness.dark,
    FakeHistoryRepository? history,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, window ?? Size(390, height));
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(
      tester,
      location: analysisPath,
      now: analysisNow,
      analysis: analysis,
      history: history,
      preferences: FakePreferencesRepository(
        account: {PreferenceKeys.categoryChart: chart.name},
      ),
    );
  }

  Future<void> matches(WidgetTester tester, String name) => expectLater(
    find.byType(FinanceShell),
    matchesGoldenFile('goldens/analysis_$name.png'),
  );

  testWidgets('G1, Comune', (tester) async {
    await open(tester);
    await matches(tester, 'shared_phone_dark');
  });

  testWidgets('G1, Comune, light', (tester) async {
    await open(tester, brightness: Brightness.light);
    await matches(tester, 'shared_phone_light');
  });

  testWidgets('G1, Personale', (tester) async {
    await open(tester);
    await tester.tap(find.text('Personale'));
    await tester.pumpAndSettle();
    await matches(tester, 'personal_phone_dark');
  });

  testWidgets('G1, Personale with the totals over time', (tester) async {
    await open(
      tester,
      height: 2300,
      history: FakeHistoryRepository(
        totals: {
          HistoryKind.accounts: accountLine(
            analysisNow,
            cents: 640000,
            estimatedDays: 60,
          ),
          HistoryKind.investments: investmentLine(
            analysisNow,
            cents: 360000,
            costCents: 353000,
          ),
          HistoryKind.netWorth: accountLine(analysisNow, cents: 1000000),
        },
      ),
    );
    await tester.tap(find.text('Personale'));
    await tester.pumpAndSettle();
    await matches(tester, 'personal_totals_phone_dark');
  });

  testWidgets('G1, the own part, donut with the amounts', (tester) async {
    await open(tester, chart: CategoryChartKind.donutAmount);
    await tester.tap(find.text('La mia parte'));
    await tester.pumpAndSettle();
    await matches(tester, 'donut_phone_dark');
  });

  testWidgets('G1, one member, donut with the percentages', (tester) async {
    await open(
      tester,
      height: 1600,
      chart: CategoryChartKind.donutPercent,
      analysis: FakeAnalysisRepository(
        overview: analysisOverview(members: [analysisAnna], unclassified: 0),
      ),
    );
    await matches(tester, 'alone_phone_dark');
  });

  testWidgets('G1, three members with a year before', (tester) async {
    await open(
      tester,
      analysis: FakeAnalysisRepository(
        overview: analysisOverview(
          members: [analysisAnna, analysisBruno, analysisCarla],
          unclassified: 0,
        ),
        numbers: analysisNumbers(
          partial: true,
          whole: analysisSpending(
            const [
              ('Cibo', 42100, 2500),
              ('Casa', 39800, 0),
              ('Trasporti', 10200, 0),
              ('Animali', 7100, 0),
              ('Viaggi', 5600, 0),
            ],
            difference: -4500,
            months: const [172540, 158890],
            yearAgoCents: 108400,
          ),
        ),
      ),
    );
    await matches(tester, 'three_members_phone_dark');
  });

  testWidgets('G1 with the text at 200% on a small phone', (tester) async {
    await open(
      tester,
      textScale: 2,
      window: const Size(340, 4200),
      chart: CategoryChartKind.donutAmount,
    );
    await matches(tester, 'text_200');
  });

  testWidgets('G1 on a tablet', (tester) async {
    await open(tester, window: const Size(1280, 1000));
    await matches(tester, 'expanded_dark');
  });

  const none = AnalysisSpending(cents: 0, months: [], categories: []);

  testWidgets('G1 without spending', (tester) async {
    await open(
      tester,
      height: 844,
      analysis: FakeAnalysisRepository(
        overview: analysisOverview(
          installments: [],
          recurring: [],
          unclassified: 0,
        ),
        numbers: AnalysisNumbers(
          today: DateTime(2027, 9, 18),
          whole: none,
          own: none,
          personal: none,
          income: const AnalysisIncome(ownCents: 0, cents: 0),
        ),
      ),
    );
    await matches(tester, 'empty_phone_dark');
  });

  testWidgets('G1 without spending yet, at the start of a month', (
    tester,
  ) async {
    await open(
      tester,
      height: 1300,
      analysis: FakeAnalysisRepository(numbers: analysisNumbers(whole: none)),
    );
    await matches(tester, 'no_spending_yet_phone_dark');
  });

  testWidgets('G1 offline, a period never read', (tester) async {
    final analysis = FakeAnalysisRepository();
    await open(tester, height: 844, analysis: analysis);
    analysis.error = Exception('no network');
    await tester.tap(find.byTooltip('Periodo precedente'));
    await tester.pumpAndSettle();
    await matches(tester, 'offline_phone_dark');
  });

  Future<void> sheet(WidgetTester tester, String tap, String name) async {
    await open(tester);
    await tester.tap(find.text(tap));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(BottomSheet),
      matchesGoldenFile('goldens/analysis_$name.png'),
    );
  }

  testWidgets('the sheet of the period', (tester) async {
    await sheet(tester, 'Settembre 2027', 'period_sheet');
  });

  testWidgets('the sheet of the income', (tester) async {
    await sheet(tester, 'Totale della casa', 'income_sheet');
  });

  testWidgets('the sheet of a recurring expense', (tester) async {
    await sheet(tester, 'Luce Esempio', 'recurring_sheet');
  });
}
