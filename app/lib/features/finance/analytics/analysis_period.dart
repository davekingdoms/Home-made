import 'package:flutter/foundation.dart';
import 'package:homemade/features/household/household_dates.dart';

/// The kinds of period of the sheet "Periodo" (`docs/spec/analisi.md`,
/// G1.1).
enum AnalysisPeriodKind {
  month('Mese'),
  quarter('Trimestre'),
  year('Anno'),
  range('Dal … al …');

  new(this.label);

  final String label;
}

/// Months of a quarter.
const _quarter = 3;

/// The period of the Analysis: whole months, or the days chosen. It may end
/// after today, when it is still going on.
@immutable
class AnalysisPeriod {
  const new _(this.kind, this.from, this.to);

  factory month(DateTime day) => AnalysisPeriod._(
    AnalysisPeriodKind.month,
    DateTime(day.year, day.month),
    DateTime(day.year, day.month + 1, 0),
  );

  /// The quarter of [day]: January – March, and so on.
  factory quarter(DateTime day) {
    final first = (day.month - 1) ~/ _quarter * _quarter + 1;
    return AnalysisPeriod._(
      AnalysisPeriodKind.quarter,
      DateTime(day.year, first),
      DateTime(day.year, first + _quarter, 0),
    );
  }

  factory year(DateTime day) => AnalysisPeriod._(
    AnalysisPeriodKind.year,
    DateTime(day.year),
    DateTime(day.year, 12, 31),
  );

  factory range(DateTime from, DateTime to) =>
      AnalysisPeriod._(AnalysisPeriodKind.range, dateOnly(from), dateOnly(to));

  /// The period of the kind that fits the days from [from] to [to].
  factory of(DateTime from, DateTime to) {
    for (final period in [
      AnalysisPeriod.month(from),
      AnalysisPeriod.quarter(from),
      AnalysisPeriod.year(from),
    ]) {
      if (isSameDay(period.from, from) && isSameDay(period.to, to)) {
        return period;
      }
    }
    return AnalysisPeriod.range(from, to);
  }

  /// The first day of a month as in the links of the notifications,
  /// "2027-09"; null when it is not one.
  static DateTime? monthOf(String? text) =>
      text != null && RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(text)
      ? DateTime.parse('$text-01')
      : null;

  final AnalysisPeriodKind kind;

  /// First and last day, both included.
  final DateTime from;
  final DateTime to;

  /// Of the numbers saved: the days alone, whatever the kind.
  String get key => '${isoDate(from)}_${isoDate(to)}';

  /// Whether the period is still going on at [today].
  bool ongoing(DateTime today) => to.isAfter(today) && !from.isAfter(today);

  /// Days of the period, both ends included; not a difference of times,
  /// which the change of the hour would cut.
  int get _days =>
      DateTime.utc(
        to.year,
        to.month,
        to.day,
      ).difference(DateTime.utc(from.year, from.month, from.day)).inDays +
      1;

  /// The period of the same length before (-1) or after (1).
  AnalysisPeriod shift(int step) => switch (kind) {
    AnalysisPeriodKind.month => AnalysisPeriod.month(
      DateTime(from.year, from.month + step),
    ),
    AnalysisPeriodKind.quarter => AnalysisPeriod.quarter(
      DateTime(from.year, from.month + step * _quarter),
    ),
    AnalysisPeriodKind.year => AnalysisPeriod.year(DateTime(from.year + step)),
    AnalysisPeriodKind.range => AnalysisPeriod.range(
      DateTime(from.year, from.month, from.day + step * _days),
      DateTime(to.year, to.month, to.day + step * _days),
    ),
  };

  /// The period before; null when all of it is before [start], the start
  /// date of the member.
  AnalysisPeriod? before(DateTime start) {
    final previous = shift(-1);
    return previous.to.isBefore(start) ? null : previous;
  }

