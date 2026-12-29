import 'package:flutter/foundation.dart';
import 'package:homemade/features/household/household_dates.dart';

/// What a line is about (`docs/spec/grafici.md`, section 1).
enum HistoryKind {
  /// The three totals of H1, with the names of `my_wealth_history()`.
  accounts('accounts'),
  investments('investments'),
  netWorth('net_worth'),

  /// One account (H2), investment (H7) or piggy bank (C4.1), with its id.
  account(null),
  investment(null),
  piggyBank(null);

  new(this.total);

  /// Null for the lines of one thing.
  final String? total;
}

/// A line: its kind and, for the ones of one thing, its id.
typedef HistoryKey = ({HistoryKind kind, String? id});

/// How much of the lines the charts show, the same for all of them.
enum HistoryPeriod {
  month('1 mese', 'in 1 mese', 1),
  quarter('3 mesi', 'in 3 mesi', 3),
  year('1 anno', 'in 1 anno', 12),
  all('Tutto', null, null);

  new(this.label, this.changeText, this.months);

  /// On its button.
  final String label;

  /// After the change: "+120,00 € in 3 mesi"; null for the whole line,
  /// which says from which day.
  final String? changeText;
  final int? months;
}

/// A line of `docs/spec/schema.md` ("Grafici di andamento"): one value for
/// each day from [firstDay], the last one is the number on the screen.
@immutable
class HistoryLine {
  const new({
    required this.firstDay,
    required this.cents,
    this.costCents,
    this.changeCents,
    this.estimatedUntil,
  });

  factory fromJson(Map<String, Object?> json) {
    List<int>? values(String key) => switch (json[key]) {
      final List<Object?> list => [for (final value in list) value! as int],
      _ => null,
    };
    DateTime? day(String key) => switch (json[key]) {
      final String text => dateOnly(DateTime.parse(text)),
      _ => null,
    };
    return HistoryLine(
      firstDay: day('first_day')!,
      cents: values('cents')!,
      costCents: values('cost_cents'),
      changeCents: values('change_cents'),
      estimatedUntil: day('estimated_until'),
    );
  }

  /// Days a line needs to be worth a chart.
  static const minDays = 7;

  final DateTime firstDay;
  final List<int> cents;

  /// The second line of the investments.
  final List<int>? costCents;

  /// What the change of a period comes from; null: [cents].
  final List<int>? changeCents;

  /// Last day with a part computed from the movements.
  final DateTime? estimatedUntil;

  bool get enough => cents.length >= minDays;

  /// The part of the line of [period], which ends on the last day.
  HistorySlice slice(HistoryPeriod period) {
    final last = cents.length - 1;
    var start = 0;
    var whole = true;
    if (period.months case final months?) {
      final wanted = _index(_monthsBefore(_day(last), months));
      whole = wanted < 0;
      start = wanted.clamp(0, last);
    }
    final change = changeCents ?? cents;
    final estimated = estimatedUntil;
    return HistorySlice(
      firstDay: _day(start),
      cents: cents.sublist(start),
      costCents: costCents?.sublist(start),
      changeCents: change[last] - change[start],
      estimated: estimated == null
          ? 0
          : (_index(estimated) - start + 1).clamp(0, last - start + 1),
      whole: whole,
    );
  }

  // By day of the calendar: some days do not have 24 hours.
  DateTime _day(int index) =>
      DateTime(firstDay.year, firstDay.month, firstDay.day + index);

  int _index(DateTime day) => DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(firstDay.year, firstDay.month, firstDay.day))
      .inDays;

  /// The same day [months] before, or the last one of a shorter month.
  static DateTime _monthsBefore(DateTime day, int months) {
    final lastDay = DateTime(day.year, day.month - months + 1, 0);
    return day.day > lastDay.day
        ? lastDay
        : DateTime(lastDay.year, lastDay.month, day.day);
  }
}

/// The part of a [HistoryLine] on the screen.
@immutable
class HistorySlice {
  const new({
    required this.firstDay,
    required this.cents,
    required this.costCents,
    required this.changeCents,
    required this.estimated,
    required this.whole,
  });

  final DateTime firstDay;
  final List<int> cents;
  final List<int>? costCents;

  /// The change in the period.
  final int changeCents;

  /// How many days at the start are computed from the movements.
  final int estimated;

  /// The line is shorter than the period: everything there is.
  final bool whole;

  DateTime dayAt(int index) =>
      DateTime(firstDay.year, firstDay.month, firstDay.day + index);
}
