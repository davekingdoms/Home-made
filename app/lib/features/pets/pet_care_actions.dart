import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/done_sheet.dart';
import 'package:homemade/features/pets/event_sheet.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/pets/reminder_sheet.dart';
import 'package:homemade/features/settings/manage_parts.dart';
import 'package:homemade/features/settings/pet_sheet.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// What M1, M2 and M3 do on the reminders and on the history: the sheets, the
/// message after them and a new reading.
mixin PetCareActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Reads again the animals, their reminders and their history.
  Future<void> refresh() async {
    ref
      ..invalidate(petsProvider)
      ..invalidate(petCareProvider);
    try {
      await ref.read(petCareProvider.future);
    } on Object {
      // The screen shows why.
    }
  }

  DateTime get today => dateOnly(ref.read(wallClockProvider)());

  void say(String text, {SnackBarAction? action}) =>
      _show(ScaffoldMessenger.of(context), text, action: action);

  static void _show(
    ScaffoldMessengerState messenger,
    String text, {
    SnackBarAction? action,
  }) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        action: action,
        // With an action it would stay until it is closed.
        persist: false,
      ),
    );

  /// Opens a sheet and reads again when it closes, also by hand: a save may
  /// have gone through.
  Future<R?> _sheet<R>(Widget sheet) async {
    final result = await showDetailSheet<R>(context, (_) => sheet);
    if (mounted) unawaited(refresh());
    return mounted ? result : null;
  }

  /// "Fatto" of [reminder]; then "Annulla" for a while.
  Future<void> markDone(PetReminder reminder, Pet pet) async {
    final done = await _sheet<DoneResult>(
      DoneSheet(reminder: reminder, pet: pet),
    );
    if (done == null || !mounted) return;
    // "Annulla" outlives this screen: it works from the next one too.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    say(
      doneText(done.next, today),
      action: SnackBarAction(
        label: undoLabel,
        onPressed: () => unawaited(_undo(container, messenger, done.eventId)),
      ),
    );
  }

  static Future<void> _undo(
    ProviderContainer container,
    ScaffoldMessengerState messenger,
    String eventId,
  ) async {
    var text = undoneText;
    try {
      // A new event is at its first version.
      await container.read(petCareRepositoryProvider).undo(eventId, 1);
    } on Object catch (error) {
      text = petCareFailure(error);
    }
    // The hub too, when the message is still there.
    container
      ..invalidate(petCareProvider)
      ..invalidate(petSummaryProvider);
    if (messenger.mounted) _show(messenger, text);
  }

  /// The sheet of [reminder], or of a new one for one of [pets], of
  /// [conditionId] to begin with.
  Future<void> openReminder(
    List<Pet> pets, {
    PetReminder? reminder,
    String? conditionId,
  }) async {
    final result = await _sheet<ReminderResult>(
      ReminderSheet(pets: pets, reminder: reminder, conditionId: conditionId),
    );
    switch (result) {
      case null:
        return;
      case ReminderResult.saved:
        say('Promemoria salvato');
      case ReminderResult.deleted:
        say('Promemoria eliminato');
      case ReminderResult.done:
        final pet = pets.where((pet) => pet.id == reminder?.petId).firstOrNull;
        if (reminder != null && pet != null) await markDone(reminder, pet);
    }
  }

  /// The sheet of [pet] itself, or of a new animal of the household.
  Future<void> openPet(List<Pet> pets, [Pet? pet]) async {
    final message = await showPetSheet(context, pets, pet);
    if (!mounted) return;
    unawaited(refresh());
    if (message != null) say(message);
  }

  /// The sheet of [condition], or of a new one of [pet].
  Future<void> openCondition(Pet pet, [PetCondition? condition]) async {
    final message = await _sheet<String>(
      ConditionSheet(pet: pet, condition: condition),
    );
    if (message != null) say(message);
  }

  /// The sheet of [event], or of a new one of [kind] for one of [pets], of
  /// [conditionId] to begin with.
  Future<void> openEvent(
    List<Pet> pets, {
    PetEvent? event,
    PetCareKind kind = PetCareKind.vaccine,
    String? conditionId,
  }) async {
    final message = await _sheet<String>(
      EventSheet(
        pets: pets,
        event: event,
        kind: kind,
        conditionId: conditionId,
      ),
    );
    if (message != null) say(message);
  }

  /// "+": a reminder or a thing done, for one of [pets], of [conditionId] in
  /// M3.
  Future<void> add(List<Pet> pets, {String? conditionId}) async {
    final reminder = await showDetailSheet<bool>(
      context,
      (_) => const ManageSheet(
        title: addTitle,
        children: [
          EntryGroup(
            children: [
              ManageAction(
                icon: Symbols.notifications_rounded,
                title: addReminderLabel,
                action: true,
              ),
              ManageAction(
                icon: Symbols.task_alt_rounded,
                title: addEventLabel,
                action: false,
              ),
            ],
          ),
        ],
      ),
    );
    if (reminder == null || !mounted) return;
    // For a condition the first thing is a visit.
    await (reminder
        ? openReminder(pets, conditionId: conditionId)
        : openEvent(
            pets,
            kind: conditionId == null ? PetCareKind.vaccine : PetCareKind.visit,
            conditionId: conditionId,
          ));
  }
}
