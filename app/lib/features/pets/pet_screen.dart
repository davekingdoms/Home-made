import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/links/link_opener.dart';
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
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_actions.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:homemade/features/pets/pet_details_sheet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/pets/reminder_sheet.dart' show deleteLabel;
import 'package:homemade/features/settings/pet_sheet.dart'
    show deletePetWithCareText;
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of M2 (`docs/spec/animali.md`, section 4).
const petGoneText = "Questo animale non c'è più.";
const backToPetsLabel = 'Torna agli animali';
const editPetLabel = 'Modifica';
const petRemindersTitle = 'Promemoria';
const historyTitle = 'Storico';
const noRemindersText = 'Nessun promemoria.';
const noHistoryText = 'Ancora niente nello storico.';
const noHistoryOfKindText = 'Niente di questo tipo.';
const vetLabel = 'Veterinario';
const callVetTooltip = 'Chiama il veterinario';
const lastHeatLabel = 'Ultimo calore';
const nextHeatLabel = 'Prossimo calore (stima)';
const missingDetailText = 'Aggiungi';

/// The chips of the history; "Altro" has the antiparasitics and the heats
/// too.
enum HistoryFilter {
  all('Tutto', PetCareKind.values),
  vaccines('Vaccini', [PetCareKind.vaccine]),
  visits('Visite', [PetCareKind.visit]),
  surgeries('Operazioni', [PetCareKind.surgery]),
  other('Altro', [PetCareKind.parasite, PetCareKind.heat, PetCareKind.other]);

  new(this.label, this.kinds);

  final String label;
  final List<PetCareKind> kinds;
}

/// The microchip in groups of three digits.
String microchipText(String digits) =>
    digits.replaceAllMapped(RegExp(r'\d{3}(?=\d)'), (group) => '${group[0]} ');

/// The page of an animal (M2): its details, its reminders and its history.
class PetScreen extends ConsumerStatefulWidget {
  const new({required this.petId, super.key});

  final String petId;

  @override
  ConsumerState<PetScreen> createState() => _PetScreenState();
}

