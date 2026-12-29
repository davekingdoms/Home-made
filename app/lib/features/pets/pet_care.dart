import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet_medicine.dart';

/// Longest name of a reminder or of a thing done (`pet_reminders`,
/// `pet_events`), and longest note.
const maxPetCareNameLength = 60;
const maxPetCareNoteLength = 500;

/// Days of notice of a reminder that can be chosen; 0 is only on the day.
const petNoticeDays = [0, 1, 3, 7];

/// Notice of a new reminder.
const defaultPetNoticeDays = 3;

/// Longest repetition (`pet_reminders_repeat_every`).
const maxPetRepeatEvery = 365;

/// What a reminder or a thing done is (`docs/spec/animali.md`, section 4).
enum PetCareKind {
  vaccine('vaccine', 'Vaccino', 'Vaccino', 'segnato'),
  visit('visit', 'Visita', 'Visita di controllo', 'segnata'),
  parasite('parasite', 'Antiparassitario', 'Antiparassitario', 'segnato'),
  surgery('surgery', 'Operazione', 'Operazione', 'segnata'),

  /// Only a thing done, with an end, for a female not neutered.
  heat('heat', 'Calore', 'Calore', 'segnato'),
  other('other', 'Altro', '', 'segnato');

  new(this.code, this.label, this.defaultName, this.marked);

  /// The value of `kind` in the database.
  final String code;
  final String label;

  /// The name proposed when the kind is chosen.
  final String defaultName;

  /// "segnato da Anna", "segnata da Anna".
  final String marked;

  /// The kinds of a reminder.
  static final List<PetCareKind> toDo = [
    for (final kind in values)
      if (kind != heat) kind,
  ];

  static PetCareKind fromCode(String? code) =>
      values.where((value) => value.code == code).firstOrNull ?? other;
}

/// The unit of a repetition.
enum PetRepeatUnit {
  day('day', 'giorno', 'giorni', 'Un giorno'),
  week('week', 'settimana', 'settimane', 'Una settimana'),
  month('month', 'mese', 'mesi', 'Un mese'),
  year('year', 'anno', 'anni', 'Un anno');

  new(this.code, this.one, this.many, this.withArticle);

  /// The value of `repeat_unit` in the database.
  final String code;
  final String one;
  final String many;
  final String withArticle;