  /// The period after; null when it is in the future at [today].
  AnalysisPeriod? after(DateTime today) {
    final next = shift(1);
    final last = kind == AnalysisPeriodKind.range ? next.to : next.from;
    return last.isAfter(today) ? null : next;
  }

  /// The same period a year before; the end of a month stays the end.
  AnalysisPeriod get yearBefore => switch (kind) {
    AnalysisPeriodKind.month => AnalysisPeriod.month(
      DateTime(from.year - 1, from.month),
    ),
    AnalysisPeriodKind.quarter => AnalysisPeriod.quarter(
      DateTime(from.year - 1, from.month),
    ),
    AnalysisPeriodKind.year => AnalysisPeriod.year(DateTime(from.year - 1)),
    AnalysisPeriodKind.range => AnalysisPeriod.range(
      _yearBefore(from),
      _yearBefore(to),
    ),
  };

  static DateTime _yearBefore(DateTime day) {
    final last = DateTime(day.year - 1, day.month + 1, 0).day;
    return DateTime(day.year - 1, day.month, day.day > last ? last : day.day);
  }

  /// "Settembre 2027", "Luglio – settembre 2027", "2027", "5 ago – 18 set
  /// 2027".
  String get label {
    final text = _text;
    return '${text[0].toUpperCase()}${text.substring(1)}';
  }

  /// [label] inside a sentence: "settembre 2027".
  String get inText => _text;

  String get _text => switch (kind) {
    AnalysisPeriodKind.month => '${italianMonth(from)} ${from.year}',
    AnalysisPeriodKind.quarter =>
      '${italianMonth(from)} – ${italianMonth(to)} ${from.year}',
    AnalysisPeriodKind.year => '${from.year}',
    AnalysisPeriodKind.range => daysLabel(from, to),
  };

  /// What the period is of: "di settembre", "di luglio – settembre", "del
  /// 2027", "dal 5 ago al 18 set".
  String get ofText => switch (kind) {
    AnalysisPeriodKind.month => 'di ${italianMonth(from)}',
    AnalysisPeriodKind.quarter =>
      'di ${italianMonth(from)} – ${italianMonth(to)}',
    AnalysisPeriodKind.year => 'del ${from.year}',
    AnalysisPeriodKind.range =>
      '${fromDay(from.day)} ${shortMonth(from)} '
          '${toDay(to.day)} ${shortMonth(to)}',
  };

  @override
  bool operator ==(Object other) =>
      other is AnalysisPeriod &&
      other.kind == kind &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(kind, from, to);
}

/// The days from [from] to [to]: "12–15 ago 2027", "3 mag – 20 lug 2027",
/// "20 dic 2026 – 8 gen 2027", "12 ago 2027"; [long] with the whole names of
/// the months.
String daysLabel(DateTime from, DateTime to, {bool long = false}) {
  String day(DateTime date) =>
      '${_dayNumber(date)} ${long ? italianMonth(date) : shortMonth(date)}';
  final end = '${day(to)} ${to.year}';
  if (isSameDay(from, to)) return end;
  if (from.year != to.year) return '${day(from)} ${from.year} – $end';
  return from.month == to.month
      ? '${_dayNumber(from)}–$end'
      : '${day(from)} – $end';
}

String _dayNumber(DateTime date) => date.day == 1 ? '1°' : '${date.day}';

/// "set": the month in three letters.
String shortMonth(DateTime date) => italianMonth(date).substring(0, 3);

/// Whether Italian elides the article before [day]: "l'8", "l'11".
bool _elides(int day) => day == 8 || day == 11;

String _ordinal(int day) => day == 1 ? '1°' : '$day';

/// "al 18", "all'8", "al 1°".
String toDay(int day) => _elides(day) ? "all'$day" : 'al ${_ordinal(day)}';

/// "dal 5", "dall'8", "dal 1°".
String fromDay(int day) => 'd${toDay(day)}';

/// "fino al 18", "fino all'8".
String upToDay(int day) => 'fino ${toDay(day)}';