class _PetScreenState extends ConsumerState<PetScreen> with PetCareActions {
  HistoryFilter _filter = HistoryFilter.all;

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider does not change while building. From
    // a link M1 under it is already reading.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ref.read(petCareProvider).isLoading) unawaited(refresh());
    });
  }

  Future<void> _delete(Pet pet) async {
    final sure = await confirmDanger(
      context,
      title: 'Eliminare ${pet.name}?',
      text: deletePetWithCareText,
      action: deleteLabel,
    );
    if (!sure || !mounted) return;
    try {
      await ref.read(petsRepositoryProvider).delete(pet.id);
    } on Object catch (error) {
      if (mounted) say(petCareFailure(error, otherwise: petCareNotDeleted));
      return;
    }
    if (!mounted) return;
    say('Animale eliminato');
    unawaited(refresh());
    context.go(petCarePath);
  }

  Future<void> _openDetails(Pet pet) async {
    final saved = await showDetailSheet<bool>(
      context,
      (_) => PetDetailsSheet(pet: pet),
    );
    if (!mounted) return;
    unawaited(refresh());
    if (saved ?? false) say('Dati salvati');
  }

  @override
  Widget build(BuildContext context) {
    final reading = PetCareReading.of(ref);
    final pets = reading.pets;
    final care = reading.care;
    final pet = pets?.where((pet) => pet.id == widget.petId).firstOrNull;
    final offline = reading.offline;
    final enabled = pet != null && care != null && !offline;
    return Scaffold(
      appBar: AppBar(
        title: Text(pet?.name ?? screenByCode('M1').title, maxLines: 2),
        actions: [
          if (offline) const FinanceStatusChip(offlineText),
          if (pet != null)
            PopupMenuButton<VoidCallback>(
              enabled: enabled,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => unawaited(openPet(pets!, pet)),
                  child: const Text(editPetLabel),
                ),
                PopupMenuItem(
                  value: () => unawaited(_delete(pet)),
                  child: const Text(deleteLabel),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: pet == null || care == null
          ? null
          : FloatingActionButton(
              tooltip: addPetCareTooltip,
              onPressed: () =>
                  offline ? say(needsConnection) : unawaited(add([pet])),
              child: const Icon(Symbols.add_rounded),
            ),
      body: PetCareBody(
        onRefresh: refresh,
        children: pets == null || care == null
            ? [PetCareMissing(reading: reading, onRetry: refresh)]
            : pet == null
            ? [
                AnalysisMessage(
                  icon: Symbols.pets_rounded,
                  title: petGoneText,
                  action: FilledButton(
                    onPressed: () => context.go(petCarePath),
                    child: const Text(backToPetsLabel),
                  ),
                ),
              ]
            : _content(pet, care, offline),
      ),
    );
  }

  List<Widget> _content(Pet pet, PetCare care, bool offline) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final today = dateOnly(ref.watch(wallClockProvider)());
    final details = pet.details;
    final reminders = [
      for (final reminder in care.reminders)
        if (reminder.petId == pet.id) reminder,
    ];
    final history = [
      for (final event in care.events)
        if (event.petId == pet.id) event,
    ];
    final shown = [
      for (final event in history)
        if (_filter.kinds.contains(event.kind)) event,
    ];
    // The history starts from the last.
    final heat = history
        .where((event) => event.kind == PetCareKind.heat)
        .firstOrNull;
    final phone = details.vetPhone;
    final openDetails = offline ? null : () => unawaited(_openDetails(pet));
    Widget quiet(String text) => Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(color: variant),
      ),
    );
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Text(
          pet.describedOn(today),
          style: theme.textTheme.bodyMedium?.copyWith(color: variant),
        ),
      ),
      EntryGroup(
        children: [
          PetCareEntry(
            title: details.sex?.neuteredLabel ?? sexLabel,
            value: details.sex == null
                ? missingDetailText
                : neuteredText(details.neutered),
            strongValue: true,
            onTap: openDetails,
          ),
          if (details.hasHeats)
            PetCareEntry(
              title: lastHeatLabel,
              value: switch (heat) {
                final heat? =>
                  '${pastDayText(heat.date, today)}, '
                      '${agoText(heat.date, today)}',
                null => missingDetailText,
              },
              strongValue: true,
              icon: Symbols.chevron_right_rounded,
              onTap: offline
                  ? null
                  : () => unawaited(
                      openEvent([pet], event: heat, kind: PetCareKind.heat),
                    ),
            ),
          if (care.nextHeats[pet.id] case final date? when details.hasHeats)
            PetCareEntry(
              title: nextHeatLabel,
              value: nextHeatText(date, today),
              strongValue: true,
              onTap: null,
            ),
          PetCareEntry(
            title: birthLabel,
            value: switch (details.birthDate) {
              final date? => formatItalianDate(date),
              null => missingDetailText,
            },
            strongValue: true,
            onTap: openDetails,
          ),
          PetCareEntry(
            title: microchipLabel,
            value: switch (details.microchip) {
              final digits? => microchipText(digits),
              null => missingDetailText,
            },
            strongValue: true,
            onTap: openDetails,
          ),
          PetCareEntry(
            title: vetLabel,
            value: details.vetName ?? phone ?? missingDetailText,
            strongValue: true,
            onTap: openDetails,
            trailing: phone == null
                ? null
                : IconButton(
                    tooltip: callVetTooltip,
                    color: theme.colorScheme.primary,
                    onPressed: () => unawaited(
                      ref.read(linkOpenerProvider)(phoneUri(phone)),
                    ),
                    icon: const Icon(Symbols.call_rounded),
                  ),
          ),
        ],
      ),
      PetCareCard(
        title: petRemindersTitle,
        children: [
          if (reminders.isEmpty) quiet(noRemindersText),
          for (final reminder in reminders)
            ReminderRow(
              key: ValueKey('reminder-${reminder.id}'),
              reminder: reminder,
              today: today,
              onOpen: offline
                  ? null
                  : () => unawaited(openReminder([pet], reminder: reminder)),
              onDone: offline ? null : () => unawaited(markDone(reminder, pet)),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xxs,
          AppSpacing.xs,
          AppSpacing.xxs,
          0,
        ),
        child: Semantics(
          header: true,
          child: Text(
            historyTitle,
            style: theme.textTheme.titleSmall?.copyWith(color: variant),
          ),
        ),
      ),
      if (history.isEmpty)
        quiet(noHistoryText)
      else ...[
        PetCareChips<HistoryFilter>(
          values: HistoryFilter.values,
          labelOf: (filter) => filter.label,
          selected: _filter,
          onSelected: (filter) => setState(() => _filter = filter),
        ),
        if (shown.isEmpty) quiet(noHistoryOfKindText),
        Column(
          children: [
            for (final event in shown)
              PetCareRow(
                key: ValueKey('event-${event.id}'),
                icon: petCareIcon(event.kind),
                title: event.name,
                subtitle: [
                  eventDayText(event, today),
                  if (event.markedBy case final name?)
                    '${event.kind.marked} da $name',
                ].join(' · '),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xxs,
                  vertical: AppSpacing.xs,
                ),
                onTap: offline
                    ? null
                    : () => unawaited(openEvent([pet], event: event)),
              ),
          ],
        ),
      ],
    ];
  }
}
