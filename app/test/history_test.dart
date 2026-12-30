import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/swipe_pages.dart';
import 'package:homemade/design/trend_chart.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/history/history_pages.dart';
import 'package:homemade/features/finance/history/supabase_history_repository.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'helpers/analysis_fakes.dart';
import 'helpers/bank_fakes.dart';
import 'helpers/history_fakes.dart';
import 'helpers/investment_fakes.dart';
import 'helpers/pump_app.dart';
import 'helpers/savings_fakes.dart';

/// A phone window tall enough for the whole screen.
const _tall = Size(400, 1700);

/// The day and the time of the device in these tests.
final _today = DateTime(2031, 2, 12);
final _now = DateTime(2031, 2, 12, 12);

/// A line of [cents] that ends today.
HistoryLine _line(List<int> cents, {DateTime? estimatedUntil}) => HistoryLine(
  firstDay: DateTime(2031, 2, 12 - cents.length + 1),
  cents: cents,
  estimatedUntil: estimatedUntil,
);

FakeBankLinkRepository _banks() => FakeBankLinkRepository()
  ..accounts = const [
    OwnAccount(
      id: 'cash',
      kind: 'cash',
      name: 'Contanti',
      version: 1,
      openingBalanceCents: 640000,
      balance: AccountBalance(currency: 'EUR', type: '', cents: 640000),
    ),
  ];

FakeHistoryRepository _totals([DateTime? today]) => FakeHistoryRepository(
  totals: {
    HistoryKind.accounts: accountLine(today ?? _today, cents: 640000),
    HistoryKind.investments: investmentLine(
      today ?? _today,
      cents: 360000,
      costCents: 353000,
    ),
    HistoryKind.netWorth: accountLine(today ?? _today, cents: 1000000),
  },
);

/// The bubble under the finger is painted: what it reads is in no widget.
int? _touched(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find
        .descendant(
          of: find.byType(TrendChart),
          matching: find.byType(CustomPaint),
        )
        .first,
  );
  // The painter is private, its field is not.
  return (paint.painter! as dynamic).touched as int?;
}

