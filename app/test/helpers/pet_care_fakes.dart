import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';

/// The day of the tests of the animals, invented.
final petToday = DateTime(2031, 12, 28, 9);

/// An invented Labrador, with its details.
final fido = Pet(
  id: 'pet-a',
  draft: const PetDraft(
    name: 'Fido',
    species: PetSpecies.dog,
    breed: PetBreed.labrador,
    coat: PetCoat.yellow,
  ),
  details: PetDetails(
    birthDate: DateTime(2027, 5, 12),
    microchip: '000000000000000',
    vetName: 'Ambulatorio Esempio',
    vetPhone: '000 000 0000',
  ),
);

/// An invented cat, without details.
const micia = Pet(
  id: 'pet-b',
  draft: PetDraft(name: 'Micia', species: PetSpecies.cat),
);

/// [micia] with her sex, not neutered.
const miciaFemale = Pet(
  id: 'pet-b',
  draft: PetDraft(name: 'Micia', species: PetSpecies.cat),
  details: PetDetails(sex: PetSex.female, neutered: false),
);

/// A heat of a week, by Bruno.
final miciaHeat = PetEvent(
  id: 'event-heat',
  petId: 'pet-b',
  kind: PetCareKind.heat,
  name: 'Calore',
  date: DateTime(2031, 10, 12),
  endDate: DateTime(2031, 10, 19),
  markedBy: 'Bruno',
  version: 1,
);

/// A surgery, by Anna.
final miciaSurgery = PetEvent(
  id: 'event-surgery',
  petId: 'pet-b',
  kind: PetCareKind.surgery,
  name: 'Operazione al dente',
  date: DateTime(2031, 12, 2),
  markedBy: 'Anna',
  version: 1,
);

/// Going on since September, with a note.
final miciaCondition = PetCondition(
  id: 'condition-a',
  petId: 'pet-b',
  name: 'Dermatite',
  start: DateTime(2031, 9, 3),
  note: 'Peggiora con il cambio di stagione.',
  version: 2,
);

/// Resolved in spring.
final miciaResolved = PetCondition(
  id: 'condition-b',
  petId: 'pet-b',
  name: 'Otite',
  resolved: DateTime(2031, 3, 20),
  version: 1,
);

/// A visit for [miciaCondition], by Anna.
final miciaConditionVisit = PetEvent(
  id: 'event-condition',
  petId: 'pet-b',
  kind: PetCareKind.visit,
  name: 'Prima visita',
  date: DateTime(2031, 9, 3),
  markedBy: 'Anna',
  conditionId: 'condition-a',
  version: 1,
);

/// The next one for [miciaCondition].
final miciaConditionReminder = PetReminder(
  id: 'reminder-condition',
  petId: 'pet-b',
  kind: PetCareKind.visit,
  name: 'Controllo della pelle',
  dueDate: DateTime(2032, 1, 18),
  dueTime: '10:30',
  conditionId: 'condition-a',
  version: 1,
);

/// Overdue for two days, every month.
final fidoParasite = PetReminder(
  id: 'reminder-parasite',
  petId: 'pet-a',
  kind: PetCareKind.parasite,
  name: 'Antiparassitario',
  dueDate: DateTime(2031, 12, 26),
  repeat: const PetRepeat(1, PetRepeatUnit.month),
  version: 3,
);

/// Due today, once.
final miciaOther = PetReminder(
  id: 'reminder-other',
  petId: 'pet-b',
  kind: PetCareKind.other,
  name: 'Vermifugo',
  dueDate: DateTime(2031, 12, 28),
  version: 1,
);

/// In a week, every year.
final fidoVaccine = PetReminder(
  id: 'reminder-vaccine',
  petId: 'pet-a',
  kind: PetCareKind.vaccine,
  name: 'Vaccino',
  dueDate: DateTime(2032, 1, 4),
  repeat: const PetRepeat(1, PetRepeatUnit.year),
  version: 1,
);

/// In three weeks, at a time.
final miciaVisit = PetReminder(
  id: 'reminder-visit',
  petId: 'pet-b',
  kind: PetCareKind.visit,
  name: 'Visita di controllo',
  dueDate: DateTime(2032, 1, 18),
  dueTime: '10:30',
  version: 1,
);

/// Done from a reminder, by Anna.
final fidoParasiteDone = PetEvent(
  id: 'event-parasite',
  petId: 'pet-a',
  kind: PetCareKind.parasite,
  name: 'Antiparassitario',
  date: DateTime(2031, 11, 26),
  markedBy: 'Anna',
  fromReminder: true,
  version: 2,
);

