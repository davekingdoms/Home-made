import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/advance_sheet.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show searchable;
import 'package:homemade/features/settings/manage_parts.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of I8 (`docs/spec/impostazioni.md`).
const peopleTitle = 'Rubrica';
const peopleSubtitle = 'Persone esterne per anticipi e debiti';
const peopleNote =
    'La rubrica è solo tua: serve per gli anticipi a persone esterne alla '
    'casa e per le spese che hanno pagato loro per te.';
const noPeopleText = 'La rubrica è vuota.';
const newPersonLabel = 'Nuova persona';
const mergeLabel = 'Unisci doppioni';

/// Longest name of a person.
const personNameLength = 60;

enum _PersonAction { rename, merge, archive, restore }

/// Rubrica (I8): the own address book of the external people. A person is
/// renamed, merged with a double, archived or brought back, never deleted.
/// It shows the cache; every change needs the network.
class PeopleScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> with ManageWrites {
  @override
  void initState() {
    super.initState();
    refreshOnOpen();
  }

  Future<void> _open(CachedContact person, List<CachedContact> active) async {
    final action = await showDetailSheet<_PersonAction>(
      context,
      (context) => _ActionsSheet(person: person, canMerge: active.length > 1),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _PersonAction.rename:
        final name = await showDialog<String>(
          context: context,
          builder: (context) => SettingsTextDialog(
            title: 'Nome',
            initial: person.name,
            help: 'Cambia anche sugli anticipi e sui debiti.',
            maxLength: personNameLength,
            emptyError: 'Scrivi un nome',
            capitalization: TextCapitalization.words,
          ),
        );
        if (name == null || name == person.name || !mounted) return;
        await write(
          (controller) => controller.renameContact(person.id, name),
          done: 'Nome salvato',
        );
      case _PersonAction.merge:
        await _merge(person, active);
      case _PersonAction.archive:
        await write(
          (controller) => controller.archiveContact(person.id, archived: true),
          done: '${person.name} archiviata',
        );
      case _PersonAction.restore:
        await write(
          (controller) => controller.archiveContact(person.id, archived: false),
          done: '${person.name} ripristinata',
        );
    }
  }

  /// "Unisci doppioni": who stays, then the confirmation.
  Future<void> _merge(CachedContact person, List<CachedContact> active) async {
    final id = await showManageChoice(
      context,
      title: mergeLabel,
      subtitle: 'Anticipi e debiti di ${person.name} passano a…',
      icon: Symbols.person_rounded,
      choices: [
        for (final other in active)
          if (other.id != person.id) (id: other.id, name: other.name),
      ],
    );
    if (id == null || !mounted) return;
    final target = active.firstWhere((other) => other.id == id);
    final confirmed = await confirmManage(
      context,
      title: 'Unire «${person.name}» a «${target.name}»?',
      text:
          'Gli anticipi e i debiti di ${person.name} passano a '
          '${target.name} e ${person.name} va tra le archiviate. Non si '
          'separano più da soli: per spostarne uno cambia la persona nel '
          'movimento.',
      confirm: 'Unisci',
    );
    if (!confirmed || !mounted) return;
    await write(
      (controller) => controller.mergeContacts(from: person.id, to: target.id),
      done: 'Persone unite',
    );
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    if (snapshot == null) return const SettingsLoading(peopleTitle);
    final people = snapshot.contacts.values.toList()
      ..sort((a, b) => searchable(a.name).compareTo(searchable(b.name)));
    final active = [
      for (final person in people)
        if (!person.archived) person,
    ];
    final archived = [
      for (final person in people)
        if (person.archived) person,
    ];
    final off = !finance.reachable || saving;
    Widget row(CachedContact person) => SettingsTile(
      key: ValueKey('person-${person.id}'),
      icon: Symbols.person_rounded,
      title: person.name,
      trailing: manageMoreIcon,
      onTap: off ? null : () => unawaited(_open(person, active)),
    );
    final theme = Theme.of(context);
    return SettingsPage(
      title: peopleTitle,
      children: [
        const SettingsGroupTitle('Persone'),
        SettingsCard(
          children: [
            if (active.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  noPeopleText,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final person in active) row(person),
            SettingsActionRow(
              key: const ValueKey('people-add'),
              icon: Symbols.add_rounded,
              label: newPersonLabel,
              reason: finance.reachable ? null : needsConnection,
              onTap: () => showDialog<PersonChoice>(
                context: context,
                builder: (context) => const NewPersonDialog(),
              ),
            ),
          ],
        ),
        if (archived.isNotEmpty) ...[
          const SettingsGroupTitle('Archiviate'),
          SettingsCard(children: [for (final person in archived) row(person)]),
        ],
        const SettingsNote(peopleNote),
      ],
    );
  }
}

/// The actions on [person]: "Rinomina", "Unisci doppioni", "Archivia", or
/// "Ripristina" when archived.
class _ActionsSheet extends StatelessWidget {
  const new({required this.person, required this.canMerge});

  final CachedContact person;
  final bool canMerge;

  @override
  Widget build(BuildContext context) {
    Widget entry(IconData icon, String title, _PersonAction action) =>
        ManageAction(icon: icon, title: title, action: action);
    return ManageSheet(
      title: person.name,
      subtitle: person.archived ? 'Archiviata' : peopleTitle,
      children: [
        EntryGroup(
          children: person.archived
              ? [
                  entry(
                    Symbols.unarchive_rounded,
                    restoreLabel,
                    _PersonAction.restore,
                  ),
                ]
              : [
                  entry(
                    Symbols.edit_rounded,
                    renameLabel,
                    _PersonAction.rename,
                  ),
                  if (canMerge)
                    entry(
                      Symbols.merge_rounded,
                      mergeLabel,
                      _PersonAction.merge,
                    ),
                  entry(
                    Symbols.archive_rounded,
                    archiveLabel,
                    _PersonAction.archive,
                  ),
                ],
        ),
      ],
    );
  }
}
