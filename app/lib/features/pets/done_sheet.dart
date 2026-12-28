import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonthYear;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show DayField, InvestmentNote, InvestmentSheet;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheet "Fatto" (`docs/spec/animali.md`, section 4).
const doneOnLabel = 'Fatto il';
const nextLabel = 'Il prossimo';
const stopsText = 'Spento, il promemoria finisce qui';
const nextUnknownText = 'Si calcola quando salvi';

/// "Un mese dal giorno in cui l'hai fatto. Puoi cambiare la data.".
String nextNote(PetRepeat repeat) =>
    "${repeat.span} dal giorno in cui l'hai fatto. Puoi cambiare la data.";

/// What the sheet wrote: the thing done, to undo it, and the next date when
/// the reminder goes on.
@immutable
class DoneResult {
  const new({required this.eventId, this.next});

  final String eventId;
  final DateTime? next;
}

/// "Fatto" of [reminder] of [pet]: the day, a note and, when it repeats,
/// the next date. The database computes that date; one chosen by hand wins.
/// It saves by itself; a failure stays in the sheet.
class DoneSheet extends ConsumerStatefulWidget {
  const new({required this.reminder, required this.pet, super.key});

  final PetReminder reminder;
  final Pet pet;

  @override
  ConsumerState<DoneSheet> createState() => _DoneSheetState();
}

class _DoneSheetState extends ConsumerState<DoneSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());

  /// The same id when the same save goes again: never two things done.
  /// With other values a new one, so that the database does not take it for
  /// the first and refuses it when that one went through.
  String _eventId = const Uuid().v4();
  Object? _sent;
  final _note = TextEditingController();
  late DateTime _doneOn = _today;
  bool _goesOn = true;

  /// The date of the database for [_doneOn]; null until it is known.
  DateTime? _computed;

  /// The date chosen by hand.
  DateTime? _chosen;

  bool _busy = false;
  String? _error;

  PetRepeat? get _repeat => widget.reminder.repeat;

  DateTime? get _next => _chosen ?? _computed;

  @override
  void initState() {
    super.initState();
    unawaited(_compute());
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _compute() async {
    final repeat = _repeat;
    if (repeat == null) return;
    final doneOn = _doneOn;
    DateTime? next;
    try {
      next = await ref
          .read(petCareRepositoryProvider)
          .nextDueDate(doneOn, repeat);
    } on Object catch (error) {
      // It is computed again when it saves.
      petCareFailure(error);
    }
    if (mounted && doneOn == _doneOn) setState(() => _computed = next);
  }

  void _changeDay(DateTime day) {
    setState(() {
      _doneOn = day;
      _computed = null;
      if (_chosen case final chosen? when !chosen.isAfter(day)) _chosen = null;
      _error = null;
    });
    unawaited(_compute());
  }

  Future<void> _chooseNext() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final first = DateTime(_doneOn.year, _doneOn.month, _doneOn.day + 1);
    final next = _next;
    final picked = await showDatePicker(
      context: context,
      initialDate: next == null || next.isBefore(first) ? first : next,
      firstDate: first,
      // 365 years, the longest repetition.
      lastDate: DateTime(_doneOn.year + maxPetRepeatEvery + 1),
    );
    if (picked != null && mounted) setState(() => _chosen = dateOnly(picked));
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final goesOn = _repeat != null && _goesOn;
    final sending = (
      _doneOn,
      textOrNull(_note.text),
      goesOn,
      goesOn ? _chosen : null,
    );
    if (_sent != null && _sent != sending) _eventId = const Uuid().v4();
    _sent = sending;
    try {
      await ref
          .read(petCareRepositoryProvider)
          .complete(
            widget.reminder,
            eventId: _eventId,
            doneOn: _doneOn,
            note: textOrNull(_note.text),
            nextDueDate: goesOn ? _chosen : null,
            stop: _repeat != null && !_goesOn,
          );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = petCareFailure(error);
      });
      return;
    }
    if (mounted) {
      Navigator.of(context)
          .pop(DoneResult(eventId: _eventId, next: goesOn ? _next : null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reminder = widget.reminder;
    final repeat = _repeat;
    final due = formatItalianDayInYear(reminder.dueDate, _today);
    final article = const {8, 11}.contains(reminder.dueDate.day) ? "l'" : 'il ';
    return InvestmentSheet(
      children: [
        SheetTitle(
          reminder.name,
          subtitle:
              '${widget.pet.name} · '
              '${reminder.daysFrom(_today) < 0 ? 'era' : 'è'} per $article$due',
        ),
        DayField(
          label: doneOnLabel,
          date: _doneOn,
          today: _today,
          onChanged: _busy ? null : _changeDay,
        ),
        PetCareNoteField(controller: _note, enabled: !_busy),
        if (repeat != null) ...[
          EntryGroup(
            children: [
              DetailSwitch(
                icon: Symbols.repeat_rounded,
                title: 'Si ripete ${repeat.label}',
                note: stopsText,
                value: _goesOn,
                onChanged: _busy ? null : (on) => setState(() => _goesOn = on),
              ),
              if (_goesOn)
                PetCareEntry(
                  key: const ValueKey('done-next'),
                  title: nextLabel,
                  value: switch (_next) {
                    final next? => dayMonthYear(next),
                    null => nextUnknownText,
                  },
                  strongValue: true,
                  icon: Symbols.calendar_today_rounded,
                  onTap: _busy ? null : () => unawaited(_chooseNext()),
                ),
            ],
          ),
          if (_goesOn) InvestmentNote(nextNote(repeat)),
        ],
        if (_error case final error?) SheetError(error),
        FilledButton(
          key: const ValueKey('pet-care-done'),
          onPressed: _busy ? null : () => unawaited(_save()),
          child: const Text(doneLabel),
        ),
      ],
    );
  }
}
