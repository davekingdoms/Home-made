import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show capitalized;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show DayField, FieldPair, InvestmentSheet;
import 'package:homemade/features/finance/manual_entry/entry_sheets.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheet "Promemoria" (`docs/spec/animali.md`, section 4).
const newReminderTitle = 'Nuovo promemoria';
const repeatTitle = 'Si ripete';
const noticeTitle = 'Avvisami';
const neverText = 'Mai';
const noTimeText = 'Nessuna';
const saveLabel = 'Salva';
const deleteLabel = 'Elimina';
const markDoneLabel = 'Segna come fatto';
const saveFirstText = 'Per segnarlo come fatto salva prima le modifiche.';
const deleteReminderText =
    "Sparisce dai promemoria. Quello che c'è nello storico resta.";
const customRepeatLabel = 'Altro';
const medicineRepeatTitle = 'Ogni quanto';
const confirmLabel = 'Conferma';

/// "Scrivi un numero da 1 a 365.".
String repeatErrorText(int most) => 'Scrivi un numero da 1 a $most.';

/// How the sheet of a reminder closed.
enum ReminderResult { saved, deleted, done }

/// The sheet of [reminder], or of a new one for one of [pets]: animal, kind,
/// name, day and time, repetition, notice and note. It saves by itself; a
/// failure stays in the sheet.
class ReminderSheet extends ConsumerStatefulWidget {
  const new({required this.pets, this.reminder, this.conditionId, super.key});

  /// The animals to choose from, one at least.
  final List<Pet> pets;

  /// Null for a new one.
  final PetReminder? reminder;

  /// The first condition of a new one.
  final String? conditionId;

