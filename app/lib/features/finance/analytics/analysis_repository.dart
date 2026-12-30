import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'analysis_repository.g.dart';

DateTime _day(Object? value) => dateOnly(DateTime.parse(value! as String));

List<T> _list<T>(Object? rows, T Function(Map<String, Object?> json) read) => [
  for (final row in rows! as List<Object?>) read(row! as Map<String, Object?>),
];

/// The spending of a macro category.
@immutable
class AnalysisCategory {
  const new({
    required this.id,
    required this.name,
    required this.cents,
    this.differenceCents,
  });

  factory fromJson(Map<String, Object?> json) => AnalysisCategory(
    id: json['id'] as String?,
    name: json['name'] as String?,
    cents: json['cents']! as int,
    differenceCents: json['difference_cents'] as int?,
  );

  /// The macro category; null for the expenses without a category.
  final String? id;
  final String? name;
  final int cents;

  /// Over (positive) or under its average; null without months before.
  final int? differenceCents;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'cents': cents,
    'difference_cents': differenceCents,
  };
}

/// What was spent in a period, in one of the three ways the Analysis adds
/// it up (`my_analysis`, `docs/spec/schema.md`, section 10). EUR cents.
@immutable
class AnalysisSpending {
  const new({
    required this.cents,
    required this.months,
    required this.categories,
    this.differenceCents,
    this.yearAgoCents,
    this.yearDifferenceCents,
  });

  factory fromJson(Map<String, Object?> json) => AnalysisSpending(
    cents: json['cents']! as int,
    differenceCents: json['difference_cents'] as int?,
    yearAgoCents: json['year_ago_cents'] as int?,
    yearDifferenceCents: json['year_difference_cents'] as int?,
    months: _list(
      json['months'],
      (month) => (month: _day(month['month']), cents: month['cents']! as int),
    ),
    categories: _list(json['categories'], AnalysisCategory.fromJson),
  );

  final int cents;

  /// Over (positive) or under the average of the months before; null when
  /// the period is not a month, or there is none.
  final int? differenceCents;

  /// The same period a year before; null before the start date.
  final int? yearAgoCents;
  final int? yearDifferenceCents;

  /// The months so far of the quarter the period ends in, from the first.
  final List<({DateTime month, int cents})> months;

  /// By amount, the largest first.
  final List<AnalysisCategory> categories;

  Map<String, Object?> toJson() => {
    'cents': cents,
    'difference_cents': differenceCents,
    'year_ago_cents': yearAgoCents,
    'year_difference_cents': yearDifferenceCents,
    'months': [
      for (final (:month, :cents) in months)
        {'month': isoDate(month), 'cents': cents},
    ],
    'categories': [for (final one in categories) one.toJson()],
  };
}

/// An income in the sheet of "Totale della casa".
typedef IncomeLine = ({
  DateTime date,
  String? counterparty,
  String? category,
  int cents,
});

/// The income of a member in the period, the most recent line first.
typedef MemberIncome = ({String memberId, int cents, List<IncomeLine> lines});

/// The income of the household the own member can see (G1.6).
@immutable
class AnalysisIncome {
  const new({
    required this.ownCents,
    required this.cents,
    this.partial = false,
    this.members = const [],
  });

  factory fromJson(Map<String, Object?> json) => AnalysisIncome(
    ownCents: json['own_cents']! as int,
    cents: json['cents']! as int,
    partial: json['partial']! as bool,
    members: _list(
      json['members'],
      (member) => (
        memberId: member['member_id']! as String,
        cents: member['cents']! as int,
        lines: _list(
          member['lines'],
          (line) => (
            date: _day(line['date']),
            counterparty: line['counterparty'] as String?,
            category: line['category'] as String?,
            cents: line['cents']! as int,
          ),
        ),
      ),
    ),
  );

  final int ownCents;
  final int cents;

  /// Whether another member does not show theirs.
  final bool partial;

  /// The own member first.
  final List<MemberIncome> members;

