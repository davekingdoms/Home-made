import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';

/// An invented today of the Analysis: Anna is on 18 September 2027, since
/// the first of January.
final analysisNow = DateTime(2027, 9, 18, 12);
final _start = DateTime(2027);

SummaryMember _member(String id, String name) =>
    SummaryMember(id: id, active: true, name: name, startDate: _start);

final SummaryMember analysisAnna = _member('member-anna', 'Anna');
final SummaryMember analysisBruno = _member('member-bruno', 'Bruno');
final SummaryMember analysisCarla = _member('member-carla', 'Carla');

/// Categories by name, cents and cents over the average.
List<AnalysisCategory> _categories(List<(String, int, int)> rows) => [
  for (final (name, cents, difference) in rows)
    AnalysisCategory(
      id: 'cat-${name.toLowerCase().replaceAll(' ', '-')}',
      name: name,
      cents: cents,
      differenceCents: difference,
    ),
];

/// A spending with the total of [categories], over [months] before it.
AnalysisSpending analysisSpending(
  List<(String, int, int)> categories, {
  int? difference,
  List<int> months = const [],
  int? yearAgoCents,
}) {
  final cents = categories.fold(0, (sum, category) => sum + category.$2);
  final all = [...months, cents];
  return AnalysisSpending(
    cents: cents,
    differenceCents: difference,
    yearAgoCents: yearAgoCents,
    yearDifferenceCents: yearAgoCents == null ? null : cents - yearAgoCents,
    months: [
      for (final (index, cents) in all.indexed)
        (month: DateTime(2027, 9 - all.length + 1 + index), cents: cents),
    ],
    categories: _categories(categories),
  );
}

/// The numbers of September 2027 of the board of G1.
AnalysisNumbers analysisNumbers({
  AnalysisSpending? whole,
  AnalysisSpending? own,
  AnalysisSpending? personal,
  bool partial = false,
  int? leftCents = 125500,
}) => AnalysisNumbers(
  today: DateTime(2027, 9, 18),
  whole:
      whole ??
      analysisSpending(
        const [
          ('Casa', 41200, 0),
          ('Cibo', 38640, 6000),
          ('Trasporti', 14820, -500),
          ('Animali', 9650, 900),
          ('Tempo libero', 6400, 0),
          ('Salute', 3800, 0),
          ('Regali e donazioni', 3500, 0),
          ('Varie', 2190, 0),
        ],
        difference: 8200,
        months: const [168430, 201270],
      ),
  own:
      own ??
      analysisSpending(
        const [
          ('Casa', 20600, 0),
          ('Cibo', 19320, 3000),
          ('Trasporti', 8892, 0),
          ('Animali', 4825, 0),
          ('Tempo libero', 3200, 0),
          ('Salute', 1900, 0),
          ('Regali e donazioni', 1750, 0),
          ('Varie', 1095, 0),
        ],
        difference: 4182,
        months: const [85810, 102135],
      ),
  personal:
      personal ??
      analysisSpending(
        const [
          ('Cibo', 23450, 3400),
          ('Casa', 20600, 0),
          ('Trasporti', 15092, 0),
          ('Persona', 9490, 0),
          ('Salute', 6400, 0),
          ('Tempo libero', 5998, 0),
          ('Animali', 4825, 0),
          ('Varie', 1895, 0),
          ('Regali e donazioni', 1750, 0),
        ],
        difference: 600,
        months: const [139820, 161240],
      ),
  income: AnalysisIncome(
    ownCents: 215000,
    cents: 398000,
    partial: partial,
    members: [
      (
        memberId: analysisAnna.id,
        cents: 215000,
        lines: [
          (
            date: DateTime(2027, 9, 14),
            counterparty: 'Mercatino Prova',
            category: 'Vendite usato',
            cents: 5000,
          ),
          (
            date: DateTime(2027, 9, 10),
            counterparty: 'Azienda Prova',
            category: 'Stipendio',
            cents: 210000,
          ),
        ],
      ),
      (
        memberId: analysisBruno.id,
        cents: 183000,
        lines: [
          (
            date: DateTime(2027, 9, 10),
            counterparty: 'Ditta Esempio',
            category: 'Stipendio',
            cents: 183000,
          ),
        ],
      ),
    ],
  ),
  leftCents: leftCents,
);

OpenInstallments _plan(
  String id,
  String merchant, {
  required DateTime next,
  required int left,
  required int each,
  int paid = 1,
  int count = 3,
  bool shared = true,
  bool isOwner = true,
}) => OpenInstallments(
  planId: id,
  merchant: merchant,
  isOwner: isOwner,
  shared: shared,
  paid: paid,
  count: count,
  leftCents: left,
  ownLeftCents: shared ? left ~/ 2 : left,
  nextDate: next,
  nextCents: each,
  ownNextCents: shared ? each ~/ 2 : each,
);