/// Written by hand, by a member who left.
final fidoVisitDone = PetEvent(
  id: 'event-visit',
  petId: 'pet-a',
  kind: PetCareKind.visit,
  name: 'Visita di controllo',
  date: DateTime(2030, 10, 14),
  version: 1,
);

/// What was asked of [FakePetCareRepository.complete].
typedef Completion = ({
  PetReminder reminder,
  String eventId,
  DateTime doneOn,
  String? note,
  DateTime? nextDueDate,
  bool stop,
});

/// The reminders and the history in memory, with invented dates.
class FakePetCareRepository implements PetCareRepository {
  new({
    List<PetReminder>? reminders,
    List<PetEvent>? events,
    List<PetCondition>? conditions,
    this.nextHeats = const {},
  }) : reminders = [...?reminders],
       events = [...?events],
       conditions = [...?conditions];

  final List<PetReminder> reminders;
  final List<PetEvent> events;
  final List<PetCondition> conditions;

  /// The estimates of the next heats, by animal.
  Map<String, DateTime> nextHeats;
  final completions = <Completion>[];
  final undone = <(String, int)>[];

  /// When set, [read] throws it.
  Exception? readError;

  /// When set, every change throws it.
  Exception? error;

  /// When set, [nextDueDate] throws it.
  Exception? nextError;

  int reads = 0;
  int summaryReads = 0;

  /// The animals of the summary.
  int pets = 2;

  @override
  Future<PetCare> read() async {
    reads++;
    if (readError case final error?) throw error;
    return PetCare(
      reminders: [...reminders],
      events: [...events],
      conditions: [...conditions],
      nextHeats: nextHeats,
    );
  }

  /// The summary comes from [reminders], as in the database.
  @override
  Future<PetSummary> readSummary(DateTime today) async {
    summaryReads++;
    if (readError case final error?) throw error;
    final open = [...reminders]..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    final visit = open
        .where((r) => r.kind == PetCareKind.visit && r.daysFrom(today) >= 0)
        .firstOrNull;
    final next = open.where((r) => !r.isToDo(today)).firstOrNull;
    return PetSummary(
      pets: pets,
      toDo: open.where((r) => r.isToDo(today)).length,
      nextVisitDate: visit?.dueDate,
      nextVisitTime: visit?.dueTime,
      nextReminderDate: next?.dueDate,
      nextReminderName: next?.name,
    );
  }

  void _check() {
    if (error case final error?) throw error;
  }

  @override
  Future<void> saveReminder(PetReminder reminder) async {
    _check();
    reminders
      ..removeWhere((other) => other.id == reminder.id)
      ..add(reminder);
  }

  @override
  Future<void> deleteReminder(String id) async {
    _check();
    reminders.removeWhere((reminder) => reminder.id == id);
  }

  @override
  Future<void> saveEvent(PetEvent event) async {
    _check();
    events
      ..removeWhere((other) => other.id == event.id)
      ..add(event);
  }

  @override
  Future<void> deleteEvent(String id) async {
    _check();
    events.removeWhere((event) => event.id == id);
  }

  @override
  Future<void> saveCondition(PetCondition condition) async {
    _check();
    conditions
      ..removeWhere((other) => other.id == condition.id)
      ..add(condition);
  }

  @override
  Future<void> deleteCondition(String id) async {
    _check();
    conditions.removeWhere((condition) => condition.id == id);
  }

  @override
  Future<DateTime> nextDueDate(DateTime doneOn, PetRepeat repeat) async {
    if (nextError case final error?) throw error;
    return switch (repeat.unit) {
      PetRepeatUnit.day => DateTime(
        doneOn.year,
        doneOn.month,
        doneOn.day + repeat.every,
      ),
      PetRepeatUnit.week => DateTime(
        doneOn.year,
        doneOn.month,
        doneOn.day + 7 * repeat.every,
      ),
      PetRepeatUnit.month => DateTime(
        doneOn.year,
        doneOn.month + repeat.every,
        doneOn.day,
      ),
      PetRepeatUnit.year => DateTime(
        doneOn.year + repeat.every,
        doneOn.month,
        doneOn.day,
      ),
    };
  }

  @override
  Future<void> complete(
    PetReminder reminder, {
    required String eventId,
    required DateTime doneOn,
    String? note,
    DateTime? nextDueDate,
    bool stop = false,
  }) async {
    completions.add((
      reminder: reminder,
      eventId: eventId,
      doneOn: doneOn,
      note: note,
      nextDueDate: nextDueDate,
      stop: stop,
    ));
    _check();
    reminders.removeWhere((other) => other.id == reminder.id);
  }

  @override
  Future<void> undo(String eventId, int version) async {
    undone.add((eventId, version));
    _check();
  }
}
