import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pet_care_repository.g.dart';

/// The database refused a change: [key] is its error, or [conflict].
class PetCareRefused implements Exception {
  const new(this.key);

  /// Somebody changed the row since it was read.
  static const conflict = 'conflict';

  final String key;
}

/// The reminders, the history and the conditions of the animals of the
/// household (`pet_reminders`, `pet_events`, `pet_conditions`,
/// `pet_medicines`, `pet_doses`;
/// `docs/spec/animali.md`, section 4): every
/// active member reads and changes them. Every call throws when Supabase
/// cannot be reached or answers with an error, and [PetCareRefused] when a
/// change is refused.
abstract interface class PetCareRepository {
  /// Everything, with the doses of [today].
  Future<PetCare> read(DateTime today);

  /// What the hub says at [now].
  Future<PetSummary> readSummary(DateTime now);

  /// Adds [reminder], or changes it when it has a version. The same new one
  /// twice is saved once, with the last values; its animal does not change.
  Future<void> saveReminder(PetReminder reminder);

  /// Deletes the reminder [id], logically.
  Future<void> deleteReminder(String id);

  /// Adds [event] by hand, or changes it when it has a version. The same
  /// new one twice is saved once.
  Future<void> saveEvent(PetEvent event);

  /// Deletes the thing done [id], logically; its reminder does not move.
  Future<void> deleteEvent(String id);

  /// Adds [condition], or changes it when it has a version. The same new one
  /// twice is saved once.
  Future<void> saveCondition(PetCondition condition);

  /// Deletes the condition [id], logically; its reminders and its things
  /// done stay.
  Future<void> deleteCondition(String id);

  /// Adds [medicine], or changes it when it has a version; whether it is
  /// suspended changes only with [suspendMedicine]. The same new one twice
  /// is saved once.
  Future<void> saveMedicine(PetMedicine medicine);

  /// Suspends [medicine], or takes it up again.
  Future<void> suspendMedicine(PetMedicine medicine, {required bool suspended});

  /// Deletes the medicine [id], logically, with its doses.
  Future<void> deleteMedicine(String id);

  /// The last 14 doses of the medicine [id] at [now], from the latest: the
  /// ones given and the ones whose time has passed.
  Future<List<PetDose>> readLastDoses(String id, DateTime now);

  /// "Fatto" of [dose], as [doseId]: only once, whoever gives it.
  Future<void> giveDose(PetDose dose, String doseId);

  /// "Annulla": the dose [id] is to give again.
  Future<void> undoDose(String id);

  /// The date after [doneOn] of a reminder that repeats: the database
  /// decides it.
  Future<DateTime> nextDueDate(DateTime doneOn, PetRepeat repeat);

  /// "Fatto": writes the thing done as [eventId] and moves [reminder] to
  /// [nextDueDate], or to the date the database computes, or closes it when
  /// it does not repeat or with [stop].
  Future<void> complete(
    PetReminder reminder, {
    required String eventId,
    required DateTime doneOn,
    String? note,
    DateTime? nextDueDate,
    bool stop = false,
  });

  /// "Annulla": deletes the thing done [eventId], now at [version], and
  /// opens its reminder again at the date it had.
  Future<void> undo(String eventId, int version);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
PetCareRepository petCareRepository(Ref ref) =>
    throw StateError('petCareRepositoryProvider must be overridden at startup');

/// A reading that fails is not repeated by itself: M1 and M2 say it, and
/// the hub reads again when it comes back into view.
Duration? _noRetry(int count, Object error) => null;

/// The last reading of [PetCareRepository.read], while M1, M2 or M3 is open:
/// it is read again when the app comes back into view and at midnight, so
/// the doses to give are always today's.
@Riverpod(retry: _noRetry)
Future<PetCare> petCare(Ref ref) {
  final now = ref.watch(wallClockProvider)();
  final lifecycle = AppLifecycleListener(onShow: ref.invalidateSelf);
  final midnight = Timer(
    DateTime(now.year, now.month, now.day + 1).difference(now),
    ref.invalidateSelf,
  );
  ref.onDispose(() {
    lifecycle.dispose();
    midnight.cancel();
  });
  return ref.watch(petCareRepositoryProvider).read(dateOnly(now));
}

/// Longest wait for [petSummary], as for the numbers of the hub.
const petSummaryTimeout = Duration(seconds: 8);

/// The numbers of the animals in the hub, today's: the last reading stays
/// while a new one is on its way or fails.
@Riverpod(retry: _noRetry)
Future<PetSummary> petSummary(Ref ref) => ref
    .watch(petCareRepositoryProvider)
    .readSummary(ref.watch(wallClockProvider)())
    .timeout(petSummaryTimeout);
