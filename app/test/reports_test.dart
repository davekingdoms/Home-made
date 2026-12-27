import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/links/file_sharer.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/export_sheet.dart';
import 'package:homemade/features/finance/analytics/movements_csv.dart';
import 'package:homemade/features/finance/analytics/report_pdf.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/analytics/reports_screen.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'helpers/analysis_fakes.dart';
import 'helpers/design_harness.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';
import 'helpers/reports_fakes.dart';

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

/// The rows of a table, without the mark at its start.
List<List<String>> _rowsOf(Uint8List bytes) => [
  for (final row
      in utf8
          .decode(bytes.sublist(3))
          .split('\r\n')
          .where((row) => row.isNotEmpty))
    row.split(';'),
];

void main() {
  setUpAll(loadAppFonts);

  test('the days of a tag', () {
    String label(DateTime from, DateTime to) => daysLabel(from, to);
    final from = DateTime(2027, 8, 12);
    expect(label(from, DateTime(2027, 8, 15)), '12–15 ago 2027');
    expect(
      daysLabel(from, DateTime(2027, 8, 15), long: true),
      '12–15 agosto 2027',
    );
    expect(label(from, DateTime(2027, 9)), '12 ago – 1° set 2027');
    expect(label(from, DateTime(2028, 1, 2)), '12 ago 2027 – 2 gen 2028');
    expect(label(from, from), '12 ago 2027');
  });

  test('the days of a PDF', () {
    expect(
      reportDays(DateTime(2027), DateTime(2027, 9, 18)),
      'Dal 1° gennaio al 18 settembre 2027',
    );
    expect(
      reportDays(DateTime(2027, 3, 8), DateTime(2027, 9, 11)),
      "Dall'8 marzo all'11 settembre 2027",
    );
  });

  group('the table', () {
    const today = '2031-11-10';
    final snapshot = snapshotOf(
      transactions: [
        transactionOf('t1', cents: -4250, date: today),
        transactionOf('t2', cents: -1000, date: '2031-11-02'),
        transactionOf('t3', cents: 210000, date: '2031-11-05'),
        transactionOf('t4', cents: -9900, date: '2031-10-31'),
        transactionOf(
          't5',
          cents: -500,
          date: '2031-11-01',
          paidBy: brunoId,
          accountId: null,
        ),
      ],
      lines: [
        lineOf(
          'l1',
          transactionId: 't1',
          cents: -4250,
          date: today,
          kind: 'expense',
          categoryId: groceryId,
          counterparty: 'Bottega; "Prova"',
          deductible: true,
        ),
        lineOf(
          'l2',
          transactionId: 't2',
          cents: -1000,
          date: '2031-11-02',
          counterparty: '=1+1',
        ),
        lineOf(
          'l3',
          transactionId: 't3',
          cents: 210000,
          date: '2031-11-05',
          kind: 'income',
          categoryId: salaryId,
          counterparty: 'Azienda Prova',
          excluded: true,
        ),
        lineOf('l4', transactionId: 't4', cents: -9900, date: '2031-10-31'),
        // Shared, from Bruno's bank: its transaction is not here.
        lineOf(
          'l6',
          transactionId: 't6',
          cents: -3000,
          date: '2031-11-20',
          kind: 'expense',
          categoryId: foodId,
          counterparty: 'Trattoria Prova',
          paidBy: brunoId,
        ),
        // Bruno's own expense: a line the own member never sees in the app.
        lineOf(
          'l5',
          transactionId: 't5',
          cents: -500,
          date: '2031-11-01',
          kind: 'expense',
          paidBy: brunoId,
        ),
      ],
      shares: [
        shareOf('l1', annaId, -2125),
        shareOf('l1', brunoId, -2125),
        shareOf('l3', annaId, 210000),
        shareOf('l5', brunoId, -500),
        shareOf('l6', annaId, -1500),
        shareOf('l6', brunoId, -1500),
      ],
      tags: [tagOf('tag', 'Cena')],
      lineTags: const {
        'l1': ['tag'],
      },
    );
    Uint8List? table(FinanceSnapshot snapshot, DateTime from, DateTime to) =>
        movementsCsv(snapshot, from: from, to: to);

    test('has the own lines of the period, from the oldest', () {
      final bytes = table(
        snapshot,
        DateTime(2031, 11),
        DateTime(2031, 11, 30),
      )!;
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      expect(text.split('\r\n'), [
        movementsCsvColumns.join(';'),
        "02/11/2031;'=1+1;Da classificare;;;-10,00;EUR;;Tu;;Banca Uno;;No;No",
        [
          ...['05/11/2031', 'Azienda Prova', 'Entrata', 'Stipendio', ''],
          ...['2100,00', 'EUR', '2100,00', 'Tu', '', 'Banca Uno', ''],
          ...['No', 'Sì'],
        ].join(';'),
        [
          ...['10/11/2031', '"Bottega; ""Prova"""', 'Spesa', 'Cibo'],
          ...['Alimentari', '-42,50', 'EUR', '-21,25', 'Tu', 'Bruno'],
          ...['Banca Uno', 'Cena', 'Sì', 'No'],
        ].join(';'),
        [
          ...['20/11/2031', 'Trattoria Prova', 'Spesa', 'Cibo', ''],
          ...['-30,00', 'EUR', '-15,00', 'Bruno', 'Bruno', '', ''],
          ...['No', 'No'],
        ].join(';'),
        '',
      ]);
    });

    test('is not there without lines', () {
      expect(
        table(snapshot, DateTime(2031, 12), DateTime(2031, 12, 31)),
        isNull,
      );
    });
  });

  test('the PDFs are made, also over more than a sheet', () async {
    final pdf = ReportPdf(
      font: ByteData.sublistView(
        File('assets/fonts/GoogleSansFlex.ttf').readAsBytesSync(),
      ),
      overview: analysisOverview(),
      today: DateTime(2027, 9, 18),
    );
    bool isPdf(Uint8List bytes) =>
        ascii.decode(bytes.take(5).toList()) == '%PDF-';
    expect(isPdf(await pdf.year(2027, analysisNumbers())), isTrue);
    expect(isPdf(await pdf.deductions(2027, reportDeductions)), isTrue);
    final many = [
      for (var index = 0; index < 80; index++) reportDeductions.first,
    ];
    expect(isPdf(await pdf.deductions(2027, many)), isTrue);
  });

  group('G2', () {
    late FakeReportsRepository reports;
    late FakeAnalysisRepository analysis;
    late FakeFileSharer sharer;

    setUp(() {
      reports = FakeReportsRepository();
      analysis = FakeAnalysisRepository();
      sharer = FakeFileSharer();
    });

    Future<void> open(
      WidgetTester tester, {
      String location = reportsPath,
      FileDatabases? databases,
      FakeFinanceRemote? finance,
      DateTime? now,
    }) async {
      setWindow(tester, const Size(400, 1400));
      await pumpApp(
        tester,
        location: location,
        now: now ?? analysisNow,
        analysis: analysis,
        reports: reports,
        fileSharer: sharer,
        finance: finance,
        financeDatabases: databases?.opener,
      );
    }

    /// The finances from January 2027, with a movement on [date].
    FakeFinanceRemote movements({String date = '2027-08-03'}) =>
        FakeFinanceRemote(
            members: [
              member(annaId, 'Anna', start: '2027-01-01'),
              member(brunoId, 'Bruno', start: '2027-01-01'),
            ],
          )
          ..householdStartDate = '2027-01-01'
          ..addMovement(
            transactionOf(
              't1',
              cents: -1250,
              date: date,
              counterparty: 'Panificio Prova',
            ),
            kind: 'expense',
            categoryId: groceryId,
          );

    String location(WidgetTester tester) =>
        _container(tester).read(appRouterProvider).location;

    LineFilters filters(WidgetTester tester) =>
        _container(tester)
            .read(transactionsViewControllerProvider)
            .filters[TransactionsView.all]!
            .lines;

    testWidgets('three tags, then all of them', (tester) async {
      await open(tester);
      expect(find.text('Weekend al lago'), findsOneWidget);
      expect(find.text('12–15 ago 2027'), findsOneWidget);
      expect(_text('486,00 €'), findsOneWidget);
      expect(_text('312,40 €'), findsOneWidget);
      expect(find.text('Montagna'), findsNothing);
      await _tap(tester, find.text('Tutte le etichette (7)'));
      expect(find.text('Montagna'), findsOneWidget);
      expect(find.text('30 dic 2026 – 2 gen 2027'), findsOneWidget);
      await _tap(tester, find.text('Mostra meno'));
      expect(find.text('Montagna'), findsNothing);
    });

    testWidgets('a tag: whole or own part, and its movements', (tester) async {
      await open(tester);
      await _tap(tester, find.text('Weekend al lago'));
      expect(location(tester), tagReportPath('tag-weekend-al-lago'));
      expect(find.text('12–15 agosto 2027'), findsOneWidget);
      expect(_text('268,00 €'), findsOneWidget);
      await _tap(tester, find.text('La mia parte'));
      expect(_text('269,75 €'), findsOneWidget);
      expect(_text('134,00 €'), findsOneWidget);
      // The same choice in the list.
      await systemBack(tester);
      expect(_text('269,75 €'), findsOneWidget);
      expect(find.text('12–15 ago 2027 · La mia parte'), findsOneWidget);
      await _tap(tester, find.text('Weekend al lago'));
      await _tap(tester, find.text('Cibo'));
      expect(location(tester), transactionsPath);
      expect(
        filters(tester),
        const LineFilters(
          split: {SplitFilter.personal, SplitFilter.shared},
          kinds: {'expense'},
          categoryIds: {'cat-cibo'},
          tagIds: {'tag-weekend-al-lago'},
          withExcluded: false,
        ),
      );
    });

    testWidgets('one member: the own part, without the choice', (tester) async {
      analysis.overview = analysisOverview(members: [analysisAnna]);
      await open(tester);
      expect(_text('269,75 €'), findsOneWidget);
      expect(find.text('12–15 ago 2027'), findsOneWidget);
      await _tap(tester, find.text('Weekend al lago'));
      expect(find.text('Importo intero'), findsNothing);
      expect(_text('269,75 €'), findsOneWidget);
    });

    testWidgets('a tag that is gone, and no tag at all', (tester) async {
      await open(tester, location: tagReportPath('tag-other'));
      expect(find.text('Nessuna spesa con questa etichetta'), findsOneWidget);
      reports.tags = const [];
      await systemBack(tester);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.text(noTagsText), findsOneWidget);
    });

    testWidgets('the 730 by payer, and its movements', (tester) async {
      await open(tester);
      await _tap(tester, find.text(deductionsTitle));
      expect(location(tester), deductionsPath);
      expect(find.text('Pagate da te'), findsOneWidget);
      expect(_text('248,40 €'), findsOneWidget);
      expect(find.text('Animali › Veterinario'), findsOneWidget);
      expect(find.text('1 spesa'), findsOneWidget);
      expect(find.text('Pagate da Bruno'), findsOneWidget);
      expect(find.text(onlySharedNote), findsOneWidget);
      expect(find.text(deductionsNote), findsOneWidget);
      await _tap(tester, find.text('Animali › Veterinario'));
      expect(location(tester), transactionsPath);
      final state = _container(tester).read(transactionsViewControllerProvider);
      expect(
        state.filters[TransactionsView.all]!.period,
        TransactionPeriod.range(DateTime(2027), DateTime(2027, 12, 31)),
      );
      expect(
        filters(tester),
        const LineFilters(
          paidBy: {'member-anna'},
          kinds: {'expense'},
          categoryIds: {'cat-veterinario'},
          only730: true,
          withExcluded: false,
        ),
      );
    });

    testWidgets('of another payer only the shared ones open', (tester) async {
      await open(tester, location: deductionsPath);
      await _tap(tester, find.text('Salute').last);
      expect(filters(tester).split, {SplitFilter.shared});
      expect(filters(tester).paidBy, {'member-bruno'});
    });

    testWidgets('before the start date there is nothing to report', (
      tester,
    ) async {
      await open(tester, now: DateTime(2026, 12, 20));
      expect(find.text('La casa parte il 1° gennaio 2027'), findsOneWidget);
      expect(find.text(exportTitle), findsNothing);
    });

    testWidgets('a sheet closed in the meantime shares nothing', (
      tester,
    ) async {
      final finance = movements(date: '2027-09-03');
      await open(tester, finance: finance);
      await _tap(tester, find.text(exportTitle));
      final gate = finance.gate = Completer<void>();
      await tester.tap(find.text('Condividi'));
      await tester.pump();
      expect(find.text('Preparo il file…'), findsOneWidget);
      Navigator.of(tester.element(find.byType(ExportSheet))).pop();
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(sharer.files, isEmpty);
    });

    testWidgets('the year of the 730 goes from the start date to today', (
      tester,
    ) async {
      reports.deductions = {2027: reportDeductions, 2028: const <Deduction>[]};
      await open(
        tester,
        location: deductionsPath,
        now: DateTime(2028, 2, 3, 12),
      );
      IconButton arrow(String tooltip) => tester.widget(
        find.ancestor(
          of: find.byTooltip(tooltip),
          matching: find.byType(IconButton),
        ),
      );
      expect(find.text(noDeductionsText(2028)), findsOneWidget);
      expect(arrow('Anno successivo').onPressed, isNull);
      await _tap(tester, find.byTooltip('Anno precedente'));
      expect(reports.years.toSet(), {2028, 2027});
      expect(find.text('Pagate da te'), findsOneWidget);
      expect(arrow('Anno precedente').onPressed, isNull);
    });

    testWidgets('"Esporta in PDF" shares the year shown', (tester) async {
      await open(tester, location: deductionsPath);
      await tester.runAsync(() async {
        await tester.tap(find.text('Esporta in PDF'));
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
      final SharedFile(:name, :mimeType) = sharer.files.single;
      expect((name, mimeType), ('spese-730-2027.pdf', 'application/pdf'));
    });

    testWidgets('the sheet exports the movements of a month as a table', (
      tester,
    ) async {
      final finance = movements();
      await open(tester, finance: finance);
      await _tap(tester, find.text(exportTitle));
      expect(find.byType(ExportSheet), findsOneWidget);
      expect(find.text('Settembre 2027'), findsOneWidget);
      await _tap(tester, find.text('Condividi'));
      expect(
        find.text('Niente da esportare in questo periodo'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Settembre 2027'));
      await _tap(tester, find.text('ago'));
      await _tap(tester, find.text('Scegli agosto 2027'));
      await _tap(tester, find.text('Condividi'));
      expect(find.byType(ExportSheet), findsNothing);
      final file = sharer.files.single;
      expect(file.name, 'movimenti-2027-08.csv');
      expect(_rowsOf(file.bytes).last[1], 'Panificio Prova');
    });

    testWidgets('the PDFs are of a year', (tester) async {
      await open(tester);
      await _tap(tester, find.text(exportTitle));
      await _tap(tester, find.text("Riepilogo dell'anno"));
      expect(find.text('Anno 2027'), findsNWidgets(2));
      await _tap(tester, find.text('Anno 2027').last);
      expect(find.text('Mese'), findsNothing);
      await _tap(tester, find.text('Scegli 2027'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Condividi'));
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
      expect(sharer.files.single.name, 'riepilogo-2027.pdf');
    });

    testWidgets('an export that fails stays on the sheet and says why', (
      tester,
    ) async {
      await open(tester);
      await _tap(tester, find.text(exportTitle));
      await _tap(tester, find.text("Riepilogo dell'anno"));
      analysis.error = offline;
      await _tap(tester, find.text('Condividi'));
      expect(find.text(analysisOfflineTitle), findsOneWidget);
      analysis.error = const PostgrestException(message: 'x', code: 'XX000');
      await _tap(tester, find.text('Condividi'));
      expect(find.text('Non riesco a creare il file: riprova'), findsOneWidget);
      expect(sharer.files, isEmpty);
    });

    testWidgets('without network the last reports show, and no export', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('reports_test');
      final databases = FileDatabases(dir);
      addTearDown(() async {
        await databases.closeAll();
        dir.deleteSync(recursive: true);
      });
      await open(tester, databases: databases);
      await tester.pumpWidget(const SizedBox());
      reports.error = offline;
      analysis.error = offline;
      await open(tester, databases: databases);
      expect(find.text('Offline'), findsOneWidget);
      expect(_text('486,00 €'), findsOneWidget);
      await _tap(tester, find.text(exportTitle));
      expect(find.byType(ExportSheet), findsNothing);
      await _tap(tester, find.text(deductionsTitle));
      expect(find.text('Pagate da te'), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.ancestor(
                of: find.text('Esporta in PDF'),
                matching: find.bySubtype<ButtonStyleButton>(),
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('the years read before stay in the copy of the device', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('reports_test');
      final databases = FileDatabases(dir);
      addTearDown(() async {
        await databases.closeAll();
        dir.deleteSync(recursive: true);
      });
      Future<void> start() async {
        await tester.pumpWidget(const SizedBox());
        await open(
          tester,
          location: deductionsPath,
          databases: databases,
          now: DateTime(2028, 2, 3, 12),
        );
      }

      await start();
      await _tap(tester, find.byTooltip('Anno precedente'));
      expect(find.text('Pagate da te'), findsOneWidget);
      // Another run reads only 2028, then the network goes.
      await start();
      reports.error = offline;
      analysis.error = offline;
      await start();
      expect(find.text(noDeductionsText(2028)), findsOneWidget);
      await _tap(tester, find.byTooltip('Anno precedente'));
      expect(find.text('Pagate da te'), findsOneWidget);
    });

    testWidgets('never read: the connection, or try again', (tester) async {
      reports.error = offline;
      await open(tester);
      expect(find.text(reportsOfflineText), findsOneWidget);
      reports.error = const PostgrestException(message: 'x', code: 'XX000');
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.text(reportsErrorText), findsOneWidget);
      reports.error = null;
      await _tap(tester, find.text('Riprova'));
      expect(find.text('Weekend al lago'), findsOneWidget);
    });

    testWidgets('large text and a narrow phone', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (final location in [
        reportsPath,
        tagReportPath('tag-weekend-al-lago'),
        deductionsPath,
      ]) {
        setWindow(tester, const Size(320, 568));
        await pumpApp(
          tester,
          location: location,
          now: analysisNow,
          analysis: analysis,
          reports: reports,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
