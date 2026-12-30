import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart';
import 'package:homemade/features/finance/investments/investment_form_screen.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_card.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart';
import 'package:homemade/features/finance/investments/price_history_sheet.dart';
import 'package:homemade/features/finance/investments/prices_sheet.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/bank_fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/investment_fakes.dart';
import 'helpers/pump_app.dart';

/// A phone window tall enough for the whole screen.
const _tall = Size(400, 1500);

/// The time of the device in these tests.
final _now = DateTime(2031, 2, 12, 12);

/// The field of the price [index] in the sheet of the prices.
Finder _price(int index) => find
    .descendant(of: find.byType(PricesSheet), matching: find.byType(TextField))
    .at(index);

Finder _field(String label) => find.widgetWithText(TextField, label);

/// The button [label] of the open sheet or screen.
FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label).last);

void main() {
  group('the millionths', () {
    test('are read as they are typed', () {
      expect(MicroNumber.tryParse('250'), const MicroNumber(250000000));
      expect(MicroNumber.tryParse('8,4'), const MicroNumber(8400000));
      expect(MicroNumber.tryParse('0,000001'), const MicroNumber(1));
      for (final wrong in ['', '0', ',5', '1,2,3', '1,1234567', 'a', '−1']) {
        expect(MicroNumber.tryParse(wrong), isNull, reason: wrong);
      }
      expect(tryParseCents('100'), 10000);
      expect(tryParseCents('100,5'), 10050);
      expect(tryParseCents('1,234'), isNull);
    });

    test('are written in the Italian format', () {
      expect(const MicroNumber(1234567500000).asShares, '1.234.567,500');
      expect(const MicroNumber(11666670).asShares, '11,66667');
      expect(const MicroNumber(8400000).asPrice, '8,4000\u00a0€');
      expect(const MicroNumber(8025467).asAveragePrice, '8,0255\u00a0€');
      expect(
        const MicroNumber(1234500000).typed(MicroNumber.shareDecimals),
        '1234,500',
      );
      expect(formatBasisPoints(-196, sign: true), '−1,96%');
      expect(formatBasisPoints(2100), '21,00%');
    });

    test('are multiplied without overflow and rounded', () {
      const price = MicroNumber(98765432);
      expect(const MicroNumber(20500000).centsAt(price), 202469);
      expect(
        const MicroNumber(9999999000000)
            .centsAt(const MicroNumber(99999000000)),
        99998990000100,
      );
      expect(
        MicroNumber.sharesFor(9800, const MicroNumber(8400000)),
        const MicroNumber(11667000),
      );
      expect(
        MicroNumber.priceFor(200000, const MicroNumber(250000000)),
        const MicroNumber(8000000),
      );
      expect(MicroNumber.sharesFor(0, price), isNull);
    });

    test('the fields take digits and one comma', () {
      final input = DecimalInput(2);
      String type(String before, String after) => input
          .formatEditUpdate(
            TextEditingValue(text: before),
            TextEditingValue(text: after),
          )
          .text;
      expect(type('1', '1.'), '1,');
      expect(type('1,23', '1,234'), '1,23');
      expect(type('1', '1a'), '1');
    });

    test('a price is old after 30 days, and its day reads well', () {
      expect(isStalePrice(DateTime(2031, 1, 13), DateTime(2031, 2, 12)), false);
      expect(isStalePrice(DateTime(2031, 1, 12), DateTime(2031, 2, 12)), true);
      expect(ofDay(DateTime(2031, 2, 11)), "dell'11 feb");
      expect(ofDay(DateTime(2031, 3, 8)), "dell'8 mar");
      expect(ofDay(DateTime(2031, 3)), 'del 1° mar');
    });
  });

  group('H1', () {
    testWidgets('without investments has only the button', (tester) async {
      final router = await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
      );
      expect(find.byType(InvestmentsCard), findsNothing);
      expect(find.textContaining('Con gli investimenti'), findsNothing);
      await tester.tap(find.text(firstInvestmentLabel));
      await tester.pumpAndSettle();
      expect(router.location, newInvestmentPath);
    });

    testWidgets('shows the card, the total apart, and opens H7', (
      tester,
    ) async {
      final banks = FakeBankLinkRepository()..total = 640000;
      final router = await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        banks: banks,
        investments: FakeInvestmentsRepository(twoFunds()),
      );
      expect(find.text('6.400,00\u00a0€'), findsOneWidget);
      expect(
        find.text('Con gli investimenti 10.000,00\u00a0€'),
        findsOneWidget,
      );
      expect(find.text("+70,00\u00a0€ (+1,98%) dall'acquisto"), findsOneWidget);
      expect(find.text('−30,00\u00a0€'), findsOneWidget);
      expect(find.byIcon(Symbols.schedule_rounded), findsNothing);
      expect(find.text(firstInvestmentLabel), findsNothing);
      await tester.tap(find.text('Fondo Azionario Esempio'));
      await tester.pumpAndSettle();
      expect(router.location, investmentPath('f1'));
    });

    testWidgets('saves only the prices that were typed', (tester) async {
      final investments = FakeInvestmentsRepository(twoFunds());
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        investments: investments,
      );
      await tester.tap(find.text(updatePricesLabel));
      await tester.pumpAndSettle();
      expect(_button(tester, savePricesLabel(0)).onPressed, isNull);
      final second = find.descendant(
        of: find.byType(PricesSheet),
        matching: find.text('Fondo Obbligazionario Esempio'),
      );
      await tester.tap(second);
      await tester.pump();
      expect(tester.widget<TextField>(_price(1)).focusNode?.hasFocus, isTrue);
      // The back of Android closes the keyboard and leaves the focus.
      tester.testTextInput.hide();
      await tester.tap(second);
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(_price(1), '5.12');
      await tester.pump();
      await tester.tap(find.text(savePricesLabel(1)));
      await tester.pumpAndSettle();
      expect(investments.writes, [
        {
          'prices': ['f2 2031-02-12 5120000'],
        },
      ]);
      expect(find.byType(PricesSheet), findsNothing);
      expect(find.text(savedInvestmentSnack), findsOneWidget);
    });

    testWidgets('a failed read leaves the accounts, with a retry', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..error = TimeoutException('no answer');
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        investments: investments,
      );
      expect(find.text(manualAccountsTitle), findsOneWidget);
      expect(find.text(readInvestmentsFailedText), findsOneWidget);
      investments.error = null;
      await tester.tap(find.text(retryInvestmentsLabel));
      await tester.pumpAndSettle();
      expect(find.byType(InvestmentsCard), findsOneWidget);
    });

    testWidgets('offline shows the last ones read, without changes', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('investments_test');
      final databases = FileDatabases(dir);
      addTearDown(() async {
        await databases.closeAll();
        dir.deleteSync(recursive: true);
      });
      final investments = FakeInvestmentsRepository(twoFunds());
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        investments: investments,
        financeDatabases: databases.opener,
      );
      // Another run of the app, offline.
      investments.error = TimeoutException('no answer');
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        banks: FakeBankLinkRepository()
          ..errors['readOverview'] = TimeoutException('no answer'),
        investments: investments,
        financeDatabases: databases.opener,
      );
      expect(find.text(readAccountsFailedMessage), findsOneWidget);
      expect(find.byType(InvestmentsCard), findsOneWidget);
      final add = tester.widget<TextButton>(
        find.widgetWithText(TextButton, addInvestmentLabel),
      );
      expect(add.onPressed, isNull);
    });

    testWidgets('the archived ones stay closed until asked', (tester) async {
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        investments: FakeInvestmentsRepository(
          investmentsOf([investmentRow(archived: true, weightBp: null)]),
        ),
      );
      expect(find.byType(InvestmentsCard), findsNothing);
      expect(find.text('Fondo Azionario Esempio'), findsNothing);
      await tester.tap(find.text(archivedInvestmentsText(1)));
      await tester.pumpAndSettle();
      expect(find.text('Fondo Azionario Esempio'), findsOneWidget);
    });

    testWidgets('fits with the text at 200%', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        location: accountsPath,
        now: DateTime(2031, 4),
        window: const Size(400, 3000),
        investments: FakeInvestmentsRepository(twoFunds()),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(InvestmentsCard), findsOneWidget);
    });
  });

  group('H7', () {
    Future<FakeInvestmentsRepository> open(
      WidgetTester tester, [
      FakeInvestmentsRepository? repository,
    ]) async {
      final investments = repository ?? FakeInvestmentsRepository(twoFunds());
      await pumpApp(
        tester,
        location: investmentPath('f1'),
        now: _now,
        window: _tall,
        investments: investments,
      );
      return investments;
    }

    testWidgets('shows value, gains, price, shares and operations', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('21,00% del patrimonio'), findsOneWidget);
      expect(find.text('+5,00%'), findsOneWidget);
      expect(find.text('+2,44%'), findsOneWidget);
      expect(find.text('Prezzo del 31 dic 8,2000\u00a0€'), findsOneWidget);
      expect(find.text('11 feb · inserito a mano'), findsOneWidget);
      expect(find.text('250,000'), findsOneWidget);
      expect(find.text('1° gen · 250,000 quote'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks the price of 31 December when it is missing', (
      tester,
    ) async {
      final investments = await open(
        tester,
        FakeInvestmentsRepository(
          investmentsOf([investmentRow(yearGain: null, yearGainBp: null)]),
        ),
      );
      expect(find.text(missingYearPriceText), findsOneWidget);
      await tester.tap(find.text(addPriceLabel));
      await tester.pumpAndSettle();
      await tester.enterText(_price(0), '8');
      await tester.pump();
      await tester.tap(find.text(savePricesLabel(1)));
      await tester.pumpAndSettle();
      expect(investments.writes, [
        {
          'prices': ['f1 2030-12-31 8000000'],
        },
      ]);
    });

    testWidgets('a purchase: the price gives the shares, until typed', (
      tester,
    ) async {
      final investments = await open(tester);
      await tester.tap(find.text(buyTitle));
      await tester.pumpAndSettle();
      final save = saveOperationLabel(OperationKind.buy);
      expect(_button(tester, save).onPressed, isNull);
      await tester.enterText(_field(paidLabel), '100');
      await tester.pump();
      // The shares can come later.
      expect(find.text(missingSharesNote), findsOneWidget);
      expect(_button(tester, save).onPressed, isNotNull);
      await tester.enterText(_field(feesLabel), '2');
      await tester.enterText(_field(priceLabel), '8,4');
      await tester.pump();
      expect(find.text('11,667'), findsOneWidget);
      expect(find.text('261,667'), findsOneWidget);
      expect(find.text('8,0255\u00a0€'), findsOneWidget);
      await tester.enterText(_field(sharesLabel), '11,7');
      await tester.enterText(_field(priceLabel), '8,5');
      await tester.pump();
      expect(find.text('11,7'), findsOneWidget);
      await tester.tap(find.text(save));
      await tester.pumpAndSettle();
      expect(investments.writes.single, {
        'operation': 'buy',
        'id': isA<String>(),
        'new': true,
        'date': '2031-02-12',
        'shares': 11700000,
        'amount': 10000,
        'fees': 200,
        'price': 8500000,
      });
      expect(find.text(savedInvestmentSnack), findsOneWidget);
    });

    testWidgets('a sale of every share, refused and sent again', (
      tester,
    ) async {
      final investments = await open(tester);
      investments.result = const OpResult(
        status: 'error',
        error: 'not_enough_quantity',
      );
      await tester.tap(find.text(sellTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(allSharesLabel));
      await tester.enterText(_field(receivedLabel), '2100');
      await tester.pump();
      expect(find.text('2.000,00\u00a0€'), findsWidgets);
      expect(find.text('0,000'), findsOneWidget);
      final save = find.text(saveOperationLabel(OperationKind.sell));
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.textContaining('superano le quote'), findsOneWidget);
      investments.writeError = TimeoutException('no answer');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(investmentNeedsConnection), findsOneWidget);
      investments
        ..writeError = null
        ..result = const OpResult(status: 'unchanged', version: 1);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(OperationSheet), findsNothing);
      // The same id every time: never two sales.
      expect({for (final call in investments.writes) call['id']}, hasLength(1));
      expect(investments.writes.last['shares'], 250000000);
    });

    testWidgets('completes a payment without shares, and deletes it', (
      tester,
    ) async {
      final investments = await open(
        tester,
        FakeInvestmentsRepository(
          investmentsOf(
            [investmentRow(pending: 10000, cost: 210000, value: 220000)],
            operations: [
              operationRow(
                id: 'o2',
                kind: 'buy',
                date: '2031-02-10',
                quantity: null,
                amount: 10000,
              ),
              operationRow(),
            ],
          ),
        ),
      );
      expect(find.textContaining('in attesa delle quote'), findsOneWidget);
      // Without the payment: only the cost of the shares.
      expect(find.text('Costo totale 2.000,00\u00a0€'), findsOneWidget);
      await tester.tap(find.text(completeLabel));
      await tester.pumpAndSettle();
      expect(find.text(completePurchaseTitle), findsOneWidget);
      // No price near its day: nothing is estimated.
      expect(find.text(exactSharesNote), findsOneWidget);
      expect(_button(tester, confirmSharesLabel).onPressed, isNull);
      await tester.enterText(_field(sharesLabel), '11,9');
      await tester.pump();
      await tester.tap(find.text(confirmSharesLabel));
      await tester.pumpAndSettle();
      expect(investments.writes.single['new'], false);
      expect(investments.writes.single['id'], 'o2');
      expect(investments.writes.single['shares'], 11900000);
      expect(investments.writes.single['amount'], 10000);

      await tester.tap(find.textContaining('$buyTitle · '));
      await tester.pumpAndSettle();
      await tester.tap(find.text(deleteOperationLabel));
      await tester.pumpAndSettle();
      expect(investments.writes, hasLength(1));
      await tester.tap(find.text(deleteOperationLabel).last);
      await tester.pumpAndSettle();
      expect(investments.writes.last, {'delete': 'o2', 'version': 1});
    });

    testWidgets('changes the name, then archives', (tester) async {
      final investments = await open(tester);
      Future<void> choose(String label) async {
        await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await choose(editInvestmentLabel);
      await tester.enterText(_field(investmentNameLabel), 'Fondo Alfa');
      await tester.pump();
      await tester.tap(find.text(saveInvestmentLabel));
      await tester.pumpAndSettle();
      expect(investments.writes.last['name'], 'Fondo Alfa');
      expect(investments.writes.last['archived'], false);

      await choose(archiveInvestmentLabel);
      expect(investments.writes.last['archived'], true);
      expect(find.text(archivedInvestmentSnack), findsOneWidget);
    });

    testWidgets('deletes a price of the history, and takes it back', (
      tester,
    ) async {
      final investments = await open(tester);
      await tester.tap(find.text(openPriceHistoryLabel));
      await tester.pumpAndSettle();
      expect(find.text('31 dic 2030 · a mano'), findsOneWidget);
      await tester.tap(find.byTooltip(deletePriceTooltip).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(investments.writes, [
        {
          'prices': ['f1 2030-12-31 null'],
        },
        {
          'prices': ['f1 2030-12-31 8200000'],
        },
      ]);
    });

    testWidgets('a new try with other numbers keeps the last ones', (
      tester,
    ) async {
      final investments = await open(tester);
      // The first try arrived, its answer did not.
      investments.writeError = TimeoutException('no answer');
      await tester.tap(find.text(buyTitle));
      await tester.pumpAndSettle();
      await tester.enterText(_field(paidLabel), '100');
      await tester.pump();
      final save = find.text(saveOperationLabel(OperationKind.buy));
      await tester.tap(save);
      await tester.pumpAndSettle();
      investments
        ..writeError = null
        ..result = const OpResult(status: 'unchanged', version: 1);
      await tester.enterText(_field(paidLabel), '120');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        [for (final call in investments.writes) (call['new'], call['amount'])],
        [(true, 10000), (true, 12000), (false, 12000)],
      );
    });

    testWidgets('offline only the history of the prices opens', (tester) async {
      final investments = await open(tester);
      investments.error = TimeoutException('no answer');
      await tester.fling(find.text('Quote'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, buyTitle))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
      await tester.pumpAndSettle();
      final edit = tester.widget<PopupMenuItem<VoidCallback>>(
        find.widgetWithText(PopupMenuItem<VoidCallback>, editInvestmentLabel),
      );
      expect(edit.enabled, isFalse);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.tap(find.text(openPriceHistoryLabel));
      await tester.pumpAndSettle();
      expect(find.text(noPriceChangesText), findsOneWidget);
      expect(find.text('31 dic 2030 · a mano'), findsOneWidget);
      final bin = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Symbols.delete_rounded).first,
      );
      expect(bin.onPressed, isNull);
    });

    testWidgets('the history shows the differences and every correction', (
      tester,
    ) async {
      final investments = await open(tester);
      investments.history = priceDays();
      await tester.tap(find.text(openPriceHistoryLabel));
      await tester.pumpAndSettle();
      for (final text in [
        '11 feb 2031 · automatico',
        '\u22120,1000\u00a0€ (\u22121,18%)',
        '10 feb 2031 · a mano',
        '+0,3000\u00a0€ (+3,66%)',
        "Corretto l'11 feb 2031: era 8,0500\u00a0€, automatico",
        '15 gen 2031 · eliminato',
        'Eliminato il 16 gen 2031: era 82,0000\u00a0€, a mano',
        '31 dic 2030 · a mano',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      // The deleted one cannot be deleted again.
      expect(find.byTooltip(deletePriceTooltip), findsNWidgets(3));
      expect(find.text(noPriceChangesText), findsNothing);
      expect(find.text(morePricesLabel), findsNothing);
    });

    testWidgets('a long history shows its days a page at a time', (
      tester,
    ) async {
      final investments = await open(tester);
      investments.history = [
        for (var back = 0; back < 60; back++)
          priceDayRow(
            isoDate(DateTime(2031, 2, 11 - back)),
            price: 8400000,
            change: 0,
            changeBp: 0,
          ),
      ];
      await tester.tap(find.text(openPriceHistoryLabel));
      await tester.pumpAndSettle();
      expect(find.text(samePriceText), findsNWidgets(50));
      await tester.ensureVisible(find.text(morePricesLabel));
      await tester.tap(find.text(morePricesLabel));
      await tester.pumpAndSettle();
      expect(find.text(samePriceText), findsNWidgets(60));
      expect(find.text(morePricesLabel), findsNothing);
    });

    testWidgets('a price of the history opens with its own value', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      await tester.ensureVisible(find.text(openPriceHistoryLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(openPriceHistoryLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('31 dic 2030 · a mano'));
      await tester.pumpAndSettle();
      expect(find.text('Salvato 8,2000\u00a0€ del 31 dic'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without shares left proposes to archive', (tester) async {
      await open(
        tester,
        FakeInvestmentsRepository(
          investmentsOf(
            [
              investmentRow(
                quantity: 0,
                averagePrice: null,
                cost: 0,
                value: 0,
                gainBp: null,
                realized: 1000,
              ),
            ],
            operations: [operationRow()],
          ),
        ),
      );
      expect(find.text(soldOutText), findsOneWidget);
      expect(find.text('+10,00\u00a0€'), findsOneWidget);
    });

    testWidgets('fits with the text at 200%', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('the automatic price', () {
    Future<FakeInvestmentsRepository> open(
      WidgetTester tester,
      Map<String, Object?> auto, {
      bool archived = false,
      String? location,
    }) async {
      final investments = FakeInvestmentsRepository(
        investmentsOf([investmentRow(auto: auto, archived: archived)]),
      );
      await pumpApp(
        tester,
        location: location ?? investmentPath('f1'),
        now: _now,
        window: _tall,
        investments: investments,
      );
      return investments;
    }

    void answer(FakeInvestmentsRepository investments, [Object? auto]) =>
        investments.data = investmentsOf([
          investmentRow(auto: auto as Map<String, Object?>? ?? autoRow()),
        ]);

    testWidgets('is not there for who cannot use it', (tester) async {
      await open(tester, autoRow(available: false, enabled: false));
      expect(find.text(autoPriceTitle), findsNothing);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('is not there for an archived investment', (tester) async {
      await open(tester, autoRow(), archived: true);
      expect(find.text(autoPriceTitle), findsNothing);
    });

    testWidgets('is off until turned on, then goes off again', (tester) async {
      final investments = await open(tester, autoRow(enabled: false));
      expect(tester.widget<Switch>(find.byType(Switch)).value, false);
      expect(find.text(autoPriceOffText), findsOneWidget);

      answer(investments);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(investments.writes, [
        {'auto on': 'f1'},
      ]);
      expect(find.text(autoPriceStartedSnack), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, true);
      expect(find.text('Letto il 12 feb'), findsOneWidget);

      answer(investments, autoRow(enabled: false));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(investments.writes.last, {'auto off': 'f1'});
      expect(tester.widget<Switch>(find.byType(Switch)).value, false);
    });

    testWidgets('not turned on, the reason stays on the page', (tester) async {
      final investments = await open(tester, autoRow(enabled: false));
      investments.result = const OpResult(
        status: 'error',
        error: 'fund_not_found',
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, false);
      expect(find.textContaining('Non trovo questo ISIN'), findsOneWidget);

      investments.result = const OpResult(status: 'ok');
      answer(investments);
      await tester.tap(find.text(retryAutoPriceLabel));
      await tester.pumpAndSettle();
      expect(investments.writes, hasLength(2));
      expect(find.textContaining('Non trovo questo ISIN'), findsNothing);
    });

    testWidgets('without an answer it shows what the server did', (
      tester,
    ) async {
      final investments = await open(tester, autoRow(enabled: false));
      investments.writeError = const SocketException('no network');
      answer(investments);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, true);
      expect(find.text(investmentNeedsConnection), findsNothing);
    });

    testWidgets('a reading that failed is shown, and tried again', (
      tester,
    ) async {
      final investments = await open(
        tester,
        autoRow(error: 'unavailable', checkedAt: '2031-02-09T12:00:00Z'),
      );
      expect(find.text(AutoPriceError.unavailable.label), findsOneWidget);
      expect(find.text('Letto il 9 feb'), findsOneWidget);

      answer(investments);
      await tester.tap(find.text(retryAutoPriceLabel));
      await tester.pumpAndSettle();
      expect(investments.writes, [
        {'auto on': 'f1'},
      ]);
      expect(find.text(AutoPriceError.unavailable.label), findsNothing);
      expect(find.text(autoPriceReadSnack), findsOneWidget);
    });

    testWidgets('a price too far away is confirmed or refused', (tester) async {
      final waiting = autoRow(waiting: 9500000, waitingDate: '2031-02-12');
      final investments = await open(tester, waiting);
      expect(
        find.text('Nuovo prezzo 9,5000\u00a0€ del 12 feb'),
        findsOneWidget,
      );
      await tester.tap(find.text(confirmPriceLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(refusePriceLabel));
      await tester.pumpAndSettle();
      expect(investments.writes, [
        {'resolve': 'f1 2031-02-12', 'accepted': true},
        {'resolve': 'f1 2031-02-12', 'accepted': false},
      ]);
    });

    testWidgets('H1 tells what to look at', (tester) async {
      await open(
        tester,
        autoRow(error: 'fund_missing'),
        location: accountsPath,
      );
      expect(
        find.textContaining(priceNotReadText, findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('fits with the text at 200%', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(
        tester,
        autoRow(
          error: 'unavailable',
          waiting: 9500000,
          waitingDate: '2031-02-12',
        ),
      );
      expect(tester.takeException(), isNull);
    });

    test('a snapshot saved before it is still read', () {
      final investment = Investment.fromJson(investmentRow());
      expect(investment.autoPrice, false);
      expect(investment.autoError, null);
    });
  });

  group('H8', () {
    testWidgets('saves what is held, with the two prices', (tester) async {
      final investments = FakeInvestmentsRepository();
      await pumpApp(
        tester,
        location: newInvestmentPath,
        now: _now,
        window: _tall,
        investments: investments,
      );
      TextButton save() => tester.widget<TextButton>(
        find.widgetWithText(TextButton, saveInvestmentLabel),
      );
      expect(save().onPressed, isNull);
      await tester.enterText(_field(investmentNameLabel), 'Fondo Alfa');
      await tester.enterText(_field(isinLabel), 'zz0000000016');
      await tester.enterText(_field(sharesLabel), '250');
      await tester.pump();
      // Shares without their cost are not enough.
      expect(save().onPressed, isNull);
      await tester.enterText(_field(averagePriceFieldLabel), '8');
      await tester.enterText(_field(lastPriceLabel), '8,4');
      await tester.enterText(_field(yearStartPriceLabel), '8,2');
      await tester.pump();
      expect(find.text('2.100,00\u00a0€'), findsOneWidget);
      investments.data = twoFunds();
      await tester.tap(find.text(saveInvestmentLabel));
      await tester.pumpAndSettle();
      expect(investments.writes.single, {
        'create': 'Fondo Alfa',
        'id': isA<String>(),
        'isin': 'ZZ0000000016',
        'class': 'other',
        'shares': 250000000,
        'cost': 200000,
        'prices': {'2031-02-12': 8400000, '2030-12-31': 8200000},
      });
      expect(find.byType(InvestmentFormScreen), findsNothing);
      expect(
        tester
            .widget<InvestmentDetailScreen>(find.byType(InvestmentDetailScreen))
            .investmentId,
        investments.writes.single['id'],
      );
    });

    testWidgets('takes the total cost, and opens the one with that ISIN', (
      tester,
    ) async {
      final investments = FakeInvestmentsRepository(twoFunds())
        ..result = const OpResult(status: 'error', error: 'isin_taken');
      await pumpApp(
        tester,
        location: newInvestmentPath,
        now: _now,
        window: _tall,
        investments: investments,
      );
      await tester.enterText(_field(investmentNameLabel), 'Fondo Alfa');
      await tester.enterText(_field(isinLabel), 'ZZ0000000016');
      await tester.enterText(_field(sharesLabel), '3');
      await tester.tap(find.text(totalCostLabel));
      await tester.pumpAndSettle();
      await tester.enterText(_field(totalCostLabel), '10,01');
      await tester.pump();
      await tester.tap(find.text(saveInvestmentLabel));
      await tester.pumpAndSettle();
      expect(investments.writes.single['cost'], 1001);
      await tester.tap(find.text(openInvestmentLabel));
      await tester.pumpAndSettle();
      expect(find.byType(InvestmentFormScreen), findsNothing);
      expect(find.text('21,00% del patrimonio'), findsOneWidget);
    });
  });
}
