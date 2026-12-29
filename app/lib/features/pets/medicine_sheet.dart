import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show capitalized;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show InvestmentSheet;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/features/pets/reminder_sheet.dart' show deleteLabel;
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheet of a medicine (`docs/spec/animali.md`, section 4).
const medicineWhenLabel = 'Quando';
const medicinePeriodLabel = 'Periodo';
const medicineNextLabel = 'Prossima dose';
const medicineNoteLabel = 'Nota';
const medicineSuspendedText = 'Sospesa: nessuna dose e nessun avviso';
const lastDosesTitle = 'Ultime dosi';
const noDosesText = 'Ancora nessuna.';
const dosesNotReadText = 'Non sono riuscito a leggere le dosi.';
const editMedicineLabel = 'Modifica';
const suspendMedicineLabel = 'Sospendi';
const resumeMedicineLabel = 'Riprendi';
const deleteMedicineText =
    'Sparisce con le sue dosi, anche quelle già segnate. Se è solo finita, '
    "modificala e metti l'ultimo giorno.";

/// How the sheet of a medicine closed.
enum MedicineResult { edit, suspended, resumed, deleted }

/// The sheet of [medicine]: how it is given and its last doses, to mark or
/// to undo. The rest closes it.
class MedicineSheet extends ConsumerStatefulWidget {
  const new({required this.pet, required this.medicine, super.key});

  final Pet pet;
  final PetMedicine medicine;

  @override
  ConsumerState<MedicineSheet> createState() => _MedicineSheetState();
}

class _MedicineSheetState extends ConsumerState<MedicineSheet> {
  /// Null while they are read.
  List<PetDose>? _doses;
  bool _notRead = false;
  bool _busy = false;
  String? _error;

  PetMedicine get _medicine => widget.medicine;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    try {
      final doses = await ref
          .read(petCareRepositoryProvider)
          .readLastDoses(_medicine.id, ref.read(wallClockProvider)());
      if (!mounted) return;
      setState(() {
        _notRead = false;
        _doses = doses;
      });
    } on Object {
      if (mounted) setState(() => _notRead = true);
    }
  }

  /// Makes a change; it closes the sheet with [result], or reads the doses
  /// again without one.
  Future<void> _run(
    Future<void> Function(PetCareRepository repository) change, {
    MedicineResult? result,
    String otherwise = petCareNotSaved,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? failure;
    try {
      await change(ref.read(petCareRepositoryProvider));
    } on Object catch (error) {
      failure = petCareFailure(error, otherwise: otherwise);
    }
    if (!mounted) return;
    if (failure == null && result != null) {
      Navigator.of(context).pop(result);
      return;
    }
    // The page under it and the next dose too.
    ref.invalidate(petCareProvider);
    await _read();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure;
    });
  }

  Future<void> _delete() async {
    final sure = await confirmDanger(
      context,
      title: 'Eliminare ${_medicine.name}?',
      text: deleteMedicineText,
      action: deleteLabel,
    );
    if (!sure || !mounted) return;
    await _run(
      (repository) => repository.deleteMedicine(_medicine.id),
      result: MedicineResult.deleted,
      otherwise: petCareNotDeleted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final medicine = _medicine;
    final today = dateOnly(ref.watch(wallClockProvider)());
    final next = ref.watch(petCareProvider).value?.nextDoses[medicine.id];
    final condition = watchConditions(
      ref,
      medicine.petId,
    ).where((condition) => condition.id == medicine.conditionId).firstOrNull;
    return InvestmentSheet(
      children: [
        SheetTitle(medicine.name, subtitle: widget.pet.name),
        EntryGroup(
          children: [
            for (final (title, value) in [
              if (medicine.dose case final dose?) (medicineDoseLabel, dose),
              (medicineWhenLabel, capitalized(medicineWhenText(medicine))),
              (
                medicinePeriodLabel,
                medicine.suspended
                    ? medicineSuspendedText
                    : medicineWholePeriodText(medicine),
              ),
              if (next != null && medicine.repeat != everyDay)
                (
                  medicineNextLabel,
                  next == today ? 'Oggi' : formatItalianDate(next),
                ),
              if (condition != null) (conditionLabel, condition.name),
              if (medicine.note case final note?) (medicineNoteLabel, note),
            ])
              PetCareEntry(
                title: title,
                value: value,
                strongValue: true,
                onTap: null,
              ),
          ],
        ),
        const PetCareSection(lastDosesTitle),
        if (_notRead)
          const SheetError(dosesNotReadText)
        else if (_doses == null)
          const Padding(
            padding: EdgeInsets.all(AppSpacing.md),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_doses!.isEmpty)
          const PetCareQuiet(noDosesText)
        else
          EntryGroup(
            children: [
              for (final dose in _doses!)
                PetCareEntry(
                  key: ValueKey('dose-${isoDate(dose.date)}-${dose.time}'),
                  title: '${_dayText(dose.date, today)} alle ${dose.time}',
                  value: doseGivenText(dose),
                  onTap: null,
                  wideTrailing: true,
                  trailing: TextButton(
                    onPressed: _busy ? null : () => unawaited(_toggle(dose)),
                    child: Text(dose.given ? undoLabel : doneLabel),
                  ),
                ),
            ],
          ),
        if (_error case final error?) SheetError(error),
        FilledButton(
          key: const ValueKey('medicine-edit'),
          onPressed: _busy
              ? null
              : () => Navigator.of(context).pop(MedicineResult.edit),
          child: const Text(editMedicineLabel),
        ),
        if (!medicine.isOver(today))
          TextButton(
            onPressed: _busy
                ? null
                : () => unawaited(
                    _run(
                      (repository) => repository.suspendMedicine(
                        medicine,
                        suspended: !medicine.suspended,
                      ),
                      result: medicine.suspended
                          ? MedicineResult.resumed
                          : MedicineResult.suspended,
                    ),
                  ),
            child: Text(
              medicine.suspended ? resumeMedicineLabel : suspendMedicineLabel,
            ),
          ),
        TextButton(
          key: const ValueKey('pet-care-delete'),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          onPressed: _busy ? null : () => unawaited(_delete()),
          child: const Text(deleteLabel),
        ),
      ],
    );
  }

  Future<void> _toggle(PetDose dose) => _run(
    (repository) => switch (dose.id) {
      final id? => repository.undoDose(id),
      null => repository.giveDose(dose, const Uuid().v4()),
    },
  );

  static String _dayText(DateTime date, DateTime today) => switch (daysBetween(
    date,
    today,
  )) {
    0 => 'Oggi',
    1 => 'Ieri',
    _ => date.year == today.year ? dayMonth(date) : pastDayText(date, today),
  };
}
