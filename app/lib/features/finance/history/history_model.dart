import 'dart:math' as math;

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

  /// What the change comes from; null: [cents].
  final List<int>? changeCents;

  /// Last day with a part computed from the movements.
  final DateTime? estimatedUntil;

  bool get enough => cents.length >= minDays;

  /// The whole line: the accounts, the investments and the piggy banks.
  HistorySlice get all => _cut(0, cents.length - 1, whole: true);

  /// The days from [from] to [to], as far as the line goes: the period of
  /// the Analysis, which may end after today. Null when it has none of them.
  HistorySlice? within(DateTime from, DateTime to) {
    final last = cents.length - 1;
    final start = _index(from);
    final end = _index(to);
    if (end < 0 || start > last || start > end) return null;
    return _cut(math.max(start, 0), math.min(end, last), whole: start <= 0);
  }

  HistorySlice _cut(int start, int end, {required bool whole}) {
    final change = changeCents ?? cents;
    final estimated = estimatedUntil;
    return HistorySlice(
      firstDay: _day(start),
      cents: cents.sublist(start, end + 1),
      costCents: costCents?.sublist(start, end + 1),
      // What moved on the first day counts: from the day before.
      changeCents: change[end] - change[math.max(start - 1, 0)],
      estimated: estimated == null
          ? 0
          : (_index(estimated) - start + 1).clamp(0, end - start + 1),
      whole: whole,
    );
  }

  // By day of the calendar: some days do not have 24 hours.
  DateTime _day(int index) =>
      DateTime(firstDay.year, firstDay.month, firstDay.day + index);

  int _index(DateTime day) => DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(firstDay.year, firstDay.month, firstDay.day))
      .inDays;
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

  /// The change in these days.
  final int changeCents;

  /// How many days at the start are computed from the movements.
  final int estimated;

  /// It starts with the line: nothing is known before [firstDay].
  final bool whole;

  DateTime get lastDay => dayAt(cents.length - 1);

  DateTime dayAt(int index) =>
      DateTime(firstDay.year, firstDay.month, firstDay.day + index);
}
