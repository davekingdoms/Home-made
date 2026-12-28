import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show DayField, FieldPair, InvestmentSheet;
import 'package:homemade/features/finance/manual_entry/entry_sheets.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/reminder_sheet.dart' show saveLabel;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheet of a condition (`docs/spec/animali.md`, section 4).
const newConditionTitle = 'Nuova patologia';
const conditionStartLabel = 'Dal';
const conditionResolvedLabel = 'Risolta il';
const conditionResolvedError =
    "Il giorno in cui è risolta viene dopo l'inizio.";
const conditionLabel = 'Patologia';
const noConditionText = 'Nessuna';

/// The sheet of [condition], or of a new one of [pet]: name, since when,
/// when it was resolved and note. It saves by itself and closes with the
/// message to show; a failure stays in the sheet.
class ConditionSheet extends ConsumerStatefulWidget {
  const new({required this.pet, this.condition, super.key});

  final Pet pet;

  /// Null for a new one.
  final PetCondition? condition;

  @override
  ConsumerState<ConditionSheet> createState() => _ConditionSheetState();
}

class _ConditionSheetState extends ConsumerState<ConditionSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());

  /// The same id when the save goes again: never two conditions.
  late final String _id = widget.condition?.id ?? const Uuid().v4();
  late final _name = TextEditingController(text: widget.condition?.name);
  late final _note = TextEditingController(text: widget.condition?.note);
  late DateTime? _start = widget.condition?.start;
  late DateTime? _resolved = widget.condition?.resolved;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Whether it is resolved before it starts.
  bool get _wrongDays => switch ((_start, _resolved)) {
    (final start?, final resolved?) => resolved.isBefore(start),
    _ => false,
  };

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(petCareRepositoryProvider)
          .saveCondition(
            PetCondition(
              id: _id,
              petId: widget.pet.id,
              name: _name.text.trim(),
              start: _start,
              resolved: _resolved,
              note: textOrNull(_note.text),
              version: widget.condition?.version,
            ),
          );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = petCareFailure(error);
      });
      return;
    }
    if (mounted) Navigator.of(context).pop('Patologia salvata');
  }

  @override
  Widget build(BuildContext context) => InvestmentSheet(
    children: [
      SheetTitle(
        widget.condition?.name ?? newConditionTitle,
        subtitle: widget.pet.name,
      ),
      PetCareNameField(
        controller: _name,
        enabled: !_busy,
        onChanged: () => setState(() {}),
      ),
      FieldPair(
        DayField(
          label: conditionStartLabel,
          date: _start,
          today: _today,
          onChanged: _busy ? null : (date) => setState(() => _start = date),
          onCleared: _busy ? null : () => setState(() => _start = null),
        ),
        DayField(
          label: conditionResolvedLabel,
          date: _resolved,
          today: _today,
          onChanged: _busy ? null : (date) => setState(() => _resolved = date),
          onCleared: _busy ? null : () => setState(() => _resolved = null),
        ),
      ),
      PetCareNoteField(controller: _note, enabled: !_busy),
      if (_wrongDays) const SheetError(conditionResolvedError),
      if (_error case final error?) SheetError(error),
      FilledButton(
        key: const ValueKey('pet-care-save'),
        onPressed: _busy || _wrongDays || _name.text.trim().isEmpty
            ? null
            : () => unawaited(_save()),
        child: const Text(saveLabel),
      ),
    ],
  );
}

/// The conditions of [petId], for [ConditionField].
List<PetCondition> watchConditions(WidgetRef ref, String petId) => [
  for (final condition
      in ref.watch(petCareProvider).value?.conditions ?? const <PetCondition>[])
    if (condition.petId == petId) condition,
];

/// "Patologia" in the sheets of a reminder and of a thing done: the choice
/// among [conditions], shown only with one at least.
class ConditionField extends StatelessWidget {
  const new({
    required this.conditions,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final List<PetCondition> conditions;

  /// The id of the condition; null for none.
  final String? selected;

  /// Null while saving.
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final chosen = conditions
        .where((condition) => condition.id == selected)
        .firstOrNull;
    return EntryGroup(
      children: [
        PetCareEntry(
          icon: Symbols.chevron_right_rounded,
          title: conditionLabel,
          value: chosen?.name ?? noConditionText,
          onTap: switch (onChanged) {
            null => null,
            final onChanged => () async {
              // The keyboard does not come back when the choice closes.
              FocusManager.instance.primaryFocus?.unfocus();
              final id = await showChoiceSheet(
                context,
                title: conditionLabel,
                selected: chosen?.id ?? '',
                options: [
                  const SheetOption(id: '', name: noConditionText),
                  for (final condition in conditions)
                    SheetOption(id: condition.id, name: condition.name),
                ],
              );
              if (id != null && context.mounted) {
                onChanged(id.isEmpty ? null : id);
              }
            },
          },
        ),
      ],
    );
  }
}
