import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show DayField, FieldPair, InvestmentNote, InvestmentSheet;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/reminder_sheet.dart'
    show deleteLabel, saveLabel;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheet of a thing done (`docs/spec/animali.md`, section 4).
const newEventTitle = 'Cosa fatta';
const backToRemindersLabel = 'Rimetti tra i promemoria';
const heatStartLabel = 'Inizio';
const heatEndLabel = 'Fine';
const heatEndError = "La fine viene dopo l'inizio.";
const deleteEventText = 'Sparisce dallo storico. I promemoria non cambiano.';

/// How the next heat is estimated (`my_pet_next_heats`).
String heatNote(PetSpecies? species) {
  final few = species == PetSpecies.dog
      ? 'Con uno solo, circa 7 mesi.'
      : 'Ne servono almeno due.';
  return "Il prossimo è una stima: l'ultimo più la media degli intervalli tra "
      'quelli segnati. $few';
}

/// The sheet of [event], or of a new thing done for one of [pets]. It saves
/// by itself and closes with the message to show; a failure stays in the
/// sheet.
class EventSheet extends ConsumerStatefulWidget {
  const new({
    required this.pets,
    this.event,
    this.kind = PetCareKind.vaccine,
    this.conditionId,
    super.key,
  });

  /// The animals to choose from, one at least.
  final List<Pet> pets;

  /// Null for a new one.
  final PetEvent? event;

  /// The first kind of a new one.
  final PetCareKind kind;

  /// The first condition of a new one.
  final String? conditionId;

  @override
  ConsumerState<EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends ConsumerState<EventSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());

  /// The same id when the save goes again: never two things done.
  late final String _id = widget.event?.id ?? const Uuid().v4();
  late String _petId = widget.event?.petId ?? widget.pets.first.id;
  late PetCareKind _kind = widget.event?.kind ?? widget.kind;
  late final _name = TextEditingController(
    text: widget.event?.name ?? _kind.defaultName,
  );
  late final _note = TextEditingController(text: widget.event?.note);
  late DateTime _date = widget.event?.date ?? _today;
  late DateTime? _end = widget.event?.endDate;
  late String? _conditionId = widget.event == null
      ? widget.conditionId
      : widget.event!.conditionId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Pet? get _pet => widget.pets.where((pet) => pet.id == _petId).firstOrNull;

  bool get _isHeat => _kind == PetCareKind.heat;

  /// "Calore" only where it is kept, or to change one already there.
  List<PetCareKind> get _kinds => [
    for (final kind in PetCareKind.values)
      if (kind != PetCareKind.heat ||
          widget.event?.kind == PetCareKind.heat ||
          (_pet?.details.hasHeats ?? false))
        kind,
  ];

  void _choosePet(Pet pet) {
    setState(() {
      _petId = pet.id;
      _conditionId = null;
    });
    if (!_kinds.contains(_kind)) _chooseKind(PetCareKind.vaccine);
  }

  void _chooseKind(PetCareKind kind) => setState(() {
    // The name follows the kind until it is written by hand.
    final name = _name.text.trim();
    if (name.isEmpty || name == _kind.defaultName) {
      _name.text = kind.defaultName;
    }
    _kind = kind;
  });

  Future<void> _run(
    Future<void> Function(PetCareRepository repository) change,
    String message, {
    String otherwise = petCareNotSaved,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await change(ref.read(petCareRepositoryProvider));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = petCareFailure(error, otherwise: otherwise);
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(message);
  }

  /// Whether the end chosen comes before the start.
  bool get _endsBefore => _isHeat && (_end?.isBefore(_date) ?? false);

  Future<void> _save() => _run(
    (repository) => repository.saveEvent(
      PetEvent(
        id: _id,
        petId: _petId,
        kind: _kind,
        // A heat has no name to write.
        name: _isHeat ? _kind.defaultName : _name.text.trim(),
        date: _date,
        endDate: _isHeat ? _end : null,
        note: textOrNull(_note.text),
        conditionId: _isHeat ? null : _conditionId,
        version: widget.event?.version,
      ),
    ),
    'Salvato nello storico',
  );

  Future<void> _delete(PetEvent event) async {
    final sure = await confirmDanger(
      context,
      title: 'Eliminare ${event.name}?',
      text: deleteEventText,
      action: deleteLabel,
    );
    if (!sure || !mounted) return;
    await _run(
      (repository) => repository.deleteEvent(event.id),
      'Eliminato dallo storico',
      otherwise: petCareNotDeleted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final pets = widget.pets;
    final pet = _pet;
    final conditions = watchConditions(ref, _petId);
    return InvestmentSheet(
      children: [
        SheetTitle(
          event?.name ?? newEventTitle,
          // The animal is chosen once.
          subtitle: event != null || pets.length == 1 ? pet?.name : null,
        ),
        if (event == null && pets.length > 1)
          PetCareChips<Pet>(
            values: pets,
            labelOf: (pet) => pet.name,
            selected: pet,
            onSelected: _busy ? null : _choosePet,
          ),
        PetCareChips<PetCareKind>(
          values: _kinds,
          labelOf: (kind) => kind.label,
          selected: _kind,
          onSelected: _busy ? null : _chooseKind,
        ),
        if (_isHeat)
          FieldPair(
            DayField(
              label: heatStartLabel,
              date: _date,
              today: _today,
              onChanged: _busy ? null : (date) => setState(() => _date = date),
            ),
            DayField(
              label: heatEndLabel,
              date: _end,
              today: _today,
              first: _date,
              // Another phone may already be in tomorrow.
              last: _date.isAfter(_today) ? _date : _today,
              onChanged: _busy ? null : (date) => setState(() => _end = date),
              onCleared: _busy ? null : () => setState(() => _end = null),
            ),
          )
        else ...[
          PetCareNameField(
            controller: _name,
            enabled: !_busy,
            onChanged: () => setState(() {}),
          ),
          DayField(
            label: 'Data',
            date: _date,
            today: _today,
            onChanged: _busy ? null : (date) => setState(() => _date = date),
          ),
          if (conditions.isNotEmpty)
            ConditionField(
              conditions: conditions,
              selected: _conditionId,
              onChanged: _busy
                  ? null
                  : (id) => setState(() => _conditionId = id),
            ),
        ],
        PetCareNoteField(controller: _note, enabled: !_busy),
        if (_isHeat) InvestmentNote(heatNote(_pet?.draft.species)),
        if (_endsBefore) const SheetError(heatEndError),
        if (_error case final error?) SheetError(error),
        FilledButton(
          key: const ValueKey('pet-care-save'),
          onPressed:
              _busy || _endsBefore || (!_isHeat && _name.text.trim().isEmpty)
              ? null
              : () => unawaited(_save()),
          child: const Text(saveLabel),
        ),
        if (event != null) ...[
          if ((event.fromReminder, event.version) case (true, final version?))
            TextButton(
              onPressed: _busy
                  ? null
                  : () => unawaited(
                      _run(
                        (repository) => repository.undo(event.id, version),
                        undoneText,
                      ),
                    ),
              child: const Text(backToRemindersLabel),
            ),
          TextButton(
            key: const ValueKey('pet-care-delete'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: _busy ? null : () => unawaited(_delete(event)),
            child: const Text(deleteLabel),
          ),
        ],
      ],
    );
  }
}