void main() {
  group('a line', () {
    test('is read from the answer of the server', () {
      final line = HistoryLine.fromJson(const {
        'kind': 'investments',
        'first_day': '2031-01-31',
        'cents': [100, 200],
        'cost_cents': [90, 190],
        'change_cents': [0, 10],
        'estimated_until': '2031-01-31',
      });
      expect(line.firstDay, DateTime(2031, 1, 31));
      expect(line.cents, [100, 200]);
      expect(line.costCents, [90, 190]);
      expect(line.changeCents, [0, 10]);
      expect(line.estimatedUntil, DateTime(2031, 1, 31));
      expect(line.enough, isFalse);
    });

    test('is cut to a period, up to its end or to today', () {
      // 400 days up to 12 Feb 2031; the value is the number of the day.
      final line = _line([for (var day = 0; day < 400; day++) day]);
      final january = line.within(DateTime(2031), DateTime(2031, 1, 31))!;
      expect(january.firstDay, DateTime(2031));
      expect(january.lastDay, DateTime(2031, 1, 31));
      expect(january.cents, hasLength(31));
      // From the value of 31 December.
      expect(january.changeCents, 31);
      expect(changeText(january, _today), 'nel periodo');

      final quarter = line.within(DateTime(2031), DateTime(2031, 3, 31))!;
      expect(quarter.lastDay, _today);
      expect(quarter.cents.last, 399);

      expect(line.within(DateTime(2031, 2, 13), DateTime(2031, 3)), isNull);
      expect(line.within(DateTime(2029), DateTime(2029, 12, 31)), isNull);
    });

    test('that starts inside the period says from when', () {
      final slice = _line(
        [100, 300, 250],
        estimatedUntil: DateTime(2031, 2, 10),
      ).within(DateTime(2031, 2), DateTime(2031, 2, 28))!;
      expect(slice.cents, [100, 300, 250]);
      expect(slice.changeCents, 150);
      expect(slice.estimated, 1);
      expect(changeText(slice, _today), 'dal 10 feb');
      // Also when it starts with the period: nothing is known before.
      final same = _line([100, 300, 250])
          .within(DateTime(2031, 2, 10), DateTime(2031, 2, 28))!;
      expect(changeText(same, _today), 'dal 10 feb');
    });

    test('the estimated days before the period do not count', () {
      final line = _line(
        List.filled(100, 5),
        estimatedUntil: DateTime(2030, 11, 20),
      );
      int estimated(int month) => line
          .within(DateTime(2030, month), DateTime(2030, month + 1, 0))!
          .estimated;
      expect(estimated(12), 0);
      // The line starts on the 5th.
      expect(estimated(11), 16);
      expect(line.all.estimated, 16);
    });

    test('the change can come from other values', () {
      final line = HistoryLine(
        firstDay: _today,
        cents: const [100, 700],
        changeCents: const [0, 20],
      );
      expect(line.all.changeCents, 20);
    });

    test('is read by the screen reader', () {
      expect(
        historySemantics(_line([10000, 8000, 15000, 12000]).all, _today),
        'Andamento, dal 9 feb; da 100,00\u00a0€ il 9 feb a 120,00\u00a0€ '
        'oggi; minimo 80,00\u00a0€ il 10 feb; massimo 150,00\u00a0€ '
        "l'11 feb",
      );
      expect(
        historySemantics(
          _line([for (var day = 0; day < 43; day++) 10000 + day])
              .within(DateTime(2031), DateTime(2031, 1, 31))!,
          _today,
        ),
        'Andamento, dal 1° gen; da 100,00\u00a0€ il 1° gen a 100,30\u00a0€ '
        'il 31 gen; minimo 100,00\u00a0€ il 1° gen; '
        'massimo 100,30\u00a0€ il 31 gen',
      );
    });
  });

  group('the scale', () {
    test('has from two to four round values and every point', () {
      for (final (low, high) in const [
        (0, 0),
        (0, 1),
        (99, 101),
        (120, 180),
        (-4500, -4500),
        (-32050, 12000),
        (123456, 123456),
        (580000, 770000),
        (338000, 364000),
        (-100000, 100000),
        (1, 999999999),
      ]) {
        final scale = TrendScale.of(low, high);
        final why = '$low..$high: ${scale.low} ${scale.high} ${scale.ticks}';
        expect(scale.ticks.length, inInclusiveRange(2, 4), reason: why);
        expect(scale.low, lessThanOrEqualTo(low), reason: why);
        expect(scale.high, greaterThanOrEqualTo(high), reason: why);
        for (final tick in scale.ticks) {
          expect(tick, inInclusiveRange(scale.low, scale.high), reason: why);
          expect(tick % 100, 0, reason: why);
        }
      }
    });

    test('does not make a small change large', () {
      final scale = TrendScale.of(1000000, 1001000);
      expect(scale.high - scale.low, greaterThanOrEqualTo(200000));
    });
  });

  test('the repository calls the functions with their names', () async {
    final calls = <(String, String)>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'anon',
      httpClient: MockClient((request) async {
        calls.add((request.url.path.split('/').last, request.body));
        return http.Response(
          request.url.path.endsWith('my_wealth_history')
              ? '[{"kind":"net_worth","first_day":"2031-02-11",'
                    '"cents":[1,2],"cost_cents":null,"change_cents":[0,1],'
                    '"estimated_until":null}]'
              : '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final repository = SupabaseHistoryRepository(client);
    final totals = await repository.readTotals(_today);
    expect(totals.keys, [HistoryKind.netWorth]);
    expect(totals.values.single.cents, [1, 2]);
    for (final kind in [
      HistoryKind.account,
      HistoryKind.investment,
      HistoryKind.piggyBank,
    ]) {
      expect(await repository.read(kind, 'x', _today), isNull);
    }
    expect(calls, [
      ('my_wealth_history', '{"today":"2031-02-12"}'),
      ('my_account_history', '{"account_id":"x","today":"2031-02-12"}'),
      ('my_investment_history', '{"investment_id":"x","today":"2031-02-12"}'),
      ('my_piggy_bank_history', '{"piggy_bank_id":"x","today":"2031-02-12"}'),
    ]);
  });

  group('H1', () {
    testWidgets('has a page for the accounts, the investments and all', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        banks: _banks(),
        investments: FakeInvestmentsRepository(twoFunds()),
        history: _totals(),
      );
      expect(find.textContaining('Con gli investimenti'), findsNothing);
      expect(find.byType(PageDots), findsOneWidget);
      Finder change(String text) => find.textContaining(text).hitTestable();
      expect(find.text(accountsTitle).hitTestable(), findsOneWidget);
      // 120 days: everything there is.
      expect(change('dal 16 ott 2030'), findsOneWidget);
      expect(change(withoutPaymentsText), findsNothing);

      await tester.drag(find.byType(SwipePages), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(change(withoutPaymentsText), findsOneWidget);
      expect(find.text(costLabel).hitTestable(), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(wealthTitle).last);
      await tester.pumpAndSettle();
      expect(find.text('10.000,00\u00a0€').hitTestable(), findsOneWidget);

      // Past the last page there is nothing.
      await tester.drag(find.byType(SwipePages), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(find.text(wealthTitle).hitTestable(), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('without investments has one page and no dots', (tester) async {
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        banks: _banks(),
        history: _totals(),
      );
      expect(find.byType(TrendChart), findsOneWidget);
      expect(find.byType(PageDots), findsNothing);
    });

    testWidgets('with less than a week of data stays as it was', (
      tester,
    ) async {
      final short = _line(List.filled(6, 640000));
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        banks: _banks(),
        investments: FakeInvestmentsRepository(twoFunds()),
        history: FakeHistoryRepository(
          totals: {
            HistoryKind.accounts: short,
            HistoryKind.investments: short,
            HistoryKind.netWorth: short,
          },
        ),
      );
      expect(find.byType(TrendChart), findsNothing);
      expect(find.textContaining('Con gli investimenti'), findsOneWidget);
    });

    testWidgets('a line that cannot be read is not an error', (tester) async {
      final history = _totals()..error = Exception('offline');
      await pumpApp(
        tester,
        location: accountsPath,
        now: _now,
        window: _tall,
        banks: _banks(),
        history: history,
      );
      expect(history.reads, isNotEmpty);
      expect(find.byType(TrendChart), findsNothing);
      expect(find.text('6.400,00\u00a0€'), findsWidgets);
      expect(find.text(readAccountsFailedMessage), findsNothing);
    });
  });

  group('G1', () {
    Future<void> open(
      WidgetTester tester,
      Map<HistoryKind, HistoryLine> totals,
    ) => pumpApp(
      tester,
      location: analysisPath,
      now: analysisNow,
      window: const Size(400, 2600),
      history: FakeHistoryRepository(totals: totals),
    );

    testWidgets('has the totals in Personale, never in Comune', (tester) async {
      await open(tester, _totals(analysisNow).totals);
      expect(find.byType(HistoryTotalsCard), findsNothing);
      await tester.tap(find.text('Personale'));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryTotalsCard), findsOneWidget);
      expect(find.text('6.400,00\u00a0€').hitTestable(), findsOneWidget);
      expect(find.byType(PageDots), findsOneWidget);
      await tester.drag(find.byType(SwipePages), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(find.text('3.600,00\u00a0€').hitTestable(), findsOneWidget);
    });

    testWidgets('follows the period chosen at the top', (tester) async {
      // analysisNow is 18 Sep 2027: ten values a month, from 1 June.
      final first = DateTime(2027, 6);
      final line = HistoryLine(
        firstDay: first,
        cents: [for (var day = 0; day < 110; day++) 100000 + day * 100],
      );
      await open(tester, {
        for (final kind in [
          HistoryKind.accounts,
          HistoryKind.investments,
          HistoryKind.netWorth,
        ])
          kind: line,
      });
      await tester.tap(find.text('Personale'));
      await tester.pumpAndSettle();
      Finder shown(String text) => find.textContaining(text).hitTestable();
      // September, up to today: the last value and 18 days of change.
      expect(shown('1.109,00\u00a0€'), findsOneWidget);
      expect(shown('+18,00\u00a0€ nel periodo'), findsOneWidget);
      expect(shown('1° set'), findsOneWidget);

      await tester.drag(find.byType(SwipePages), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(find.text(investmentsTotalTitle).hitTestable(), findsOneWidget);

      // August is another read; the page is still the one of before.
      await tester.tap(find.byTooltip('Periodo precedente'));
      await tester.pumpAndSettle();
      expect(find.text(investmentsTotalTitle).hitTestable(), findsOneWidget);
      expect(shown('1.091,00\u00a0€'), findsOneWidget);
      expect(shown('+31,00\u00a0€ nel periodo'), findsOneWidget);
      expect(shown('31 ago'), findsOneWidget);

      // Before the first day there is nothing.
      for (var month = 0; month < 3; month++) {
        await tester.tap(find.byTooltip('Periodo precedente'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Maggio 2027'), findsOneWidget);
      expect(find.byType(HistoryTotalsCard), findsNothing);
    });

    testWidgets('on the first day has the amount and no line', (tester) async {
      await pumpApp(
        tester,
        location: analysisPath,
        now: DateTime(2027, 9, 1, 12),
        window: const Size(400, 2600),
        history: FakeHistoryRepository(
          totals: {
            HistoryKind.accounts: accountLine(DateTime(2027, 9), cents: 640000),
          },
        ),
      );
      await tester.tap(find.text('Personale'));
      await tester.pumpAndSettle();
      expect(find.text('6.400,00\u00a0€').hitTestable(), findsOneWidget);
      expect(find.byType(TrendChart), findsNothing);
    });

    testWidgets('without investments in the period has only the accounts', (
      tester,
    ) async {
      await open(tester, {
        HistoryKind.accounts: accountLine(analysisNow, cents: 640000),
        HistoryKind.netWorth: accountLine(analysisNow, cents: 640000),
        HistoryKind.investments: HistoryLine(
          firstDay: DateTime(2027, 8, 20),
          // All sold on 30 August.
          cents: [...List.filled(10, 5000), ...List.filled(20, 0)],
        ),
      });
      await tester.tap(find.text('Personale'));
      await tester.pumpAndSettle();
      expect(find.byType(TrendChart), findsOneWidget);
      expect(find.byType(PageDots), findsNothing);
    });

    testWidgets('with less than a week of data has no card', (tester) async {
      await open(tester, {HistoryKind.accounts: _line(List.filled(6, 1000))});
      await tester.tap(find.text('Personale'));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryTotalsCard), findsNothing);
    });
  });

  group('H2', () {
    Future<FakeHistoryRepository> open(WidgetTester tester) async {
      final history = FakeHistoryRepository(
        lines: {'cash': accountLine(_today, cents: 640000, estimatedDays: 60)},
      );
      await pumpApp(
        tester,
        location: accountPath('cash'),
        now: _now,
        window: _tall,
        banks: _banks(),
        history: history,
      );
      return history;
    }

    testWidgets('has the whole line and the note', (tester) async {
      final history = await open(tester);
      expect(find.byType(AccountDetailScreen), findsOneWidget);
      // H1 is under it, with its totals.
      expect(history.reads.where((read) => read != 'totals'), ['account cash']);
      expect(find.text('16 ott 2030'), findsOneWidget);
      expect(
        find.text(
          'Punteggiato: fino al 14 dic 2030 è calcolato dai movimenti.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a finger reads a day, and lets it go', (tester) async {
      await open(tester);
      expect(_touched(tester), isNull);
      final chart = find.byType(TrendChart);
      final gesture = await tester.startGesture(tester.getCenter(chart));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      final read = _touched(tester);
      expect(read, isNotNull);
      await gesture.moveBy(const Offset(600, 0));
      await tester.pump();
      expect(_touched(tester), 119);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_touched(tester), isNull);
    });
  });

  testWidgets('H7 has the value and its cost', (tester) async {
    final history = FakeHistoryRepository(
      lines: {'f1': investmentLine(_today, cents: 210000, costCents: 200000)},
    );
    await pumpApp(
      tester,
      location: investmentPath('f1'),
      now: _now,
      window: _tall,
      banks: _banks(),
      investments: FakeInvestmentsRepository(twoFunds()),
      history: history,
    );
    expect(find.byType(InvestmentDetailScreen), findsOneWidget);
    expect(find.text(valueLabel), findsOneWidget);
    expect(find.text(costLabel), findsOneWidget);
    expect(history.reads.where((read) => read != 'totals'), ['investment f1']);
  });

  testWidgets('C4.1 has the steps inside its card', (tester) async {
    await pumpApp(
      tester,
      location: piggyBankPath('vacanze'),
      now: DateTime(2031, 11, 21, 12),
      window: _tall,
      piggyBanks: FakePiggyBanksRepository(boardBanks()),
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
    expect(
      find.ancestor(of: find.byType(TrendChart), matching: find.byType(Card)),
      findsOneWidget,
    );
    expect(find.text('4 nov'), findsOneWidget);
  });
}
