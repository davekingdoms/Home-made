import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet_care.dart';

/// Most times of a day with a dose.
const maxDoseTimes = 4;

/// A medicine given every day.
const everyDay = PetRepeat(1, PetRepeatUnit.day);

/// Most [PetRepeat.every] of a medicine: about a year.
int maxMedicineEvery(PetRepeatUnit unit) => switch (unit) {
  PetRepeatUnit.day => 365,
  PetRepeatUnit.week => 52,
  PetRepeatUnit.month => 12,
  PetRepeatUnit.year => 1,
};

/// A medicine of an animal (`pet_medicines`). Which days it is given the
/// database decides.
@immutable
class PetMedicine {
  const new({
    required this.id,
    required this.petId,
    required this.name,
    required this.times,
    required this.start,
    this.dose,
    this.conditionId,
    this.repeat = everyDay,
    this.end,
    this.fromMonth,
    this.toMonth,
    this.suspended = false,
    this.notify = true,
    this.note,
    this.version,
  });

  final String id;
  final String petId;
  final String? conditionId;
  final String name;

  /// As it is written: "5 ml", "1 compressa".
  final String? dose;

  /// "08:00", in order; more than one only [everyDay].
  final List<String> times;
  final PetRepeat repeat;

  /// The first day: the repetition counts from it.
  final DateTime start;

  /// The last day; null without one.
  final DateTime? end;

  /// Only from this month to [toMonth], every year; both or neither.
  final int? fromMonth;
  final int? toMonth;
  final bool suspended;

  /// Whether the members are told at the time of a dose.
  final bool notify;
  final String? note;

  /// Null for one not saved yet.
  final int? version;

  /// Whether its last day is before [today].
  bool isOver(DateTime today) => end?.isBefore(today) ?? false;
}

/// A dose of a medicine, to give or given (`my_pet_doses`).
@immutable
class PetDose {
  const new({
    required this.medicineId,
    required this.date,
    required this.time,
    this.id,
    this.givenAt,
    this.givenBy,
  });

  final String medicineId;
  final DateTime date;

  /// "08:00".
  final String time;

  /// The id of the one given; null when nobody gave it.
  final String? id;
  final DateTime? givenAt;

  /// Who gave it; null also when they left.
  final String? givenBy;

  bool get given => id != null;

  /// Whether its time has come at [now].
  bool isDue(DateTime now) => !DateTime(
    date.year,
    date.month,
    date.day,
    int.parse(time.substring(0, 2)),
    int.parse(time.substring(3, 5)),
  ).isAfter(now);
}

/// "alle 08:00", "alle 08:00 e alle 20:00".
String timesText(List<String> times) {
  final each = [for (final time in times) 'alle $time'];
  return each.length == 1
      ? each.single
      : '${each.take(each.length - 1).join(', ')} e ${each.last}';
}

/// When [medicine] is given in a day of doses: "alle 08:00 e alle 20:00",
/// "ogni mese alle 08:00".
String medicineWhenText(PetMedicine medicine) => medicine.repeat == everyDay
    ? timesText(medicine.times)
    : '${medicine.repeat.label} ${timesText(medicine.times)}';

/// The details of [medicine] in a list: "5 ml · alle 08:00 e alle 20:00".
String medicineText(PetMedicine medicine) =>
    [?medicine.dose, medicineWhenText(medicine)].join(' · ');

/// "al 10 gen", "all'8 gen".
String untilDayText(String day) =>
    day.startsWith('8 ') || day.startsWith('11 ') ? "all'$day" : 'al $day';

/// "da aprile a ottobre", "da ottobre ad aprile".
String seasonText(int fromMonth, int toMonth, {String between = ' '}) {
  final from = italianMonth(DateTime(2000, fromMonth));
  final to = italianMonth(DateTime(2000, toMonth));
  return 'da $from$between${to.startsWith('a') ? 'ad' : 'a'} $to';
}

/// What a list says on the right of [medicine], in two lines at most:
/// "sospesa", "finita", "dal 3 gen", "fino al 10 gen", "da aprile a
/// ottobre", or its next day when it is not every day.
String? medicinePeriodText(
  PetMedicine medicine,
  DateTime today, {
  DateTime? next,
}) {
  String day(DateTime date) =>
      date.year == today.year || !needsYear(date, today)
      ? dayMonth(date)
      : dayMonthYear(date);
  if (medicine.isOver(today)) return 'finita';
  if (medicine.suspended) return 'sospesa';
  if (medicine.start.isAfter(today)) return sinceText(day(medicine.start));
  if (medicine.end case final end?) {
    final until = untilDayText(day(end));
    return until.startsWith('al ')
        ? 'fino al\n${until.substring(3)}'
        : 'fino\n$until';
  }
  if ((medicine.fromMonth, medicine.toMonth) case (final from?, final to?)) {
    return seasonText(from, to, between: '\n');
  }
  if (medicine.repeat != everyDay && next != null) {
    return next == today ? 'oggi' : 'prossima\n${day(next)}';
  }
  return null;
}

/// The whole period of [medicine], in its sheet.
String medicineWholePeriodText(PetMedicine medicine) {
  if ((medicine.fromMonth, medicine.toMonth) case (final from?, final to?)) {
    return 'Ogni anno ${seasonText(from, to)}';
  }
  final since = sinceText(formatItalianDate(medicine.start));
  return switch (medicine.end) {
    final end? =>
      'D${since.substring(1)} ${untilDayText(formatItalianDate(end))}',
    null => 'Sempre, $since',
  };
}

/// The days of one that is over, in the history of its condition: "Dal 5 set
/// al 30 set · finita".
String medicineOverText(PetMedicine medicine, DateTime today) {
  final since = sinceText(pastDayText(medicine.start, today));
  final until = untilDayText(pastDayText(medicine.end!, today));
  return 'D${since.substring(1)} $until · finita';
}

/// What the register says of [dose]: "Data da Anna alle 08:05", with the day
/// when it is not its own.
String doseGivenText(PetDose dose) {
  if (!dose.given) return 'Non segnata';
  final at = dose.givenAt;
  String two(int value) => '$value'.padLeft(2, '0');
  return [
    'Data',
    if (dose.givenBy case final name?) 'da $name',
    if (at != null) ...[
      if (dateOnly(at) != dose.date) _on(dayMonth(at)),
      'alle ${two(at.hour)}:${two(at.minute)}',
    ],
  ].join(' ');
}

/// "il 28 dic", "l'8 dic".
String _on(String day) =>
    day.startsWith('8 ') || day.startsWith('11 ') ? "l'$day" : 'il $day';