RecurringExpense analysisRecurring(
  String counterparty,
  DateTime next,
  int cents, {
  bool shared = true,
  int everyMonths = 1,
  bool manual = false,
  List<(DateTime, int)> charges = const [],
}) => RecurringExpense(
  counterparty: counterparty,
  shared: shared,
  cents: cents,
  ownCents: shared ? cents ~/ 2 : cents,
  everyMonths: everyMonths,
  nextDate: next,
  manual: manual,
  charges: [
    for (final (date, cents) in charges)
      (date: date, cents: cents, ownCents: shared ? cents ~/ 2 : cents),
  ],
);

/// Anna and Bruno, with the plans and the recurring expenses of the board.
AnalysisOverview analysisOverview({
  DateTime? today,
  List<SummaryMember>? members,
  int unclassified = 3,
  List<OpenInstallments>? installments,
  List<RecurringExpense>? recurring,
  Map<String, bool> choices = const {},
}) => AnalysisOverview(
  choices: choices,
  today: today ?? DateTime(2027, 9, 18),
  memberId: analysisAnna.id,
  members: members ?? [analysisAnna, analysisBruno],
  installments:
      installments ??
      [
        _plan(
          'plan-elettro',
          'Elettro Prova',
          next: DateTime(2027, 10, 2),
          left: 22000,
          each: 11000,
          isOwner: false,
        ),
        _plan(
          'plan-arredi',
          'Arredi Esempio',
          next: DateTime(2027, 10, 5),
          left: 63000,
          each: 9000,
          paid: 3,
          count: 10,
        ),
        _plan(
          'plan-telefono',
          'Telefonia Prova',
          next: DateTime(2027, 10, 12),
          left: 28000,
          each: 3500,
          paid: 4,
          count: 12,
          shared: false,
        ),
      ],
  recurring:
      recurring ??
      [
        analysisRecurring(
          'Palestra Prova',
          DateTime(2027, 10),
          3900,
          shared: false,
        ),
        analysisRecurring(
          'Luce Esempio',
          DateTime(2027, 10, 3),
          7840,
          everyMonths: 2,
          charges: [
            (DateTime(2027, 8, 3), 7840),
            (DateTime(2027, 6, 3), 7410),
            (DateTime(2027, 4, 4), 8260),
          ],
        ),
        analysisRecurring('Fibra Prova', DateTime(2027, 10, 5), 2990),
      ],
  unclassified: unclassified,
);

/// The Analysis in memory: every period answers [numbers], or the ones of
/// [byPeriod] under "2027-09-01_2027-09-30".
class FakeAnalysisRepository implements AnalysisRepository {
  new({AnalysisOverview? overview, AnalysisNumbers? numbers})
    : overview = overview ?? analysisOverview(),
      numbers = numbers ?? analysisNumbers();

  AnalysisOverview overview;
  AnalysisNumbers numbers;
  final byPeriod = <String, AnalysisNumbers>{};

  /// When set, every read throws it.
  Exception? error;

  /// When set, [setRecurring] throws it.
  Exception? writeError;

  /// The periods asked, in order.
  final reads = <String>[];

  /// The calls of [setRecurring], in order.
  final choices = <(String, bool?)>[];

  @override
  Future<AnalysisOverview> readOverview(DateTime now) async {
    if (error case final error?) throw error;
    return overview;
  }

  @override
  Future<AnalysisNumbers> readNumbers(
    DateTime from,
    DateTime to,
    DateTime now,
  ) async {
    String day(DateTime date) => date.toIso8601String().substring(0, 10);
    final key = '${day(from)}_${day(to)}';
    reads.add(key);
    if (error case final error?) throw error;
    return byPeriod[key] ?? numbers;
  }

  @override
  Future<void> setRecurring(
    String counterparty, {
    required bool? recurring,
  }) async {
    if (writeError case final error?) throw error;
    choices.add((counterparty, recurring));
    final key = counterpartyKey(counterparty);
    overview = analysisOverview(
      members: overview.members,
      unclassified: overview.unclassified,
      installments: overview.installments,
      recurring: [
        for (final one in overview.recurring)
          if (recurring != false || counterpartyKey(one.counterparty) != key)
            one,
      ],
      choices: {
        for (final MapEntry(key: shop, :value) in overview.choices.entries)
          if (shop != key) shop: value,
        key: ?recurring,
      },
    );
  }
}