  Map<String, Object?> toJson() => {
    'own_cents': ownCents,
    'cents': cents,
    'partial': partial,
    'members': [
      for (final member in members)
        {
          'member_id': member.memberId,
          'cents': member.cents,
          'lines': [
            for (final line in member.lines)
              {
                'date': isoDate(line.date),
                'counterparty': line.counterparty,
                'category': line.category,
                'cents': line.cents,
              },
          ],
        },
    ],
  };
}

/// The numbers of a period (`my_analysis`).
@immutable
class AnalysisNumbers {
  const new({
    required this.today,
    required this.whole,
    required this.own,
    required this.personal,
    required this.income,
    this.leftCents,
  });

  factory fromJson(Map<String, Object?> json) {
    AnalysisSpending spending(String key) =>
        AnalysisSpending.fromJson(json[key]! as Map<String, Object?>);
    return AnalysisNumbers(
      today: _day(json['today']),
      whole: spending('whole'),
      own: spending('own'),
      personal: spending('personal'),
      income: AnalysisIncome.fromJson(json['income']! as Map<String, Object?>),
      leftCents: json['left_cents'] as int?,
    );
  }

  /// Local date of the device when they were read.
  final DateTime today;

  /// "Comune", the whole amounts.
  final AnalysisSpending whole;

  /// "Comune", the own share.
  final AnalysisSpending own;

  /// "Personale": the own share of everything.
  final AnalysisSpending personal;

  final AnalysisIncome income;

  /// "Ti resta"; null until an own income arrives.
  final int? leftCents;

  Map<String, Object?> toJson() => {
    'today': isoDate(today),
    'whole': whole.toJson(),
    'own': own.toJson(),
    'personal': personal.toJson(),
    'income': income.toJson(),
    'left_cents': leftCents,
  };
}

/// An instalment plan still to pay (`my_open_installments`).
@immutable
class OpenInstallments {
  const new({
    required this.planId,
    required this.merchant,
    required this.isOwner,
    required this.shared,
    required this.paid,
    required this.count,
    required this.leftCents,
    required this.ownLeftCents,
    required this.nextDate,
    required this.nextCents,
    required this.ownNextCents,
  });

  factory fromJson(Map<String, Object?> json) => OpenInstallments(
    planId: json['plan_id']! as String,
    merchant: json['merchant'] as String?,
    isOwner: json['is_owner']! as bool,
    shared: json['shared']! as bool,
    paid: json['paid']! as int,
    count: json['installments_count']! as int,
    leftCents: json['left_cents']! as int,
    ownLeftCents: json['own_left_cents']! as int,
    nextDate: _day(json['next_date']),
    nextCents: json['next_cents']! as int,
    ownNextCents: json['own_next_cents']! as int,
  );

  final String planId;
  final String? merchant;

  /// Whether E6 opens: only for the owner.
  final bool isOwner;
  final bool shared;
  final int paid;
  final int count;
  final int leftCents;
  final int ownLeftCents;
  final DateTime nextDate;
  final int nextCents;
  final int ownNextCents;

  Map<String, Object?> toJson() => {
    'plan_id': planId,
    'merchant': merchant,
    'is_owner': isOwner,
    'shared': shared,
    'paid': paid,
    'installments_count': count,
    'left_cents': leftCents,
    'own_left_cents': ownLeftCents,
    'next_date': isoDate(nextDate),
    'next_cents': nextCents,
    'own_next_cents': ownNextCents,
  };
}

/// A charge of a recurring expense.
typedef RecurringCharge = ({DateTime date, int cents, int ownCents});

/// A recurring expense (`my_recurring`).
@immutable
class RecurringExpense {
  const new({
    required this.counterparty,
    required this.shared,
    required this.cents,
    required this.ownCents,
    required this.everyMonths,
    required this.nextDate,
    required this.manual,
    required this.charges,
  });

  factory fromJson(Map<String, Object?> json) => RecurringExpense(
    counterparty: json['counterparty']! as String,
    shared: json['shared']! as bool,
    cents: json['cents']! as int,
    ownCents: json['own_cents']! as int,
    everyMonths: json['every_months']! as int,
    nextDate: _day(json['next_date']),
    manual: json['manual']! as bool,
    charges: _list(
      json['charges'],
      (charge) => (
        date: _day(charge['date']),
        cents: charge['cents']! as int,
        ownCents: charge['own_cents']! as int,
      ),
    ),
  );

