import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/condition_sheet.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_actions.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/features/pets/pet_screen.dart';
import 'package:homemade/features/pets/reminder_sheet.dart' show deleteLabel;
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of M3 (`docs/spec/animali.md`, section 4).
const conditionGoneText = "Questa patologia non c'è più.";
const backToPetLabel = "Torna all'animale";
const conditionStateLabel = 'Stato';
const conditionNoteLabel = 'Nota';
const resolveLabel = 'Segna come risolta';
const reopenLabel = 'Riapri';
const conditionHistoryTitle = 'Cronologia';
const noConditionHistoryText =
    'Ancora niente. Aggiungi qui le visite e le operazioni, o collegale dal '
    'loro foglio.';
const deleteConditionText =
    'Sparisce dalla scheda. Le medicine, i promemoria e lo storico collegati '
    'restano.';

/// The page of a condition of an animal (M3): its state, its medicines,
/// its reminders and its history.
class ConditionScreen extends ConsumerStatefulWidget {
  const new({required this.petId, required this.conditionId, super.key});

  final String petId;
  final String conditionId;

  @override
  ConsumerState<ConditionScreen> createState() => _ConditionScreenState();
}

class _ConditionScreenState extends ConsumerState<ConditionScreen>
    with PetCareActions {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider does not change while building. From
    // a link the pages under it are already reading.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ref.read(petCareProvider).isLoading) unawaited(refresh());
    });
  }

  /// Marks [condition] as resolved today, or going on again.
  Future<void> _resolve(PetCondition condition) async {
    final resolves = condition.resolved == null;
    // Another phone may already be in tomorrow.
    final start = condition.start;
    final day = start != null && start.isAfter(today) ? start : today;
    setState(() => _busy = true);
    var text = resolves ? 'Segnata come risolta' : 'Di nuovo in corso';
    try {
      await ref
          .read(petCareRepositoryProvider)
          .saveCondition(condition.resolvedOn(resolves ? day : null));
    } on Object catch (error) {
      text = petCareFailure(error);
    }
    if (!mounted) return;
    say(text);
    // With the new version, for the next change.
    await refresh();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete(PetCondition condition) async {
    final sure = await confirmDanger(
      context,
      title: 'Eliminare ${condition.name}?',
      text: deleteConditionText,
      action: deleteLabel,
    );
    if (!sure || !mounted) return;
    try {
      await ref.read(petCareRepositoryProvider).deleteCondition(condition.id);
    } on Object catch (error) {
      if (mounted) say(petCareFailure(error, otherwise: petCareNotDeleted));
      return;
    }
    if (!mounted) return;
    say('Patologia eliminata');
    unawaited(refresh());
    context.go(petPath(widget.petId));
  }

  @override
  Widget build(BuildContext context) {
    final reading = PetCareReading.of(ref);
    final pets = reading.pets;
    final care = reading.care;
    final pet = pets?.where((pet) => pet.id == widget.petId).firstOrNull;
    final condition = care?.conditions
        .where(
          (condition) =>
              condition.id == widget.conditionId && condition.petId == pet?.id,
        )
        .firstOrNull;
    final offline = reading.offline;
    return Scaffold(
      appBar: AppBar(
        title: Text(condition?.name ?? screenByCode('M3').title, maxLines: 2),
        actions: [
          if (offline) const FinanceStatusChip(offlineText),
          if (pet != null && condition != null)
            PopupMenuButton<VoidCallback>(
              enabled: !offline && !_busy,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => unawaited(openCondition(pet, condition)),
                  child: const Text(editPetLabel),
                ),
                PopupMenuItem(
                  value: () => unawaited(_delete(condition)),
                  child: const Text(deleteLabel),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: pet == null || condition == null
          ? null
          : FloatingActionButton(
              tooltip: addPetCareTooltip,
              onPressed: () => offline
                  ? say(needsConnection)
                  : unawaited(add([pet], conditionId: condition.id)),
              child: const Icon(Symbols.add_rounded),
            ),
      body: PetCareBody(
        onRefresh: refresh,
        children: pets == null || care == null
            ? [PetCareMissing(reading: reading, onRetry: refresh)]
            : pet == null || condition == null
            ? [
                AnalysisMessage(
                  icon: Symbols.healing_rounded,
                  title: pet == null ? petGoneText : conditionGoneText,
                  action: FilledButton(
                    onPressed: () =>
                        context.go(pet == null ? petCarePath : petPath(pet.id)),
                    child: Text(pet == null ? backToPetsLabel : backToPetLabel),
                  ),
                ),
              ]
            : _content(pet, condition, care, offline),
      ),
    );
  }

  List<Widget> _content(
    Pet pet,
    PetCondition condition,
    PetCare care,
    bool offline,
  ) {
    final theme = Theme.of(context);
    final today = dateOnly(ref.watch(wallClockProvider)());
    final reminders = [
      for (final reminder in care.reminders)
        if (reminder.conditionId == condition.id) reminder,
    ];
    final medicines = [
      for (final medicine in care.medicines)
        if (medicine.conditionId == condition.id) medicine,
    ];
    // The things done and the medicines that are over, from the last.
    final history = <(DateTime, Widget)>[
      for (final event in care.events)
        if (event.conditionId == condition.id)
          (
            event.date,
            PetEventRow(
              key: ValueKey('event-${event.id}'),
              event: event,
              today: today,
              onOpen: offline
                  ? null
                  : () => unawaited(openEvent([pet], event: event)),
            ),
          ),
      for (final medicine in medicines)
        if (medicine.isOver(today))
          (
            medicine.end!,
            PetCareRow(
              key: ValueKey('medicine-${medicine.id}'),
              icon: Symbols.pill_rounded,
              title: medicine.name,
              subtitle: medicineOverText(medicine, today),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xxs,
                vertical: AppSpacing.xs,
              ),
              onTap: offline
                  ? null
                  : () => unawaited(openMedicine(pet, medicine)),
            ),
          ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final still = offline || _busy;
    final edit = still ? null : () => unawaited(openCondition(pet, condition));
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Text(
          pet.name,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      EntryGroup(
        children: [
          PetCareEntry(
            title: conditionStateLabel,
            value: switch (condition.resolved) {
              final day? => 'Risolta · ${pastDayText(day, today)}',
              null => 'In corso',
            },
            strongValue: true,
            onTap: edit,
            wideTrailing: true,
            trailing: TextButton(
              onPressed: still ? null : () => unawaited(_resolve(condition)),
              child: Text(
                condition.resolved == null ? resolveLabel : reopenLabel,
              ),
            ),
          ),
          PetCareEntry(
            title: conditionStartLabel,
            value: switch (condition.start) {
              final date? => formatItalianDate(date),
              null => missingDetailText,
            },
            strongValue: true,
            onTap: edit,
          ),
          PetCareEntry(
            title: conditionNoteLabel,
            value: condition.note ?? missingDetailText,
            strongValue: true,
            onTap: edit,
          ),
        ],
      ),
      PetCareCard(
        title: medicinesTitle,
        children: [
          for (final medicine in medicines)
            if (!medicine.isOver(today))
              MedicineRow(
                key: ValueKey('medicine-${medicine.id}'),
                medicine: medicine,
                today: today,
                next: care.nextDoses[medicine.id],
                onOpen: offline
                    ? null
                    : () => unawaited(openMedicine(pet, medicine)),
              ),
          PetCareAdd(
            addMedicineLabel,
            onPressed: offline
                ? null
                : () => unawaited(editMedicine(pet, conditionId: condition.id)),
          ),
        ],
      ),
      if (reminders.isNotEmpty)
        PetCareCard(
          title: petRemindersTitle,
          children: [
            for (final reminder in reminders)
              ReminderRow(
                key: ValueKey('reminder-${reminder.id}'),
                reminder: reminder,
                today: today,
                onOpen: offline
                    ? null
                    : () => unawaited(openReminder([pet], reminder: reminder)),
                onDone: offline
                    ? null
                    : () => unawaited(markDone(reminder, pet)),
              ),
          ],
        ),
      const PetCareSection(conditionHistoryTitle),
      if (history.isEmpty)
        const PetCareQuiet(noConditionHistoryText)
      else
        Column(children: [for (final (_, row) in history) row]),
    ];
  }
}