  @override
  ConsumerState<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<ReminderSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());

  /// The same id when the save goes again: never two reminders.
  late final String _id = widget.reminder?.id ?? const Uuid().v4();
  late String _petId = widget.reminder?.petId ?? widget.pets.first.id;
  late PetCareKind _kind =
      widget.reminder?.kind ??
      (widget.conditionId == null ? PetCareKind.vaccine : PetCareKind.visit);
  late final _name = TextEditingController(
    text: widget.reminder?.name ?? _kind.defaultName,
  );
  late final _note = TextEditingController(text: widget.reminder?.note);
  late DateTime _date = widget.reminder?.dueDate ?? _today;
  late String? _time = widget.reminder?.dueTime;
  late PetRepeat? _repeat = widget.reminder?.repeat;
  late String? _conditionId = widget.reminder == null
      ? widget.conditionId
      : widget.reminder!.conditionId;
  late int? _notice = switch (widget.reminder) {
    final reminder? => reminder.noticeDays,
    null => defaultPetNoticeDays,
  };
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  void _chooseKind(PetCareKind kind) => setState(() {
    // The name follows the kind until it is written by hand.
    final name = _name.text.trim();
    if (name.isEmpty || name == _kind.defaultName) {
      _name.text = kind.defaultName;
    }
    _kind = kind;
  });

  // The keyboard does not come back when a choice closes.
  void _closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  Future<void> _chooseTime() async {
    _closeKeyboard();
    final time = await askTime(context, _time);
    if (time != null && mounted) {
      setState(() => _time = time.isEmpty ? null : time);
    }
  }

  Future<void> _chooseRepeat() async {
    _closeKeyboard();
    final choice = await showDetailSheet<RepeatChoice>(
      context,
      (_) => RepeatSheet(repeat: _repeat),
    );
    if (choice != null && mounted) setState(() => _repeat = choice.repeat);
  }

  Future<void> _chooseNotice() async {
    _closeKeyboard();
    final id = await showChoiceSheet(
      context,
      title: noticeTitle,
      selected: '$_notice',
      options: [
        for (final days in <int?>[...petNoticeDays, null])
          SheetOption(id: '$days', name: noticeText(days)),
      ],
    );
    if (id != null && mounted) setState(() => _notice = int.tryParse(id));
  }

  Future<void> _run(
    Future<void> Function(PetCareRepository repository) change,
    ReminderResult result, {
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
    if (mounted) Navigator.of(context).pop(result);
  }

  /// Whether something of [reminder] is changed and not saved.
  bool _changed(PetReminder reminder) =>
      _kind != reminder.kind ||
      _name.text.trim() != reminder.name ||
      _date != reminder.dueDate ||
      _time != reminder.dueTime ||
      _repeat != reminder.repeat ||
      _notice != reminder.noticeDays ||
      _conditionId != reminder.conditionId ||
      textOrNull(_note.text) != reminder.note;

  Future<void> _save() => _run(
    (repository) => repository.saveReminder(
      PetReminder(
        id: _id,
        petId: _petId,
        kind: _kind,
        name: _name.text.trim(),
        dueDate: _date,
        dueTime: _time,
        repeat: _repeat,
        noticeDays: _notice,
        note: textOrNull(_note.text),
        conditionId: _conditionId,
        version: widget.reminder?.version,
      ),
    ),
    ReminderResult.saved,
  );

  Future<void> _delete(PetReminder reminder) async {
    final sure = await confirmDanger(
      context,
      title: 'Eliminare ${reminder.name}?',
      text: deleteReminderText,
      action: deleteLabel,
    );
    if (!sure || !mounted) return;
    await _run(
      (repository) => repository.deleteReminder(reminder.id),
      ReminderResult.deleted,
      otherwise: petCareNotDeleted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reminder = widget.reminder;
    final pets = widget.pets;
    final pet = pets.where((pet) => pet.id == _petId).firstOrNull;
    final conditions = watchConditions(ref, _petId);
    return InvestmentSheet(
      children: [
        SheetTitle(
          reminder?.name ?? newReminderTitle,
          // The animal is chosen once.
          subtitle: reminder != null || pets.length == 1 ? pet?.name : null,
        ),
        if (reminder == null && pets.length > 1)
          PetCareChips<Pet>(
            values: pets,
            labelOf: (pet) => pet.name,
            selected: pet,
            onSelected: _busy
                ? null
                : (pet) => setState(() {
                    _petId = pet.id;
                    _conditionId = null;
                  }),
          ),
        PetCareChips<PetCareKind>(
          values: PetCareKind.toDo,
          labelOf: (kind) => kind.label,
          selected: _kind,
          onSelected: _busy ? null : _chooseKind,
        ),
        PetCareNameField(
          controller: _name,
          enabled: !_busy,
          onChanged: () => setState(() {}),
        ),
        FieldPair(
          DayField(
            label: 'Data',
            date: _date,
            today: _today,
            last: DateTime(_today.year + 30, 12, 31),
            onChanged: _busy ? null : (date) => setState(() => _date = date),
          ),
          Semantics(
            button: true,
            child: InkWell(
              onTap: _busy ? null : () => unawaited(_chooseTime()),
              borderRadius: BorderRadius.circular(AppRadii.textField),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Ora',
                  suffixIcon: Icon(Symbols.schedule_rounded),
                ),
                child: Text(
                  _time ?? noTimeText,
                  style: theme.textTheme.bodyLarge?.amount,
                ),
              ),
            ),
          ),
        ),
        EntryGroup(
          children: [
            PetCareEntry(
              icon: Symbols.chevron_right_rounded,
              title: repeatTitle,
              value: switch (_repeat) {
                final repeat? => capitalized(repeat.label),
                null => neverText,
              },
              onTap: _busy ? null : () => unawaited(_chooseRepeat()),
            ),
            PetCareEntry(
              icon: Symbols.chevron_right_rounded,
              title: noticeTitle,
              value: noticeText(_notice),
              onTap: _busy ? null : () => unawaited(_chooseNotice()),
            ),
          ],
        ),
        if (conditions.isNotEmpty)
          ConditionField(
            conditions: conditions,
            selected: _conditionId,
            onChanged: _busy ? null : (id) => setState(() => _conditionId = id),
          ),
        PetCareNoteField(
          controller: _note,
          enabled: !_busy,
          onChanged: () => setState(() {}),
        ),
        if (_error case final error?) SheetError(error),
        FilledButton(
          key: const ValueKey('pet-care-save'),
          onPressed: _busy || _name.text.trim().isEmpty
              ? null
              : () => unawaited(_save()),
          child: const Text(saveLabel),
        ),
        if (reminder != null) ...[
          TextButton(
            // It starts from what is saved.
            onPressed: _busy || _changed(reminder)
                ? null
                : () => Navigator.of(context).pop(ReminderResult.done),
            child: const Text(markDoneLabel),
          ),
          if (_changed(reminder))
            Text(
              saveFirstText,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          TextButton(
            key: const ValueKey('pet-care-delete'),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: _busy ? null : () => unawaited(_delete(reminder)),
            child: const Text(deleteLabel),
          ),
        ],
      ],
    );
  }
}