  final String counterparty;
  final bool shared;

  /// The typical amount.
  final int cents;
  final int ownCents;

  /// 1, 2, 3 or 12.
  final int everyMonths;
  final DateTime nextDate;

  /// Whether the member marked it by hand.
  final bool manual;

  /// The last ones, the most recent first.
  final List<RecurringCharge> charges;

  Map<String, Object?> toJson() => {
    'counterparty': counterparty,
    'shared': shared,
    'cents': cents,
    'own_cents': ownCents,
    'every_months': everyMonths,
    'next_date': isoDate(nextDate),
    'manual': manual,
    'charges': [
      for (final (:date, :cents, :ownCents) in charges)
        {'date': isoDate(date), 'cents': cents, 'own_cents': ownCents},
    ],
  };
}

/// How the server compares two counterparties (`counterparty_key`): whatever
/// the capitals and the double spaces are.
String counterpartyKey(String counterparty) =>
    counterparty.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// What the Analysis shows whatever the period is.
@immutable
class AnalysisOverview {
  const new({
    required this.today,
    required this.memberId,
    required this.members,
    required this.installments,
    required this.recurring,
    required this.choices,
    required this.unclassified,
  });

  factory fromJson(Map<String, Object?> json) => AnalysisOverview(
    today: _day(json['today']),
    memberId: json['member_id']! as String,
    members: _list(json['members'], SummaryMember.fromJson),
    installments: _list(json['installments'], OpenInstallments.fromJson),
    recurring: _list(json['recurring'], RecurringExpense.fromJson),
    choices: (json['choices']! as Map<String, Object?>).cast<String, bool>(),
    unclassified: json['unclassified']! as int,
  );

  /// Local date of the device the numbers are of.
  final DateTime today;

  /// The own member.
  final String memberId;

  /// Every member of the household, the ones who left too.
  final List<SummaryMember> members;

  final List<OpenInstallments> installments;
  final List<RecurringExpense> recurring;

  /// What the member said of the shops, by [counterpartyKey].
  final Map<String, bool> choices;

  /// Items to classify.
  final int unclassified;

  int get activeMembers => members.where((member) => member.active).length;

  /// Whether the own member is alone: everything is "Personale".
  bool get alone => activeMembers < 2;

  /// The own start date.
  DateTime get startDate =>
      members.firstWhere((member) => member.id == memberId).startDate!;

  /// Whether [counterparty] is recurring: by hand, or found by the rule.
  bool isRecurring(String counterparty) {
    final key = counterpartyKey(counterparty);
    return choices[key] ??
        recurring.any((one) => counterpartyKey(one.counterparty) == key);
  }

  Map<String, Object?> toJson() => {
    'today': isoDate(today),
    'member_id': memberId,
    'members': [for (final member in members) member.toJson()],
    'installments': [for (final plan in installments) plan.toJson()],
    'recurring': [for (final one in recurring) one.toJson()],
    'choices': choices,
    'unclassified': unclassified,
  };
}

/// The numbers of the Analysis on Supabase (`docs/spec/schema.md`, section
/// 10). Every method throws when Supabase cannot be reached or answers with
/// an error.
abstract interface class AnalysisRepository {
  /// Members, instalments, recurring expenses and items to classify at
  /// [now], the time of the device.
  Future<AnalysisOverview> readOverview(DateTime now);

  /// The numbers of the days from [from] to [to] at [now].
  Future<AnalysisNumbers> readNumbers(DateTime from, DateTime to, DateTime now);

  /// What the member says of [counterparty]: recurring or not; null goes
  /// back to the automatic rule.
  Future<void> setRecurring(String counterparty, {required bool? recurring});
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
AnalysisRepository analysisRepository(Ref ref) => throw StateError(
  'analysisRepositoryProvider must be overridden at startup',
);
