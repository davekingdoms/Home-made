import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/design/category_chart.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/month_columns.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/income_sheet.dart';
import 'package:homemade/features/finance/plans/plan_detail_screen.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/analysis_fakes.dart';
import 'helpers/design_harness.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// [amount] in euro as the app writes it: a no-break space before the
/// symbol.
String _euro(String amount) => '$amount\u{a0}€';

/// The text [text] with its amounts as the app writes them.
Finder _text(String text) => find.text(text.replaceAll(' €', '\u{a0}€'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first));

void main() {
  setUpAll(loadAppFonts);

  group('the period', () {
    final today = DateTime(2027, 9, 18);

    test('says its name', () {
      expect(AnalysisPeriod.month(today).label, 'Settembre 2027');
      expect(AnalysisPeriod.month(today).inText, 'settembre 2027');
      expect(AnalysisPeriod.quarter(today).label, 'Luglio – settembre 2027');
      expect(AnalysisPeriod.year(today).label, '2027');
      AnalysisPeriod range(DateTime from, DateTime to) =>
          AnalysisPeriod.range(from, to);
      expect(range(DateTime(2027, 8, 5), today).label, '5 ago – 18 set 2027');
      expect(range(DateTime(2027, 9), today).label, '1° – 18 set 2027');
      expect(
        range(DateTime(2026, 12, 20), DateTime(2027, 1, 8)).label,
        '20 dic 2026 – 8 gen 2027',
      );
      expect(range(today, today).label, '18 settembre 2027');
    });

    test('says what it is of, with the elided articles', () {
      expect(AnalysisPeriod.month(today).ofText, 'di settembre');
      expect(AnalysisPeriod.year(today).ofText, 'del 2027');
      expect(
        AnalysisPeriod.range(
          DateTime(2027, 8, 8),
          DateTime(2027, 9, 11),
        ).ofText,
        "dall'8 ago all'11 set",
      );
      expect(toDay(1), 'al 1°');
      expect(upToDay(8), "fino all'8");
      expect(fromDay(18), 'dal 18');
    });

    test('has whole months; the quarters start in January', () {
      final quarter = AnalysisPeriod.quarter(DateTime(2027, 3, 31));
      expect(quarter.from, DateTime(2027));
      expect(quarter.to, DateTime(2027, 3, 31));
      expect(AnalysisPeriod.month(DateTime(2028, 2, 3)).to.day, 29);
    });

    test('moves by its own length', () {
      expect(
        AnalysisPeriod.month(DateTime(2027, 1, 31)).shift(-1),
        AnalysisPeriod.month(DateTime(2026, 12)),
      );
      expect(
        AnalysisPeriod.quarter(DateTime(2027, 11)).shift(1),
        AnalysisPeriod.quarter(DateTime(2028)),
      );
      expect(
        AnalysisPeriod.year(today).shift(-1),
        AnalysisPeriod.year(DateTime(2026)),
      );
      // Ten days, over the change of the hour.
      expect(
        AnalysisPeriod.range(
          DateTime(2027, 3, 21),
          DateTime(2027, 3, 30),
        ).shift(1),
        AnalysisPeriod.range(DateTime(2027, 3, 31), DateTime(2027, 4, 9)),
      );
    });

    test('goes from the start date to today', () {
      final start = DateTime(2027, 7, 10);
      expect(AnalysisPeriod.month(today).after(today), isNull);
      expect(
        AnalysisPeriod.month(DateTime(2027, 8)).before(start),
        AnalysisPeriod.month(DateTime(2027, 7)),
      );
      expect(AnalysisPeriod.month(DateTime(2027, 7)).before(start), isNull);
      // Days chosen never go past today.
      expect(
        AnalysisPeriod.range(
          DateTime(2027, 9, 5),
          DateTime(2027, 9, 14),
        ).after(today),
        isNull,
      );
    });

    test('a year before keeps the end of the month', () {
      expect(
        AnalysisPeriod.range(
          DateTime(2028, 2, 29),
          DateTime(2028, 3, 10),
        ).yearBefore,
        AnalysisPeriod.range(DateTime(2027, 2, 28), DateTime(2027, 3, 10)),
      );
    });

    test('is found again from its days', () {
      for (final period in [
        AnalysisPeriod.month(today),
        AnalysisPeriod.quarter(today),
        AnalysisPeriod.year(today),
        AnalysisPeriod.range(DateTime(2027, 9, 2), today),
      ]) {
        expect(AnalysisPeriod.of(period.from, period.to), period);
      }
    });
  });

  group('the texts', () {
    final today = DateTime(2027, 9, 8);
    final september = AnalysisPeriod.month(today);
    final august = AnalysisPeriod.month(DateTime(2027, 8));

    test('the comparison with the average; under 10 € it is in line', () {
      expect(
        averageText(8200, september, today),
        "${_euro('82')} in più della media all'8 del mese",
      );
      expect(
        averageText(-1000, august, today),
        contains('in meno della media'),
      );
      expect(averageText(-999, august, today), 'In linea con la media');
      expect(averageText(-8250, august, today), startsWith(_euro('83')));
    });

    test('the comparison with a year before', () {
      expect(yearDifferenceText(3600), '${_euro('36')} in più');
      expect(yearDifferenceText(999), 'In linea con un anno fa');
      expect(
        yearAgoText(108400, september, today),
        "Settembre 2026, fino all'8: ${_euro('1.084,00')}",
      );
      expect(
        yearAgoText(108400, AnalysisPeriod.year(today), today),
        "2026, fino all'8 settembre: ${_euro('1.084,00')}",
      );
      expect(
        yearAgoText(108400, august, today),
        'Agosto 2026: ${_euro('1.084,00')}',
      );
    });

    test('a category is over its average from 10 €', () {
      AnalysisCategory category(int? difference) => AnalysisCategory(
        id: 'cat-cibo',
        name: 'Cibo',
        cents: 30000,
        differenceCents: difference,
      );
      expect(overAverageText(category(null)), isNull);
      expect(overAverageText(category(-5000)), isNull);
      expect(overAverageText(category(999)), isNull);
      expect(overAverageText(category(1000)), '${_euro('10')} più della media');
      expect(
        overAverageText(category(6000), short: true),
        '${_euro('60')} in più',
      );
    });

    test('dates, intervals, counts', () {
      expect(monthColumnLabel(DateTime(2027, 9), today), "settembre all'8");
      expect(monthColumnLabel(DateTime(2027, 8), today), 'agosto');
      expect(aroundText(DateTime(2027, 10, 3), today), 'verso il 3 ottobre');
      expect(aroundText(DateTime(2027, 10, 11), today), "verso l'11 ottobre");
      expect(
        [
          for (final months in [1, 2, 3, 12]) everyText(months),
        ],
        ['Ogni mese', 'Ogni 2 mesi', 'Ogni 3 mesi', 'Ogni anno'],
      );
      expect(unclassifiedNote(1), '1 movimento da classificare non è contato');
      expect(percentText(1, 3), '33%');
      expect(percentText(100, 0), '0%');
      expect(counterpartyKey(' Luce  ESEMPIO '), 'luce esempio');
    });
  });

  test('the period of the list holds its first and last day', () {
    final range = TransactionPeriod.range(
      DateTime(2027, 7),
      DateTime(2027, 9, 30),
    );
    expect(range.contains(DateTime(2027, 6, 30, 23)), isFalse);
    expect(range.contains(DateTime(2027, 7)), isTrue);
    expect(range.contains(DateTime(2027, 9, 30, 23, 59)), isTrue);
    expect(range.contains(DateTime(2027, 10)), isFalse);
    expect(range.month, isNull);
    expect(periodLabel(range, analysisNow), 'Luglio – settembre 2027');
    // A whole month is the month the sheet of Movimenti knows.
    final month = TransactionPeriod.range(
      DateTime(2027, 9),
      DateTime(2027, 9, 30),
    );
    expect(month, TransactionPeriod.month(DateTime(2027, 9)));
    expect(periodLabel(month, analysisNow), 'Settembre');
  });

  group('G1', () {
    late FakeAnalysisRepository analysis;
    late MemoryLocalStore store;

    setUp(() {
      analysis = FakeAnalysisRepository();
      store = MemoryLocalStore();
    });

    Future<void> open(
      WidgetTester tester, {
      FakeFinanceRemote? finance,
      FileDatabases? databases,
      FakePreferencesRepository? preferences,
      String location = analysisPath,
      DateTime? now,
    }) async {
      // Tall enough for every card.
      setWindow(tester, const Size(400, 2000));
      await pumpApp(
        tester,
        location: location,
        now: now ?? analysisNow,
        analysis: analysis,
        store: store,
        finance: finance,
        financeDatabases: databases?.opener,
        preferences: preferences,
      );
    }

    /// The path of the page on top.
    String location(WidgetTester tester) =>
        _container(tester).read(appRouterProvider).location;

    TransactionsViewState views(WidgetTester tester) =>
        _container(tester).read(transactionsViewControllerProvider);

    testWidgets('Comune has the income, Personale what is left', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Spese condivise'), findsOneWidget);
      expect(_text('1.202,00 €'), findsOneWidget);
      expect(_text('82 € in più della media al 18 del mese'), findsOneWidget);
      expect(find.text('Le tue entrate'), findsOneWidget);
      expect(find.text('Ti resta'), findsNothing);
      expect(find.text(involvedNote), findsNothing);
      expect(find.text('Arredi Esempio'), findsOneWidget);
      expect(find.text('Telefonia Prova'), findsNothing);

      await _tap(tester, find.text('Personale'));
      expect(find.text('Le tue spese'), findsOneWidget);
      expect(find.text('Ti resta'), findsOneWidget);
      expect(_text('1.255,00 €'), findsOneWidget);
      expect(find.text('Le tue entrate'), findsNothing);
      expect(find.text('Importo intero'), findsNothing);
      expect(find.text('Telefonia Prova'), findsOneWidget);
      expect(find.text('Arredi Esempio'), findsNothing);
      expect(find.text('Palestra Prova'), findsOneWidget);
    });

    testWidgets('one member: only the own spending, without the choice', (
      tester,
    ) async {
      analysis.overview = analysisOverview(members: [analysisAnna]);
      await open(tester);
      expect(find.text('Comune'), findsNothing);
      expect(find.text('Le tue spese'), findsOneWidget);
    });

    testWidgets('without an income nothing says what is left', (tester) async {
      analysis.numbers = analysisNumbers(leftCents: null);
      await open(tester);
      await _tap(tester, find.text('Personale'));
      expect(find.text('Ti resta'), findsNothing);
    });

    testWidgets('three members: the notes on what is not there', (
      tester,
    ) async {
      analysis
        ..overview = analysisOverview(
          members: [analysisAnna, analysisBruno, analysisCarla],
        )
        ..numbers = analysisNumbers(partial: true);
      await open(tester);
      expect(find.text(involvedNote), findsOneWidget);
      expect(find.text(partialIncomeNote), findsOneWidget);
    });

    testWidgets('the part chosen changes every number and stays on the '
        'device', (tester) async {
      await open(tester);
      await _tap(tester, find.text('La mia parte'));
      expect(_text('615,82 €'), findsOneWidget);
      // The plans and the recurring expenses too.
      expect(_text('425,00 €'), findsOneWidget);
      expect(_text('39,20 €'), findsOneWidget);
      expect(store.values[AnalysisController.partKey], 'own');
    });

    testWidgets('opens with the part chosen the last time', (tester) async {
      store.values[AnalysisController.partKey] = 'own';
      await open(tester);
      expect(_text('615,82 €'), findsOneWidget);
    });

    testWidgets('the arrows move the month; nothing after today', (
      tester,
    ) async {
      await open(tester);
      final after = find.ancestor(
        of: find.byTooltip('Periodo successivo'),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(after).onPressed, isNull);
      await _tap(tester, find.byTooltip('Periodo precedente'));
      expect(find.text('Agosto 2027'), findsOneWidget);
      expect(analysis.reads.last, '2027-08-01_2027-08-31');
      expect(tester.widget<IconButton>(after).onPressed, isNotNull);
    });

    testWidgets('the sheet chooses a quarter, not what is to come', (
      tester,
    ) async {
      await open(tester);
      await _tap(tester, find.text('Settembre 2027'));
      await _tap(tester, find.text('Trimestre'));
      await _tap(tester, find.text('ott – dic'));
      expect(find.text('Mostra luglio – settembre 2027'), findsOneWidget);
      await _tap(tester, find.text('apr – giu'));
      await _tap(tester, find.text('Mostra aprile – giugno 2027'));
      expect(find.text('Aprile – giugno 2027'), findsOneWidget);
      expect(analysis.reads.last, '2027-04-01_2027-06-30');
    });

    testWidgets('the days chosen stay between the start date and today', (
      tester,
    ) async {
      await open(tester);
      await _tap(tester, find.text('Settembre 2027'));
      await _tap(tester, find.text('Dal … al …'));
      expect(find.text('Mostra 1° – 18 set 2027'), findsOneWidget);
      await _tap(tester, find.text('Dal'));
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await _tap(tester, find.text('5'));
      await _tap(tester, find.text('OK'));
      await _tap(tester, find.text('Mostra 5 – 18 set 2027'));
      expect(analysis.reads.last, '2027-09-05_2027-09-18');
    });

    testWidgets('one month alone has no columns', (tester) async {
      analysis.numbers = analysisNumbers(
        whole: analysisSpending(const [('Casa', 41200, 0)]),
      );
      await open(tester);
      expect(find.byType(MonthColumns), findsNothing);
      expect(find.text('Altre 3 categorie'), findsNothing);
    });

    testWidgets('"Altre" opens and closes', (tester) async {
      await open(tester);
      expect(find.text('Varie'), findsNothing);
      await _tap(tester, find.text('Altre 3 categorie'));
      expect(find.text('Varie'), findsOneWidget);
      await _tap(tester, find.text('Mostra meno'));
      expect(find.text('Varie'), findsNothing);
    });

    testWidgets('a category opens its movements of the period', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Cibo'));
      expect(location(tester), transactionsPath);
      final view = views(tester);
      expect(view.view, TransactionsView.all);
      final filters = view.filters[TransactionsView.all]!;
      expect(filters.period, TransactionPeriod.month(DateTime(2027, 9)));
      expect(
        filters.lines,
        const LineFilters(
          split: {SplitFilter.shared},
          kinds: {'expense'},
          categoryIds: {'cat-cibo'},
          withExcluded: false,
        ),
      );
    });

    testWidgets('from Personale the shared lines count too', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Personale'));
      await _tap(tester, find.text('Cibo'));
      expect(views(tester).filters[TransactionsView.all]!.lines.split, isEmpty);
    });

    testWidgets('the income by member', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Totale della casa'));
      final sheet = find.byType(IncomeSheet);
      expect(find.text('Entrate di settembre'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Tu')),
        findsOneWidget,
      );
      expect(find.text('Azienda Prova'), findsOneWidget);
      expect(find.text('Ditta Esempio'), findsNothing);
      await _tap(tester, find.text('Bruno'));
      expect(find.text('Ditta Esempio'), findsOneWidget);
    });

    testWidgets('an own plan opens E6, and back is Movimenti', (tester) async {
      final finance = FakeFinanceRemote(unclassified: 0)
        ..plans = [
          planOf(
            'plan-arredi',
            merchant: 'Arredi Esempio',
            totalCents: 90000,
            count: 10,
            purchaseDate: '2027-06-05',
          ),
        ];
      await open(tester, finance: finance);
      // The one of another member does not open.
      await _tap(tester, find.text('Elettro Prova'));
      expect(location(tester), analysisPath);
      await _tap(tester, find.text('Arredi Esempio'));
      expect(find.byType(PlanDetailScreen), findsOneWidget);
      await systemBack(tester);
      expect(location(tester), transactionsPath);
    });

    testWidgets('"Non è ricorrente" takes it away, "Annulla" goes back to '
        'the rule', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Luce Esempio'));
      expect(
        find.text('Ogni 2 mesi · la prossima verso il 3 ottobre'),
        findsOneWidget,
      );
      await _tap(tester, find.text(notRecurringLabel));
      expect(analysis.choices, [('Luce Esempio', false)]);
      expect(find.text('Luce Esempio'), findsNothing);
      await _tap(tester, find.text('Annulla'));
      expect(analysis.choices.last, ('Luce Esempio', null));
    });

    testWidgets('without network the choice is not saved, and says so', (
      tester,
    ) async {
      await open(tester);
      analysis.writeError = offline;
      await _tap(tester, find.text('Luce Esempio'));
      await _tap(tester, find.text(notRecurringLabel));
      expect(find.text(analysisOfflineTitle), findsOneWidget);
      expect(find.text('Luce Esempio'), findsOneWidget);
      expect(analysis.choices, isEmpty);
    });

    testWidgets('"Vedi i movimenti" searches the shop on every day', (
      tester,
    ) async {
      await open(tester);
      await _tap(tester, find.text('Luce Esempio'));
      await _tap(tester, find.text(seeMovementsLabel));
      expect(location(tester), transactionsPath);
      final view = views(tester);
      expect(view.query, 'Luce Esempio');
      expect(view.filters[TransactionsView.all]!.period.isAll, isTrue);
    });

    testWidgets('the note on what is to classify opens it', (tester) async {
      await open(tester);
      await _tap(tester, find.text(unclassifiedNote(3)));
      expect(location(tester), transactionsPath);
      expect(views(tester).view, TransactionsView.inbox);
    });

    testWidgets('one member: the plans and the recurring expenses shared '
        'with who left are here too', (tester) async {
      analysis.overview = analysisOverview(members: [analysisAnna]);
      await open(tester);
      expect(find.text('Arredi Esempio'), findsOneWidget);
      expect(find.text('Telefonia Prova'), findsOneWidget);
      expect(find.text('Luce Esempio'), findsOneWidget);
    });

    testWidgets('a period without spending: what is left to know stays', (
      tester,
    ) async {
      final none = analysisSpending(const []);
      analysis.numbers = analysisNumbers(
        whole: analysisSpending(const [], months: const [168430, 201270]),
        personal: none,
      );
      await open(tester);
      expect(find.text(noSpendingText), findsOneWidget);
      expect(find.byType(HighlightCard), findsNothing);
      expect(find.byType(CategoryChart), findsNothing);
      expect(find.byType(MonthColumns), findsOneWidget);
      expect(find.text('Le tue entrate'), findsOneWidget);
      expect(find.text('Arredi Esempio'), findsOneWidget);
      expect(find.text(unclassifiedNote(3)), findsOneWidget);
      // "Ti resta" with nothing spent yet.
      await _tap(tester, find.text('Personale'));
      expect(find.text(noSpendingText), findsNothing);
      expect(find.text('Ti resta'), findsOneWidget);
    });

    testWidgets('an empty household has only the message', (tester) async {
      final none = analysisSpending(const []);
      analysis
        ..overview = analysisOverview(
          installments: [],
          recurring: [],
          unclassified: 0,
        )
        ..numbers = AnalysisNumbers(
          today: DateTime(2027, 9, 18),
          whole: none,
          own: none,
          personal: none,
          income: const AnalysisIncome(ownCents: 0, cents: 0),
        );
      await open(tester);
      expect(find.text(noSpendingText), findsOneWidget);
      expect(find.byType(Card), findsNothing);
      await _tap(tester, find.text('Personale'));
      expect(find.text(noSpendingText), findsOneWidget);
    });

    testWidgets('in a new month without network the arrows still come back '
        'to it', (tester) async {
      // The numbers are of 18 September; the device is in October.
      await open(tester, now: DateTime(2027, 10, 1, 9));
      analysis.error = offline;
      expect(find.text('Ottobre 2027'), findsOneWidget);
      await _tap(tester, find.byTooltip('Periodo precedente'));
      await _tap(tester, find.byTooltip('Periodo successivo'));
      expect(find.text('Ottobre 2027'), findsOneWidget);
    });

    testWidgets('from a year going on, the months of Movimenti stop at '
        'today', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Settembre 2027'));
      await _tap(tester, find.text('Anno'));
      await _tap(tester, find.text('Mostra 2027'));
      await _tap(tester, find.text('Cibo'));
      await _tap(tester, find.text('2027'));
      expect(find.text('Settembre 2027'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Mese successivo'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('before the start date there is nothing to choose', (
      tester,
    ) async {
      await open(tester, now: DateTime(2026, 12, 20));
      expect(find.text('La casa parte il 1° gennaio 2027'), findsOneWidget);
      expect(find.byType(HighlightCard), findsNothing);
    });

    testWidgets('an error of the server asks to try again', (tester) async {
      analysis.error = serverError;
      await open(tester);
      expect(find.text(analysisErrorText), findsOneWidget);
      expect(find.text('Offline'), findsNothing);
      analysis.error = null;
      await _tap(tester, find.text('Riprova'));
      expect(_text('1.202,00 €'), findsOneWidget);
    });

    testWidgets('without network a period already opened shows its last '
        'numbers, the others ask for the connection', (tester) async {
      final dir = Directory.systemTemp.createTempSync('analysis_test');
      final databases = FileDatabases(dir);
      addTearDown(() async {
        await databases.closeAll();
        dir.deleteSync(recursive: true);
      });
      await open(tester, databases: databases);
      // The app again, on the same device.
      await tester.pumpWidget(const SizedBox());
      analysis.error = offline;
      await open(tester, databases: databases);
      expect(find.text('Offline'), findsOneWidget);
      expect(_text('1.202,00 €'), findsOneWidget);
      await _tap(tester, find.byTooltip('Periodo precedente'));
      expect(find.text(analysisOfflineTitle), findsOneWidget);
      expect(find.text(analysisOfflineText), findsOneWidget);
      expect(find.text('Comune'), findsOneWidget);
    });

    testWidgets('"Report" is only on this tab', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Report'));
      expect(location(tester), reportsPath);
      await systemBack(tester);
      expect(location(tester), analysisPath);
      await _tap(tester, find.text('Conti'));
      expect(find.text('Report'), findsNothing);
    });

    testWidgets('the chart chosen in Aspetto', (tester) async {
      final preferences = FakePreferencesRepository();
      await open(
        tester,
        location: '/settings/appearance',
        preferences: preferences,
      );
      expect(find.text('Barre'), findsOneWidget);
      await _tap(tester, find.text(categoryChartTitle));
      await _tap(tester, find.text(CategoryChartKind.donutPercent.title));
      expect(find.byType(CategoryChartSheet), findsNothing);
      expect(find.text(CategoryChartKind.donutPercent.title), findsOneWidget);
      expect(preferences.account[PreferenceKeys.categoryChart], 'donutPercent');
      _container(tester).read(appRouterProvider).go(analysisPath);
      await tester.pumpAndSettle();
      expect(
        tester.widget<CategoryChart>(find.byType(CategoryChart)).donut,
        isTrue,
      );
      expect(find.text('34%'), findsOneWidget);
    });
  });
}