  static PetRepeatUnit? fromCode(String? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// How often a reminder comes back.
@immutable
class PetRepeat {
  const new(this.every, this.unit);

  final int every;
  final PetRepeatUnit unit;

  /// "ogni mese", "ogni 3 mesi".
  String get label =>
      every == 1 ? 'ogni ${unit.one}' : 'ogni $every ${unit.many}';

  /// "Un mese", "3 mesi".
  String get span => every == 1 ? unit.withArticle : '$every ${unit.many}';

  @override
  bool operator ==(Object other) =>
      other is PetRepeat && other.every == every && other.unit == unit;

  @override
  int get hashCode => Object.hash(every, unit);
}

/// A thing to do for an animal (`pet_reminders`), open.
@immutable
class PetReminder {
  const new({
    required this.id,
    required this.petId,
    required this.kind,
    required this.name,
    required this.dueDate,
    this.dueTime,
    this.repeat,
    this.noticeDays = defaultPetNoticeDays,
    this.note,
    this.conditionId,
    this.version,
  });

  final String id;
  final String petId;
  final PetCareKind kind;
  final String name;
  final DateTime dueDate;

  /// "10:30".
  final String? dueTime;
  final PetRepeat? repeat;

  /// Days before of the first notice, one of [petNoticeDays]; null = never.
  final int? noticeDays;
  final String? note;

  /// The condition it belongs to, if any.
  final String? conditionId;

  /// Null for one not saved yet.
  final int? version;

  /// Days from [today] to the due date; negative when it is overdue.
  int daysFrom(DateTime today) => daysBetween(today, dueDate);

  /// Whether it is to do on [today]: due that day or overdue.
  bool isToDo(DateTime today) => daysFrom(today) <= 0;
}

/// A thing done for an animal (`pet_events`).
@immutable
class PetEvent {
  const new({
    required this.id,
    required this.petId,
    required this.kind,
    required this.name,
    required this.date,
    this.endDate,
    this.note,
    this.markedBy,
    this.fromReminder = false,
    this.conditionId,
    this.version,
  });

  final String id;
  final String petId;
  final PetCareKind kind;
  final String name;
  final DateTime date;

  /// The last day of a heat, when it is known.
  final DateTime? endDate;
  final String? note;

  /// The name of the member who marked it; null when they left.
  final String? markedBy;

  /// Whether it comes from a reminder marked as done, so it can be undone.
  final bool fromReminder;

  /// The condition it belongs to, if any.
  final String? conditionId;

  /// Null for one not saved yet.
  final int? version;
}

/// A condition of an animal (`pet_conditions`).
@immutable
class PetCondition {
  const new({
    required this.id,
    required this.petId,
    required this.name,
    this.start,
    this.resolved,
    this.note,
    this.version,
  });

  final String id;
  final String petId;
  final String name;

  /// Since when, if it is known.
  final DateTime? start;

  /// Null while it goes on.
  final DateTime? resolved;
  final String? note;

  /// Null for one not saved yet.
  final int? version;

  /// The same one, resolved on [day] or going on again with null.
  PetCondition resolvedOn(DateTime? day) => PetCondition(
    id: id,
    petId: petId,
    name: name,
    start: start,
    resolved: day,
    note: note,
    version: version,
  );
}

/// The reminders and the history of the household: the open reminders from
/// the first due, the things done from the last, the conditions going on
/// before the resolved ones.
@immutable
class PetCare {
  const new({
    this.reminders = const [],
    this.events = const [],
    this.conditions = const [],
    this.medicines = const [],
    this.doses = const [],
    this.nextDoses = const {},
    this.nextHeats = const {},
  });

  final List<PetReminder> reminders;
  final List<PetEvent> events;
  final List<PetCondition> conditions;

  /// By name.
  final List<PetMedicine> medicines;

  /// The doses of today, given or not, by time.
  final List<PetDose> doses;

  /// The next day with a dose to give, by medicine.
  final Map<String, DateTime> nextDoses;

  /// About when the next heat comes, by animal: the database estimates it.
  final Map<String, DateTime> nextHeats;
}

/// What the hub says of the animals (`my_pet_summary`).
@immutable
class PetSummary {
  const new({
    required this.pets,
    required this.toDo,
    this.nextVisitDate,
    this.nextVisitTime,
    this.nextReminderDate,
    this.nextReminderName,
  });

  /// How many animals the household has.
  final int pets;

  /// Reminders of the day or overdue.
  final int toDo;

  /// The first visit from the day on, with its time ("10:30").
  final DateTime? nextVisitDate;
  final String? nextVisitTime;

  /// The first reminder after the day.
  final DateTime? nextReminderDate;
  final String? nextReminderName;
}

/// Days from the day of [from] to the one of [to], negative backwards.
// In UTC every day has 24 hours, also when the clocks change.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// When [reminder] is due, for the ones to do: "oggi", "oggi alle 10:30",
/// "scaduto da 2 giorni".
String overdueText(PetReminder reminder, DateTime today) =>
    switch (-reminder.daysFrom(today)) {
      0 => switch (reminder.dueTime) {
        final time? => 'oggi alle $time',
        null => 'oggi',
      },
      1 => 'scaduto da 1 giorno',
      final days => 'scaduto da $days giorni',
    };

/// How far [reminder] is, as [inText].
String untilText(PetReminder reminder, DateTime today) =>
    inText(reminder.dueDate, today);

/// How far [date] is: "domani", "tra 7 giorni", "tra 3 mesi".
String inText(DateTime date, DateTime today) =>
    switch (daysBetween(today, date)) {
      1 => 'domani',
      <= 60 && final days => 'tra $days giorni',
      < 730 && final days => 'tra ${(days / 30.44).round()} mesi',
      final days => 'tra ${days ~/ 365} anni',
    };

/// Whether [date] is so far from [today] that it needs the year.
bool needsYear(DateTime date, DateTime today) => daysBetween(today, date) > 330;

/// The day of [reminder], with the year when it is almost a year away.
String dueDayText(PetReminder reminder, DateTime today) =>
    needsYear(reminder.dueDate, today)
    ? dayMonthYear(reminder.dueDate)
    : dayMonth(reminder.dueDate);

/// The day of [event], or its days: "12 ott", "12 ott – 19 ott".
String eventDayText(PetEvent event, DateTime today) => [
  pastDayText(event.date, today),
  if (event.endDate case final end?) pastDayText(end, today),
].join(' – ');

/// [date], with the year when it is not the one of [today].
String pastDayText(DateTime date, DateTime today) =>
    date.year == today.year ? dayMonth(date) : dayMonthYear(date);

/// What the list of the conditions says of [condition]: "In corso · dal 3
/// set", "Risolta · 20 mar".
String conditionText(PetCondition condition, DateTime today) =>
    switch ((condition.resolved, condition.start)) {
      (final resolved?, _) => 'Risolta · ${pastDayText(resolved, today)}',
      (_, final start?) => 'In corso · ${sinceText(pastDayText(start, today))}',
      _ => 'In corso',
    };

/// "dal 3 set", "dall'8 set".
String sinceText(String day) =>
    day.startsWith('8 ') || day.startsWith('11 ') ? "dall'$day" : 'dal $day';

/// How long ago [date] was: "oggi", "ieri", "7 giorni fa", "3 mesi fa".
String agoText(DateTime date, DateTime today) =>
    switch (daysBetween(date, today)) {
      <= 0 => 'oggi',
      1 => 'ieri',
      <= 60 && final days => '$days giorni fa',
      < 730 && final days => '${(days / 30.44).round()} mesi fa',
      final days => '${days ~/ 365} anni fa',
    };

/// About when [date] is, for an estimate: "verso metà maggio".
String aroundText(DateTime date, DateTime today) {
  final part = switch (date.day) {
    <= 10 => 'inizio',
    <= 20 => 'metà',
    _ => 'fine',
  };
  final far = daysBetween(today, date).abs() > 330;
  final year = far ? ' ${date.year}' : '';
  return 'verso $part ${italianMonth(date)}$year';
}

/// What M2 says of a next heat expected on [date]: "Verso metà maggio, tra 5
/// mesi", "Era previsto verso metà ottobre".
String nextHeatText(DateTime date, DateTime today) {
  final around = aroundText(date, today);
  return switch (daysBetween(today, date)) {
    < 0 => 'Era previsto $around',
    0 => 'V${around.substring(1)}, oggi',
    _ => 'V${around.substring(1)}, ${inText(date, today)}',
  };
}

/// What "Avvisami" says of [days].
String noticeText(int? days) => switch (days) {
  null => 'Mai',
  0 => 'Solo il giorno stesso',
  1 => '1 giorno prima e il giorno stesso',
  _ => '$days giorni prima e il giorno stesso',
};
