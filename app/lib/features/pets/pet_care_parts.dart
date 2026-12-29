import 'dart:developer' as developer;

import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show capitalized, needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart'
    show DetailEntry;
import 'package:homemade/features/pets/pet_care.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pet_medicine.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Path of M1, before the one of M2 (`docs/spec/navigazione.md`).
const petCarePath = '/pets';

/// Path of M2 of [petId].
String petPath(String petId) => '$petCarePath/$petId';

/// Path of M3 of [conditionId], a condition of [petId].
String petConditionPath(String petId, String conditionId) =>
    '${petPath(petId)}/$conditionId';

/// Texts of M1, M2 and of their sheets (`docs/spec/animali.md`, section 4).
const doneLabel = 'Fatto';
const undoLabel = 'Annulla';
const undoneText = 'Rimesso tra i promemoria';
const petCareChanged = 'È cambiato nel frattempo: chiudi e riprova.';
const petCareNotSaved = 'Non salvato. Riprova.';
const petCareNotDeleted = 'Non eliminato. Riprova.';
const addPetCareTooltip = 'Aggiungi un promemoria o una cosa fatta';
const addTitle = 'Aggiungi';
const onceText = 'Una volta';
const addReminderLabel = 'Promemoria';
const addEventLabel = 'Cosa fatta';
const medicinesTitle = 'Medicine';
const medicineDoseLabel = 'Dose';
const addMedicineLabel = 'Aggiungi una medicina';
const doseUndoneText = 'La dose è di nuovo da segnare';

/// "Sciroppo Finto delle 08:00: segnata.".
String doseDoneText(String name, String time) => '$name delle $time: segnata.';

/// "Fatto. Il prossimo è il 28 gen.".
String doneText(DateTime? next, DateTime today) => switch (next) {
  final next? when next.year == today.year =>
    'Fatto. Il prossimo è ${_theDay(dayMonth(next))}.',
  final next? => 'Fatto. Il prossimo è ${_theDay(dayMonthYear(next))}.',
  null => 'Fatto.',
};

/// "il 28 gen", "l'8 gen".
String _theDay(String day) =>
    day.startsWith('8 ') || day.startsWith('11 ') ? "l'$day" : 'il $day';

/// The icon of a kind.
IconData petCareIcon(PetCareKind kind) => switch (kind) {
  PetCareKind.vaccine => Symbols.vaccines_rounded,
  PetCareKind.visit => Symbols.stethoscope_rounded,
  PetCareKind.parasite => Symbols.pest_control_rounded,
  PetCareKind.surgery => Symbols.surgical_rounded,
  PetCareKind.heat => Symbols.water_drop_rounded,
  PetCareKind.other => Symbols.event_note_rounded,
};

/// What to say of [error], thrown by a change; [otherwise] when nothing
/// better is known. It logs only the code.
String petCareFailure(Object error, {String otherwise = petCareNotSaved}) {
  final key = error is PetCareRefused ? error.key : null;
  developer.log(
    'change failed: ${key ?? remoteErrorCode(error)}',
    name: 'pets',
  );
  return switch (key) {
    null =>
      RemoteFailure.of(error) == RemoteFailure.connection
          ? needsConnection
          : otherwise,
    PetCareRefused.conflict || 'reminder_closed' => petCareChanged,
    'not_found' => "Non c'è più: qualcuno l'ha eliminato.",
    'next_date_not_valid' =>
      'La prossima data deve venire dopo il giorno in cui è stato fatto.',
    'done_in_future' => 'La data è nel futuro.',
    'reminder_changed' =>
      'Il promemoria è cambiato nel frattempo: correggi la data a mano.',
    'reminder_deleted' => 'Il promemoria è stato eliminato.',
    'already_given' => 'È già segnata.',
    'dose_not_expected' =>
      'La medicina è cambiata nel frattempo: chiudi e riprova.',
    'medicine_never_given' =>
      'In questi mesi non cadrebbe mai una dose: cambia i mesi o la prima '
          'dose.',
    'not_last_event' => "C'è una voce più recente: annulla prima quella.",
    _ => otherwise,
  };
}

