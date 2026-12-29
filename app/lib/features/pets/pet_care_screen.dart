import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_actions.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/settings/pets_screen.dart'
    show addPetLabel, noPetsText;
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of M1 (`docs/spec/animali.md`, section 4).
const toDoTitle = 'Da fare';
const nextTitle = 'Prossimi';
const yourPetsTitle = 'I tuoi animali';
const petCareReadFailed = 'Non è stato possibile leggere gli animali.';
const noPetsHint =
    'Aggiungine uno per tenere vaccini, visite e altre cose da ricordare.';

/// How many reminders to come M1 shows; M2 has them all.
const nextRemindersShown = 5;

/// What M1 and M2 read together: the animals and their reminders and
/// history, with whether the changes wait for the network.
@immutable
class PetCareReading {
  const new({required this.offline, this.pets, this.care, this.error});

  /// The last readings, kept while a new one is on its way or failed.
  factory of(WidgetRef ref) {
    final pets = ref.watch(petsProvider);
    final care = ref.watch(petCareProvider);
    final error = care.error ?? pets.error;
    return PetCareReading(
      pets: pets.value,
      care: care.value,
      error: error,
      offline:
          error != null && RemoteFailure.of(error) == RemoteFailure.connection,
    );
  }

  final List<Pet>? pets;
  final PetCare? care;
  final Object? error;
  final bool offline;
}

/// Animali (M1): what is to do today, what comes next and the animals of
/// the household. It reads from the server each time it opens and shows the
/// last reading meanwhile; every change needs the network.
class PetCareScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PetCareScreen> createState() => _PetCareScreenState();
}

class _PetCareScreenState extends ConsumerState<PetCareScreen>
    with PetCareActions {
  @override
  void initState() {
    super.initState();
    // After the first frame: a provider does not change while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(petsProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reading = PetCareReading.of(ref);
    final pets = reading.pets;
    final care = reading.care;
    final offline = reading.offline;
    return Scaffold(
      appBar: AppBar(
        title: Text(screenByCode('M1').title),
        actions: [if (offline) const FinanceStatusChip(offlineText)],
      ),
      floatingActionButton: care == null || pets == null || pets.isEmpty
          ? null
          : FloatingActionButton(
              tooltip: addPetCareTooltip,
              onPressed: () =>
                  offline ? say(needsConnection) : unawaited(add(pets)),
              child: const Icon(Symbols.add_rounded),
            ),
      body: PetCareBody(
        onRefresh: refresh,
        children: pets == null || care == null
            ? [PetCareMissing(reading: reading, onRetry: refresh)]
            : pets.isEmpty
            ? [
                AnalysisMessage(
                  icon: Symbols.pets_rounded,
                  title: noPetsText,
                  text: offline ? needsConnection : noPetsHint,
                  action: FilledButton(
                    onPressed: offline ? null : () => unawaited(openPet(pets)),
                    child: const Text(addPetLabel),
                  ),
                ),
              ]
            : _cards(pets, care, offline),
      ),
    );
  }

  List<Widget> _cards(List<Pet> pets, PetCare care, bool offline) {
    final today = dateOnly(ref.watch(wallClockProvider)());
    final byId = {for (final pet in pets) pet.id: pet};
    // The two readings do not go together: an animal may be gone meanwhile.
    final reminders = [
      for (final reminder in care.reminders)
        if (byId[reminder.petId] case final pet?) (reminder, pet),
    ];
    Widget row((PetReminder, Pet) entry) {
      final (reminder, pet) = entry;
      return ReminderRow(
        key: ValueKey('reminder-${reminder.id}'),
        reminder: reminder,
        petName: pet.name,
        today: today,
        onOpen: offline
            ? null
            : () => unawaited(openReminder(pets, reminder: reminder)),
        onDone: offline ? null : () => unawaited(markDone(reminder, pet)),
      );
    }

    final toDo = reminders.where((entry) => entry.$1.isToDo(today)).toList();
    final now = ref.watch(wallClockProvider)();
    final medicines = {
      for (final medicine in care.medicines) medicine.id: medicine,
    };
    final doses = [
      for (final dose in care.doses)
        // The last reading may be of yesterday.
        if (!dose.given && dose.date == today)
          if (medicines[dose.medicineId] case final medicine?)
            if (byId[medicine.petId] case final pet?) (dose, medicine, pet),
    ];
    final next = reminders
        .where((entry) => !entry.$1.isToDo(today))
        .take(nextRemindersShown)
        .toList();
    return [
      if (toDo.isNotEmpty || doses.isNotEmpty)
        PetCareCard(
          title: toDoTitle,
          children: [
            for (final entry in toDo) row(entry),
            for (final (dose, medicine, pet) in doses)
              DoseRow(
                dose: dose,
                medicine: medicine,
                petName: pet.name,
                now: now,
                onOpen: offline
                    ? null
                    : () => unawaited(openMedicine(pet, medicine)),
                onDone: offline
                    ? null
                    : () => unawaited(giveDose(dose, medicine)),
              ),
          ],
        ),
      if (next.isNotEmpty)
        PetCareCard(
          title: nextTitle,
          children: [for (final entry in next) row(entry)],
        ),
      PetCareCard(
        title: yourPetsTitle,
        children: [
          for (final pet in pets)
            PetCareRow(
              key: ValueKey('pet-${pet.id}'),
              icon: Symbols.pets_rounded,
              title: pet.name,
              subtitle: pet.describedOn(today),
              onTap: () => context.go(petPath(pet.id)),
            ),
          PetCareAdd(
            addPetLabel,
            key: const ValueKey('pets-add'),
            onPressed: offline ? null : () => unawaited(openPet(pets)),
          ),
        ],
      ),
    ];
  }
}

/// The page of M1, M2 and M3: a column that a pull down reads again.
class PetCareBody extends StatelessWidget {
  const new({required this.onRefresh, required this.children, super.key});

  final Future<void> Function() onRefresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        AppSpacing.xs,
        AppSpacing.screenMargin,
        // The last row stays above the button.
        AppSizes.fab + 2 * AppSpacing.xl,
      ),
      children: [
        ContentColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.cardGap,
            children: children,
          ),
        ),
      ],
    ),
  );
}

/// Without anything read yet: the wait, or why it is not there.
class PetCareMissing extends StatelessWidget {
  const new({required this.reading, required this.onRetry, super.key});

  final PetCareReading reading;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => reading.error == null
      ? const Padding(
          padding: EdgeInsets.all(AppSpacing.xl),
          child: Center(child: CircularProgressIndicator()),
        )
      : AnalysisMessage(
          icon: reading.offline
              ? Symbols.cloud_off_rounded
              : Symbols.error_rounded,
          title: petCareReadFailed,
          text: reading.offline ? needsConnection : null,
          action: FilledButton(
            onPressed: () => unawaited(onRetry()),
            child: const Text('Riprova'),
          ),
        );
}
