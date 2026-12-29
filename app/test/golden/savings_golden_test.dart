@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/cache/finance_database.dart'
    show CachedMember;
import 'package:homemade/features/finance/finance_shell.dart';
import 'package:homemade/features/finance/savings/link_saving_sheets.dart';
import 'package:homemade/features/finance/savings/piggy_bank_form.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_bank_screen.dart';
import 'package:homemade/features/finance/savings/piggy_banks_screen.dart';
import 'package:homemade/features/finance/savings/put_aside_sheet.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show detailPath;
import 'package:material_ui/material_ui.dart';

import '../helpers/amount_input.dart';
import '../helpers/analysis_fakes.dart';
import '../helpers/design_harness.dart';
import '../helpers/finance_fakes.dart';
import '../helpers/history_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/savings_fakes.dart';

/// Salvadanai (C4) against its board, with its cards in Riepilogo and in
/// Analisi and its row in E1. Invented numbers, Teal dark.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(
    WidgetTester tester,
    String location, {
    FakePiggyBanksRepository? piggyBanks,
    List<CachedMember>? members,
    DateTime? now,
    double height = 844,
    double textScale = 1,
    double width = 390,
    FakeHistoryRepository? history,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    setWindow(tester, Size(width, height));
    tester.platformDispatcher
      ..platformBrightnessTestValue = Brightness.dark
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(
      tester,
      location: location,
      now: now ?? DateTime(2031, 11, 21, 12),
      piggyBanks: piggyBanks ?? FakePiggyBanksRepository(boardBanks()),
      history: history,
      finance: FakeFinanceRemote(members: members)
        ..addMovement(
          transactionOf(
            't1',
            cents: -10000,
            date: '2031-11-20',
            counterparty: 'Conto deposito di prova',
          ),
          kind: 'saving',
        )
        ..addMovement(
          transactionOf(
            't2',
            cents: 5000,
            date: '2031-11-12',
            counterparty: 'Conto deposito di prova',
            minute: 1,
          ),
          kind: 'saving',
        ),
    );
  }

  Future<void> matches(Type screen, String name) => expectLater(
    find.byType(screen),
    matchesGoldenFile('goldens/savings_$name.png'),
  );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('C4', (tester) async {
    await open(tester, piggyBanksPath);
    await matches(PiggyBanksScreen, 'list_phone_dark');
  });

  testWidgets('C4 without piggy banks', (tester) async {
    await open(tester, piggyBanksPath, piggyBanks: FakePiggyBanksRepository());
    await matches(PiggyBanksScreen, 'empty_phone_dark');
  });

  testWidgets('C4.1', (tester) async {
    await open(tester, piggyBankPath('vacanze'));
    await matches(PiggyBankScreen, 'detail_phone_dark');
  });

  testWidgets('C4.1 with the trend chart', (tester) async {
    await open(
      tester,
      piggyBankPath('vacanze'),
      history: FakeHistoryRepository(
        lines: {
          'vacanze': piggyBankLine(DateTime(2031, 11, 21), const {
            17: 50000,
            11: 50000,
            3: 20000,
          }),
        },
      ),
    );
    await matches(PiggyBankScreen, 'trend_phone_dark');
  });

  testWidgets('C4.1 archived', (tester) async {
    await open(tester, piggyBankPath('bici'));
    await matches(PiggyBankScreen, 'archived_phone_dark');
  });

  testWidgets('C4.1 with the text at 200% on a small phone', (tester) async {
    await open(
      tester,
      piggyBankPath('vacanze'),
      textScale: 2,
      width: 340,
      height: 1700,
    );
    await matches(PiggyBankScreen, 'detail_text_200');
  });

  testWidgets('C4.2 with three members', (tester) async {
    await open(
      tester,
      newPiggyBankPath,
      members: [...twoMembers(), member(carlaId, 'Carla')],
    );
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Vacanze');
    await tester.enterText(fields.at(1), '3000,00');
    await tap(tester, 'Bruno');
    await matches(PiggyBankFormScreen, 'form_phone_dark');
  });

  testWidgets('"Accantona"', (tester) async {
    await open(tester, piggyBankPath('vacanze'));
    await tap(tester, putAsideLabel);
    await typeAmount(tester, '200');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await matches(MaterialApp, 'put_aside_phone_dark');
  });

  testWidgets('"Collega un movimento"', (tester) async {
    await open(tester, piggyBankPath('vacanze'));
    await tap(tester, linkMovementLabel);
    await matches(MaterialApp, 'link_phone_dark');
  });

  testWidgets('the row of E1 and its sheet', (tester) async {
    await open(tester, detailPath('t1'));
    await tap(tester, piggyBankChoiceTitle);
    await matches(MaterialApp, 'choice_phone_dark');
  });

  testWidgets('the card of C1', (tester) async {
    await open(tester, '/finance/summary', height: 1300);
    await matches(FinanceShell, 'summary_phone_dark');
  });

  testWidgets('the card of G1', (tester) async {
    await open(tester, analysisPath, now: analysisNow, height: 2300);
    await tap(tester, 'Personale');
    await matches(FinanceShell, 'analysis_phone_dark');
  });
}
