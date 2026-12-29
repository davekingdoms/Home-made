import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show capitalized;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show DayField, FieldPair, InvestmentSheet;
import 'package:homemade/features/finance/manual_entry/entry_sheets.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/medicine_sheet.dart'
    show medicinePeriodLabel;
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/features/pets/reminder_sheet.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheet to write a medicine (`docs/spec/animali.md`, section
/// 4).
const newMedicineTitle = 'Nuova medicina';
const doseTimesLabel = 'A che ora';
const addDoseTimeLabel = 'Orario';
const removeDoseTimeTooltip = "Togli l'orario";
const medicineFirstLabel = 'Prima dose';
const medicineFromLabel = 'Dal';
const medicineUntilLabel = 'Al';
const medicineDaysLabel = 'Per quanti giorni';
const fromMonthLabel = 'Da';
const toMonthLabel = 'A';
const doseNoticeTitle = "Avvisa all'ora della dose";
const doseNoticeNote = "Tutti i membri, se nessuno l'ha già segnata";
const medicinePeriodError = "L'ultimo giorno viene dopo il primo.";

/// The period of a medicine.
enum MedicinePeriod {
  always('Sempre'),
  dates('Dal … al …'),
  months('Certi mesi');

  new(this.label);

  final String label;
}

/// The sheet of [medicine], or of a new one of [pet]: name, dose, how often
/// and at what time, period, notice, condition and note. It saves by itself
/// and closes with the message to show; a failure stays in the sheet.
class MedicineFormSheet extends ConsumerStatefulWidget {
  const new({required this.pet, this.medicine, this.conditionId, super.key});

  final Pet pet;

  /// Null for a new one.
  final PetMedicine? medicine;

  /// The first condition of a new one.
  final String? conditionId;

  /// The repetitions without a number to write.
  static const List<PetRepeat> common = [
    everyDay,
    PetRepeat(1, PetRepeatUnit.week),
    PetRepeat(1, PetRepeatUnit.month),
  ];

  @override
  ConsumerState<MedicineFormSheet> createState() => _MedicineFormSheetState();
}

class _MedicineFormSheetState extends ConsumerState<MedicineFormSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());

  /// The same id when the save goes again: never two medicines.
  late final String _id = widget.medicine?.id ?? const Uuid().v4();
  late final _name = TextEditingController(text: widget.medicine?.name);
  late final _dose = TextEditingController(text: widget.medicine?.dose);
  late final _note = TextEditingController(text: widget.medicine?.note);
  late PetRepeat _repeat = widget.medicine?.repeat ?? everyDay;
  late List<String> _times = widget.medicine?.times ?? const ['08:00'];
  late MedicinePeriod _period = switch (widget.medicine) {
    PetMedicine(end: _?) => MedicinePeriod.dates,
    PetMedicine(fromMonth: _?) => MedicinePeriod.months,
    _ => MedicinePeriod.always,
  };
  late DateTime _start = widget.medicine?.start ?? _today;
  late DateTime? _end = widget.medicine?.end;
  late final _days = TextEditingController(text: _daysText);
  late int _fromMonth = widget.medicine?.fromMonth ?? _today.month;
  late int _toMonth = widget.medicine?.toMonth ?? _today.month;
  late bool _notify = widget.medicine?.notify ?? true;
  late String? _conditionId = widget.medicine == null
      ? widget.conditionId
      : widget.medicine!.conditionId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _dose.dispose();
    _note.dispose();
    _days.dispose();
    super.dispose();
  }

  // The keyboard does not come back when a choice closes.
  void _closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  /// Another repetition than every day has one time.
  void _setRepeat(PetRepeat repeat) => setState(() {
    _repeat = repeat;
    if (repeat != everyDay) _times = [_times.first];
  });

  Future<void> _chooseRepeat() async {
    _closeKeyboard();
    final choice = await showDetailSheet<RepeatChoice>(
      context,
      (_) => RepeatSheet(repeat: _repeat, medicine: true),
    );
    if (choice?.repeat case final repeat? when mounted) _setRepeat(repeat);
  }

  /// Asks a time, in place of [old] or one more.
  Future<void> _chooseTime([String? old]) async {
    _closeKeyboard();
    final time = await askTime(context, old);
    if (time == null || time.isEmpty || !mounted) return;
    setState(() {
      _times = {
        for (final other in _times)
          if (other != old) other,
        time,
      }.toList()..sort();
    });
  }

  Future<void> _chooseMonth({required bool from}) async {
    _closeKeyboard();
    final id = await showChoiceSheet(
      context,
      title: from ? fromMonthLabel : toMonthLabel,
      selected: '${from ? _fromMonth : _toMonth}',
      options: [
        for (var month = 1; month <= 12; month++)
          SheetOption(id: '$month', name: _monthName(month)),
      ],
    );
    if (id == null || !mounted) return;
    setState(() {
      if (from) {
        _fromMonth = int.parse(id);
      } else {
        _toMonth = int.parse(id);
      }
    });
  }

  static String _monthName(int month) =>
      capitalized(italianMonth(DateTime(2000, month)));

  /// How many days the period has, with its first and its last.
  String get _daysText => switch (_end) {
    final end? when !end.isBefore(_start) => '${daysBetween(_start, end) + 1}',
    _ => '',
  };

  /// The last day after as many days as written; none without a number.
  void _setDays() {
    final days = int.tryParse(_days.text) ?? 0;
    setState(
      () => _end = days == 0
          ? null
          : DateTime(_start.year, _start.month, _start.day + days - 1),
    );
  }

  /// Another first day: a period keeps its length.
  void _setStart(DateTime date) {
    _start = date;
    _setDays();
  }

  void _setEnd(DateTime date) => setState(() {
    _end = date;
    _days.text = _daysText;
  });

  /// Whether the period ends before it starts, or has no end yet.
  bool get _wrongDays =>
      _period == MedicinePeriod.dates && (_end?.isBefore(_start) ?? false);
  bool get _noEnd => _period == MedicinePeriod.dates && _end == null;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final months = _period == MedicinePeriod.months;
    try {
      await ref
          .read(petCareRepositoryProvider)
          .saveMedicine(
            PetMedicine(
              id: _id,
              petId: widget.pet.id,
              conditionId: _conditionId,
              name: _name.text.trim(),
              dose: textOrNull(_dose.text),
              times: _times,
              repeat: _repeat,
              start: _start,
              end: _period == MedicinePeriod.dates ? _end : null,
              fromMonth: months ? _fromMonth : null,
              toMonth: months ? _toMonth : null,
              suspended: widget.medicine?.suspended ?? false,
              notify: _notify,
              note: textOrNull(_note.text),
              version: widget.medicine?.version,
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
    if (mounted) Navigator.of(context).pop('Medicina salvata');
  }

  @override
  Widget build(BuildContext context) {
    final daily = _repeat == everyDay;
    final conditions = watchConditions(ref, widget.pet.id);
    final custom = !MedicineFormSheet.common.contains(_repeat);
    final startField = DayField(
      label: daily ? medicineFromLabel : medicineFirstLabel,
      date: _start,
      today: _today,
      last: DateTime(_today.year + 5, 12, 31),
      onChanged: _busy ? null : _setStart,
    );
    return InvestmentSheet(
      children: [
        SheetTitle(
          widget.medicine?.name ?? newMedicineTitle,
          subtitle: widget.pet.name,
        ),
        PetCareNameField(
          controller: _name,
          enabled: !_busy,
          onChanged: () => setState(() {}),
        ),
        TextField(
          key: const ValueKey('medicine-dose'),
          controller: _dose,
          enabled: !_busy,
          maxLength: maxPetCareNameLength,
          decoration: const InputDecoration(
            labelText: medicineDoseLabel,
            hintText: 'Per esempio 5 ml o 1 compressa',
            counterText: '',
          ),
        ),
        _Labelled(
          medicineRepeatTitle,
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final repeat in MedicineFormSheet.common)
                ChoiceChip(
                  label: Text(capitalized(repeat.label)),
                  selected: repeat == _repeat,
                  onSelected: _busy ? null : (_) => _setRepeat(repeat),
                ),
              ChoiceChip(
                label: Text(
                  custom ? capitalized(_repeat.label) : customRepeatLabel,
                ),
                selected: custom,
                onSelected: _busy ? null : (_) => unawaited(_chooseRepeat()),
              ),
            ],
          ),
        ),
        _Labelled(
          doseTimesLabel,
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final time in _times)
                InputChip(
                  avatar: const Icon(Symbols.schedule_rounded),
                  label: Text(time),
                  onPressed: _busy ? null : () => unawaited(_chooseTime(time)),
                  deleteButtonTooltipMessage: removeDoseTimeTooltip,
                  onDeleted: _busy || _times.length == 1
                      ? null
                      : () => setState(
                          () => _times = [
                            for (final other in _times)
                              if (other != time) other,
                          ],
                        ),
                ),
              if (daily && _times.length < maxDoseTimes)
                ActionChip(
                  avatar: const Icon(Symbols.add_rounded),
                  label: const Text(addDoseTimeLabel),
                  onPressed: _busy ? null : () => unawaited(_chooseTime()),
                ),
            ],
          ),
        ),
        PetCareChoice<MedicinePeriod>(
          label: medicinePeriodLabel,
          values: MedicinePeriod.values,
          labelOf: (period) => period.label,
          selected: _period,
          onSelected: _busy
              ? null
              : (period) => setState(() => _period = period),
        ),
        if (_period == MedicinePeriod.dates) ...[
          FieldPair(
            startField,
            DayField(
              label: medicineUntilLabel,
              date: _end,
              today: _today,
              first: _start,
              last: DateTime(_start.year + 5, 12, 31),
              onChanged: _busy ? null : _setEnd,
            ),
          ),
          TextField(
            key: const ValueKey('medicine-days'),
            controller: _days,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: const InputDecoration(labelText: medicineDaysLabel),
            onChanged: (_) => _setDays(),
          ),
        ] else ...[
          if (_period == MedicinePeriod.months)
            EntryGroup(
              children: [
                for (final from in [true, false])
                  PetCareEntry(
                    title: from ? fromMonthLabel : toMonthLabel,
                    value: _monthName(from ? _fromMonth : _toMonth),
                    icon: Symbols.chevron_right_rounded,
                    onTap: _busy
                        ? null
                        : () => unawaited(_chooseMonth(from: from)),
                  ),
              ],
            ),
          startField,
        ],
        EntryGroup(
          children: [
            DetailSwitch(
              icon: Symbols.notifications_rounded,
              title: doseNoticeTitle,
              note: doseNoticeNote,
              value: _notify,
              onChanged: _busy ? null : (on) => setState(() => _notify = on),
            ),
          ],
        ),
        if (conditions.isNotEmpty)
          ConditionField(
            conditions: conditions,
            selected: _conditionId,
            onChanged: _busy ? null : (id) => setState(() => _conditionId = id),
          ),
        PetCareNoteField(controller: _note, enabled: !_busy),
        if (_wrongDays) const SheetError(medicinePeriodError),
        if (_error case final error?) SheetError(error),
        FilledButton(
          key: const ValueKey('pet-care-save'),
          onPressed: _busy || _wrongDays || _noEnd || _name.text.trim().isEmpty
              ? null
              : () => unawaited(_save()),
          child: const Text(saveLabel),
        ),
      ],
    );
  }
}

/// [child] under its name.
class _Labelled extends StatelessWidget {
  const new(this.label, {required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        child,
      ],
    );
  }
}