/// A card of M1 and M2: its title over the rows, with a line above each.
class PetCareCard extends StatelessWidget {
  const new({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
          ),
          for (final child in children) ...[
            Divider(
              height: 1,
              thickness: 1,
              color: theme.colorScheme.outlineVariant,
            ),
            child,
          ],
        ],
      ),
    );
  }
}

/// A row of M1 and M2: the icon in a circle, the name over its details, and
/// on the right the day or "Fatto", under the details with large text.
class PetCareRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.late = false,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.xs,
    ),
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Overdue: the details in the colour of the notices.
  final bool late;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Side by side the names would break inside the words.
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.listRowMinHeight),
        child: Padding(
          padding: padding,
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: AppSizes.listAvatar,
                  child: Icon(
                    icon,
                    size: 22,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Text(title, style: theme.textTheme.bodyLarge),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: late
                            ? context.appColors.avviso
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    if (largeText) ?trailing,
                  ],
                ),
              ),
              if (!largeText) ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// [event] in the history: its day and who marked it.
class PetEventRow extends StatelessWidget {
  const new({
    required this.event,
    required this.today,
    required this.onOpen,
    super.key,
  });

  final PetEvent event;
  final DateTime today;

  /// Null without network.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => PetCareRow(
    icon: petCareIcon(event.kind),
    title: event.name,
    subtitle: [
      eventDayText(event, today),
      if (event.markedBy case final name?) '${event.kind.marked} da $name',
    ].join(' · '),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.xxs,
      vertical: AppSpacing.xs,
    ),
    onTap: onOpen,
  );
}

/// The title over the history, out of the cards.
class PetCareSection extends StatelessWidget {
  const new(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxs,
        AppSpacing.xs,
        AppSpacing.xxs,
        0,
      ),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// What a part without rows says.
class PetCareQuiet extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The last row of a card, which adds one more.
class PetCareAdd extends StatelessWidget {
  const new(this.label, {required this.onPressed, super.key});

  final String label;

  /// Null without network.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: TextButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}

/// [reminder] in a list: "Fatto" when it is to do, otherwise its day. With
/// [petName] the row says whose it is.
class ReminderRow extends StatelessWidget {
  const new({
    required this.reminder,
    required this.today,
    required this.onOpen,
    required this.onDone,
    this.petName,
    super.key,
  });

  final PetReminder reminder;
  final DateTime today;

  /// Null in M2, the page of the animal.
  final String? petName;

