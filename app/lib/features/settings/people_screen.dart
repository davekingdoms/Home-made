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
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of I8 (`docs/spec/impostazioni.md`).
const peopleTitle = 'Rubrica';
const peopleSubtitle = 'Persone esterne per gli anticipi';
const peopleNote =
    'La rubrica è solo tua: serve per gli anticipi a persone esterne alla '
    'casa.';
const noPeopleText = 'La rubrica è vuota.';
const newPersonLabel = 'Nuova persona';
const renameLabel = 'Rinomina';
const mergeLabel = 'Unisci doppioni';
const archiveLabel = 'Archivia';
const restoreLabel = 'Ripristina';
const contactNotSaved = 'Non salvato: riprova';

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

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(financeControllerProvider.notifier).refresh());
      }
    });
  }

  Future<void> _write(
    Future<OnlineResult> Function(FinanceController controller) call, {
    required String done,
  }) async {
    setState(() => _saving = true);
    final result = await call(ref.read(financeControllerProvider.notifier));
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(switch (result) {
            OnlineResult.done => done,
            OnlineResult.offline => needsConnection,
            _ => contactNotSaved,
          }),
          behavior: SnackBarBehavior.floating,
        ),
      );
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
            help: 'Cambia anche sugli anticipi.',
            maxLength: personNameLength,
            emptyError: 'Scrivi un nome',
            capitalization: TextCapitalization.words,
          ),
        );
        if (name == null || name == person.name || !mounted) return;
        await _write(
          (controller) => controller.renameContact(person.id, name),
          done: 'Nome salvato',
        );
      case _PersonAction.merge:
        await _merge(person, active);
      case _PersonAction.archive:
        await _write(
          (controller) => controller.archiveContact(person.id, archived: true),
          done: '${person.name} archiviata',
        );
      case _PersonAction.restore:
        await _write(
          (controller) => controller.archiveContact(person.id, archived: false),
          done: '${person.name} ripristinata',
        );
    }
  }

  /// "Unisci doppioni": who stays, then the confirmation.
  Future<void> _merge(CachedContact person, List<CachedContact> active) async {
    final target = await showDetailSheet<CachedContact>(
      context,
      (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              SheetTitle(
                mergeLabel,
                subtitle: 'Gli anticipi di ${person.name} passano a…',
              ),
              EntryGroup(
                children: [
                  for (final other in active)
                    if (other.id != person.id)
                      DetailEntry(
                        icon: Symbols.person_rounded,
                        title: other.name,
                        value: '',
                        onTap: () => Navigator.of(context).pop(other),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (target == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unire «${person.name}» a «${target.name}»?'),
        content: Text(
          'Gli anticipi di ${person.name} passano a ${target.name} e '
          '${person.name} va tra le archiviate. Gli anticipi non si separano '
          'più da soli: per spostarne uno cambia la persona da «Rimborsabile '
          'da terzi».',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Unisci'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _write(
      (controller) => controller.mergeContacts(from: person.id, to: target.id),
      done: 'Persone unite',
    );
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    if (snapshot == null) {
      return const SettingsPage(
        title: peopleTitle,
        children: [
          Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }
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
    final off = !finance.reachable || _saving;
    Widget row(CachedContact person) => SettingsTile(
      key: ValueKey('person-${person.id}'),
      icon: Symbols.person_rounded,
      title: person.name,
      trailing: const Icon(Symbols.more_vert_rounded),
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
        DetailEntry(
          icon: icon,
          title: title,
          value: '',
          onTap: () => Navigator.of(context).pop(action),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            SheetTitle(
              person.name,
              subtitle: person.archived ? 'Archiviata' : peopleTitle,
            ),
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
        ),
      ),
    );
  }
}
