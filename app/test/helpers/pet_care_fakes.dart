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
  new({List<PetReminder>? reminders, List<PetEvent>? events})
    : reminders = [...?reminders],
      events = [...?events];

  final List<PetReminder> reminders;
  final List<PetEvent> events;
  final completions = <Completion>[];
  final undone = <(String, int)>[];

  /// When set, [read] throws it.
  Exception? readError;

  /// When set, every change throws it.
  Exception? error;

  /// When set, [nextDueDate] throws it.
  Exception? nextError;

  int reads = 0;

  @override
  Future<PetCare> read() async {
    reads++;
    if (readError case final error?) throw error;
    return PetCare(reminders: [...reminders], events: [...events]);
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
