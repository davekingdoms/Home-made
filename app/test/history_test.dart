import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/swipe_pages.dart';
import 'package:homemade/design/trend_chart.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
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
import 'helpers/fakes.dart';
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

FakeHistoryRepository _totals() => FakeHistoryRepository(
  totals: {
    HistoryKind.accounts: accountLine(_today, cents: 640000),
    HistoryKind.investments: investmentLine(
      _today,
      cents: 360000,
      costCents: 353000,
    ),
    HistoryKind.netWorth: accountLine(_today, cents: 1000000),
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

    test('is cut to the same day of the months before', () {
      // 400 days up to 12 Feb 2031.
      final line = _line([for (var day = 0; day < 400; day++) day]);
      DateTime first(HistoryPeriod period) => line.slice(period).firstDay;
      expect(first(HistoryPeriod.month), DateTime(2031, 1, 12));
      expect(first(HistoryPeriod.quarter), DateTime(2030, 11, 12));
      expect(first(HistoryPeriod.year), DateTime(2030, 2, 12));
      expect(first(HistoryPeriod.all), line.firstDay);

      final month = line.slice(HistoryPeriod.month);
      expect(month.cents, hasLength(32));
      expect(month.changeCents, 31);
      expect(month.dayAt(31), _today);
      expect(month.whole, isFalse);
    });

    test('ends on the last day of a shorter month', () {
      final line = HistoryLine(
        firstDay: DateTime(2031),
        cents: List.filled(90, 0),
      );
      // The last day is 31 Mar.
      expect(line.slice(HistoryPeriod.month).firstDay, DateTime(2031, 2, 28));
    });

    test('shorter than the period is all there', () {
      final slice = _line([
        100,
        300,
        250,
      ], estimatedUntil: DateTime(2031, 2, 10)).slice(HistoryPeriod.month);
      expect(slice.cents, [100, 300, 250]);
      expect(slice.whole, isTrue);
      expect(slice.estimated, 1);
      expect(
        changePeriodText(slice, HistoryPeriod.month, _today),
        'dal 10 feb',
      );
    });

    test('the estimated days before the period do not count', () {
      final line = _line(
        List.filled(100, 5),
        estimatedUntil: DateTime(2030, 11, 20),
      );
      expect(line.slice(HistoryPeriod.month).estimated, 0);
      expect(line.slice(HistoryPeriod.quarter).estimated, 9);
    });

    test('the change can come from other values', () {
      final line = HistoryLine(
        firstDay: _today,
        cents: const [100, 700],
        changeCents: const [0, 20],
      );
      expect(line.slice(HistoryPeriod.all).changeCents, 20);
    });

    test('is read by the screen reader', () {
      expect(
        historySemantics(
          _line([10000, 8000, 15000, 12000]).slice(HistoryPeriod.all),
          HistoryPeriod.all,
          _today,
        ),
        'Andamento, dal 9 feb; da 100,00\u00a0€ il 9 feb a 120,00\u00a0€ '
        'oggi; minimo 80,00\u00a0€ il 10 feb; massimo 150,00\u00a0€ '
        "l'11 feb",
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
      expect(change('in 3 mesi'), findsOneWidget);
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
      await open(tester, _totals().totals);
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

    testWidgets('without investments left has only the accounts', (
      tester,
    ) async {
      await open(tester, {
        ..._totals().totals,
        HistoryKind.investments: _line([...List.filled(20, 5000), 0]),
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
    Future<(FakeHistoryRepository, MemoryLocalStore)> open(
      WidgetTester tester,
    ) async {
      final history = FakeHistoryRepository(
        lines: {'cash': accountLine(_today, cents: 640000, estimatedDays: 60)},
      );
      final store = MemoryLocalStore();
      await pumpApp(
        tester,
        location: accountPath('cash'),
        now: _now,
        window: _tall,
        banks: _banks(),
        history: history,
        store: store,
      );
      return (history, store);
    }

    testWidgets('has the chart, the note, and keeps the period', (
      tester,
    ) async {
      final (history, store) = await open(tester);
      expect(find.byType(AccountDetailScreen), findsOneWidget);
      // H1 is under it, with its totals.
      expect(history.reads.where((read) => read != 'totals'), ['account cash']);
      expect(find.text('12 nov 2030'), findsOneWidget);
      expect(
        find.text(
          'Punteggiato: fino al 14 dic 2030 è calcolato dai movimenti.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('1 mese'));
      await tester.pumpAndSettle();
      expect(find.text('12 gen'), findsOneWidget);
      expect(find.textContaining('Punteggiato'), findsNothing);
      expect(store.values[HistoryController.periodKey], 'month');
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
      // 12 Nov – 12 Feb: 93 days.
      expect(_touched(tester), 92);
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