/// What [RepeatSheet] chose; null inside for "Mai".
@immutable
class RepeatChoice {
  const new(this.repeat);

  final PetRepeat? repeat;
}

/// "Si ripete": the common choices, or a number of days, weeks, months or
/// years. With [medicine] only the number, as far as a medicine goes.
class RepeatSheet extends StatefulWidget {
  const new({required this.repeat, this.medicine = false, super.key});

  final PetRepeat? repeat;
  final bool medicine;

  /// The choices without a number to write.
  static const common = [
    PetRepeat(1, PetRepeatUnit.month),
    PetRepeat(3, PetRepeatUnit.month),
    PetRepeat(6, PetRepeatUnit.month),
    PetRepeat(1, PetRepeatUnit.year),
  ];

  @override
  State<RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<RepeatSheet> {
  late bool _custom =
      widget.medicine ||
      widget.repeat != null && !RepeatSheet.common.contains(widget.repeat);
  late PetRepeat? _chosen = widget.repeat;
  late PetRepeatUnit _unit = widget.repeat?.unit ?? PetRepeatUnit.month;
  late final _every = TextEditingController(
    // A medicine comes here to write another number than 1.
    text: switch (widget.repeat?.every) {
      null => '2',
      1 when widget.medicine => '2',
      final every => '$every',
    },
  );

  @override
  void dispose() {
    _every.dispose();
    super.dispose();
  }

  int get _most =>
      widget.medicine ? maxMedicineEvery(_unit) : maxPetRepeatEvery;

  /// The number written, when it is one to use.
  int? get _number => switch (int.tryParse(_every.text)) {
    final number? when number >= 1 && number <= _most => number,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final number = _number;
    return InvestmentSheet(
      children: [
        SheetTitle(widget.medicine ? medicineRepeatTitle : repeatTitle),
        if (!widget.medicine)
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final repeat in [null, ...RepeatSheet.common])
                ChoiceChip(
                  label: Text(
                    repeat == null ? neverText : capitalized(repeat.label),
                  ),
                  selected: !_custom && repeat == _chosen,
                  onSelected: (_) => setState(() {
                    _custom = false;
                    _chosen = repeat;
                  }),
                ),
              ChoiceChip(
                label: const Text(customRepeatLabel),
                selected: _custom,
                onSelected: (_) => setState(() => _custom = true),
              ),
            ],
          ),
        if (_custom) ...[
          TextField(
            key: const ValueKey('repeat-every'),
            controller: _every,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: InputDecoration(
              labelText: 'Ogni',
              errorText: number == null ? repeatErrorText(_most) : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          PetCareChips<PetRepeatUnit>(
            values: [
              for (final unit in PetRepeatUnit.values)
                if (!widget.medicine || unit != PetRepeatUnit.year) unit,
            ],
            labelOf: (unit) => number == 1 ? unit.one : unit.many,
            selected: _unit,
            onSelected: (unit) => setState(() => _unit = unit),
          ),
        ],
        FilledButton(
          onPressed: _custom && number == null
              ? null
              : () => Navigator.of(context).pop(
                  RepeatChoice(
                    _custom && number != null
                        ? PetRepeat(number, _unit)
                        : _chosen,
                  ),
                ),
          child: const Text(confirmLabel),
        ),
      ],
    );
  }
}