  /// Null without network.
  final VoidCallback? onOpen;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final toDo = reminder.isToDo(today);
    final time = reminder.dueTime;
    final details = [
      ?petName,
      // In "Da fare" of M1 what counts is since when.
      if (!toDo || petName == null) ?reminder.repeat?.label,
      if (toDo)
        overdueText(reminder, today)
      else if (time != null)
        'alle $time',
    ].join(' · ');
    return PetCareRow(
      icon: petCareIcon(reminder.kind),
      title: reminder.name,
      subtitle: details.isEmpty ? onceText : capitalized(details),
      late: reminder.daysFrom(today) < 0,
      onTap: onOpen,
      trailing: toDo
          ? FilledButton(
              key: ValueKey('done-${reminder.id}'),
              style: context.buttonStyles.compact,
              onPressed: onDone,
              child: Text(
                doneLabel,
                semanticsLabel: '$doneLabel: ${reminder.name}',
              ),
            )
          : Text(
              '${dueDayText(reminder, today)}\n${untilText(reminder, today)}',
              textAlign: MediaQuery.textScalerOf(context).scale(1) > 1.3
                  ? TextAlign.start
                  : TextAlign.end,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

/// [medicine] in a list, with its period on the right.
class MedicineRow extends StatelessWidget {
  const new({
    required this.medicine,
    required this.today,
    required this.onOpen,
    this.next,
    super.key,
  });

  final PetMedicine medicine;
  final DateTime today;

  /// Its next day with a dose to give.
  final DateTime? next;

  /// Null without network.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PetCareRow(
      icon: Symbols.pill_rounded,
      title: medicine.name,
      subtitle: capitalized(medicineText(medicine)),
      onTap: onOpen,
      trailing: switch (medicinePeriodText(medicine, today, next: next)) {
        final text? => Text(
          text,
          textAlign: MediaQuery.textScalerOf(context).scale(1) > 1.3
              ? TextAlign.start
              : TextAlign.end,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        null => null,
      },
    );
  }
}

/// A dose of today to give, in M1: late when its time has come.
class DoseRow extends StatelessWidget {
  const new({
    required this.dose,
    required this.medicine,
    required this.petName,
    required this.now,
    required this.onOpen,
    required this.onDone,
    super.key,
  });

  final PetDose dose;
  final PetMedicine medicine;
  final String petName;
  final DateTime now;

  /// Null without network.
  final VoidCallback? onOpen;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final late = dose.isDue(now);
    return PetCareRow(
      icon: Symbols.pill_rounded,
      title: medicine.name,
      subtitle: [
        petName,
        ?medicine.dose,
        'alle ${dose.time}${late ? ', da segnare' : ''}',
      ].join(' · '),
      late: late,
      onTap: onOpen,
      trailing: FilledButton(
        key: ValueKey('dose-${dose.medicineId}-${dose.time}'),
        style: context.buttonStyles.compact,
        onPressed: onDone,
        child: Text(
          doneLabel,
          semanticsLabel: '$doneLabel: ${medicine.name}, alle ${dose.time}',
        ),
      ),
    );
  }
}

/// The choice among [values], in chips that wrap.
class PetCareChips<T> extends StatelessWidget {
  const new({
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<T> values;
  final String Function(T value) labelOf;
  final T? selected;

  /// Null while saving.
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.xs,
    runSpacing: AppSpacing.xs,
    children: [
      for (final value in values)
        ChoiceChip(
          label: Text(labelOf(value)),
          selected: value == selected,
          onSelected: onSelected == null ? null : (_) => onSelected!(value),
        ),
    ],
  );
}

/// [PetCareChips] under their name.
class PetCareChoice<T> extends StatelessWidget {
  const new({
    required this.label,
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final String label;
  final List<T> values;
  final String Function(T value) labelOf;
  final T? selected;

  /// Null while saving.
  final ValueChanged<T>? onSelected;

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
        PetCareChips<T>(
          values: values,
          labelOf: labelOf,
          selected: selected,
          onSelected: onSelected,
        ),
      ],
    );
  }
}

/// The name and the note of a reminder or of a thing done.
class PetCareNameField extends StatelessWidget {
  const new({
    required this.controller,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    key: const ValueKey('pet-care-name'),
    controller: controller,
    enabled: enabled,
    maxLength: maxPetCareNameLength,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(labelText: 'Nome', counterText: ''),
    onChanged: (_) => onChanged(),
  );
}

class PetCareNoteField extends StatelessWidget {
  const new({
    required this.controller,
    required this.enabled,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    key: const ValueKey('pet-care-note'),
    controller: controller,
    enabled: enabled,
    minLines: 1,
    maxLines: 4,
    maxLength: maxPetCareNoteLength,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(
      labelText: 'Nota',
      hintText: 'Facoltativa',
      counterText: '',
    ),
    onChanged: (_) => onChanged?.call(),
  );
}

/// [text] without the spaces around it; null when it is empty.
String? textOrNull(String text) => switch (text.trim()) {
  '' => null,
  final text => text,
};

/// A row of an `EntryGroup` with a value under its name: the choices of the
/// sheets and the details of M2. With [strongValue] the name is the small
/// line.
class PetCareEntry extends StatelessWidget {
  const new({
    required this.title,
    required this.value,
    required this.onTap,
    this.strongValue = false,
    this.icon,
    this.trailing,
    this.wideTrailing = false,
    super.key,
  });

  final String title;
  final String value;
  final VoidCallback? onTap;
  final bool strongValue;

  /// What a tap opens.
  final IconData? icon;

  /// A button on the right, apart from the row.
  final Widget? trailing;

  /// Whether [trailing] has a text: with large text it goes under the value.
  final bool wideTrailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: variant);
    final large = theme.textTheme.bodyLarge;
    final below =
        wideTrailing && MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final entry = MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 6,
              ),
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(title, style: strongValue ? small : large),
                        Text(value, style: strongValue ? large : small),
                      ],
                    ),
                  ),
                  if (icon case final icon?) Icon(icon, color: variant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: below
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                entry,
                Align(alignment: Alignment.centerLeft, child: trailing),
              ],
            )
          : Row(
              children: [
                Expanded(child: entry),
                ?trailing,
              ],
            ),
    );
  }
}
