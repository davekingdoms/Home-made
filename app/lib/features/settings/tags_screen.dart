import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/tag_sheet.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show searchable;
import 'package:homemade/features/settings/manage_parts.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of I7 (`docs/spec/impostazioni.md`).
const tagsTitle = 'Tag';
const tagsSubtitle = 'Condivisi e personali';
const tagsNote =
    'I tag condivisi li vedono tutti i membri; i personali solo tu.';
const tagNameTaken = 'Esiste già un tag condiviso con questo nome';
const tagRestoreTaken =
    'C’è già un tag con questo nome: rinomina quello, poi ripristina';

enum _TagAction { rename, merge, share, archive, restore }

/// Tag (I7): the shared tags and the own personal ones, with their actions.
/// It shows the cache; every change needs the network.
class TagsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends ConsumerState<TagsScreen> with ManageWrites {
  @override
  void initState() {
    super.initState();
    refreshOnOpen();
  }

  Future<void> _actions(CachedTag tag, List<CachedTag> active) async {
    final targets = [
      for (final other in active)
        if (other.id != tag.id &&
            (tag.scope == 'personal' || other.scope == 'shared'))
          other,
    ];
    final action = await showDetailSheet<_TagAction>(
      context,
      (context) => _TagActions(tag: tag, canMerge: targets.isNotEmpty),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _TagAction.rename:
        final name = await _askName(tag);
        if (name == null || name == tag.name || !mounted) return;
        await write(
          (controller) => controller.updateTag(tag.id, name: name),
          done: 'Nome salvato',
          duplicate: tagNameTaken,
        );
      case _TagAction.merge:
        final into = await showManageChoice(
          context,
          title: mergeIntoLabel,
          subtitle: 'I movimenti con «${tag.name}» prendono…',
          icon: Symbols.sell_rounded,
          choices: [
            for (final other in targets) (id: other.id, name: other.name),
          ],
        );
        if (into == null || !mounted) return;
        await _merge(tag, targets.firstWhere((other) => other.id == into));
      case _TagAction.share:
        await _share(tag, targets);
      case _TagAction.archive:
        await write(
          (controller) => controller.updateTag(tag.id, archived: true),
          done: '«${tag.name}» archiviato',
        );
      case _TagAction.restore:
        await write(
          (controller) => controller.updateTag(tag.id, archived: false),
          done: '«${tag.name}» ripristinato',
          duplicate: tagRestoreTaken,
        );
    }
  }

  Future<String?> _askName(CachedTag tag) => showDialog<String>(
    context: context,
    builder: (context) => SettingsTextDialog(
      title: 'Nome',
      initial: tag.name,
      help: 'Cambia anche sui movimenti passati.',
      maxLength: manageNameLength,
      emptyError: 'Scrivi un nome',
    ),
  );

  /// The confirmation of "Unisci in…", then the merge.
  Future<void> _merge(CachedTag tag, CachedTag target) async {
    final confirmed = await confirmManage(
      context,
      title: 'Unire «${tag.name}» a «${target.name}»?',
      text:
          'I movimenti con «${tag.name}» prendono «${target.name}» e '
          '«${tag.name}» va tra gli archiviati. Non si separano più: '
          'ripristinandolo torna vuoto.',
      confirm: 'Unisci',
    );
    if (!confirmed || !mounted) return;
    await write(
      (controller) => controller.mergeTags(from: tag.id, into: target.id),
      done: 'Tag uniti',
    );
  }

  /// "Rendi condiviso"; with a name already used it proposes to merge or to
  /// rename.
  Future<void> _share(CachedTag tag, List<CachedTag> active) async {
    final taken = active
        .where(
          (other) =>
              other.scope == 'shared' &&
              other.name.toLowerCase() == tag.name.toLowerCase(),
        )
        .firstOrNull;
    if (taken == null) {
      await write(
        (controller) => controller.updateTag(tag.id, share: true),
        done: '«${tag.name}» ora è condiviso',
        duplicate: tagNameTaken,
      );
      return;
    }
    final choice = await askTakenName(
      context,
      title: 'C’è già «${taken.name}»',
      text:
          'C’è già un tag condiviso con questo nome. Puoi unire il tuo a '
          'quello oppure rinominarlo.',
      canMerge: true,
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case TakenName.merge:
        await _merge(tag, taken);
      case TakenName.rename:
        final name = await _askName(tag);
        if (name == null || !mounted) return;
        await write(
          (controller) => controller.updateTag(tag.id, name: name, share: true),
          done: '«$name» ora è condiviso',
          duplicate: tagNameTaken,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    if (snapshot == null) return const SettingsLoading(tagsTitle);
    final tags = snapshot.tags.values.toList()
      ..sort((a, b) => searchable(a.name).compareTo(searchable(b.name)));
    final active = [
      for (final tag in tags)
        if (!tag.archived) tag,
    ];
    final archived = [
      for (final tag in tags)
        if (tag.archived) tag,
    ];
    final shared = active.where((tag) => tag.scope == 'shared');
    final personal = active.where((tag) => tag.scope == 'personal');

    Widget row(CachedTag tag) => SettingsTile(
      key: ValueKey('tag-${tag.id}'),
      icon: Symbols.sell_rounded,
      title: tag.name,
      trailing: manageMoreIcon,
      onTap: saving ? null : () => unawaited(_actions(tag, active)),
    );
    return SettingsPage(
      title: tagsTitle,
      children: [
        if (shared.isNotEmpty) ...[
          const SettingsGroupTitle('Condivisi'),
          SettingsCard(children: [...shared.map(row)]),
        ],
        const SettingsGroupTitle('Personali'),
        SettingsCard(
          children: [
            ...personal.map(row),
            SettingsActionRow(
              key: const ValueKey('tags-add'),
              icon: Symbols.add_rounded,
              label: 'Nuovo tag',
              reason: finance.reachable ? null : needsConnection,
              onTap: () => showDialog<String>(
                context: context,
                builder: (context) => const NewTagDialog(onlyPersonal: true),
              ),
            ),
          ],
        ),
        if (archived.isNotEmpty) ...[
          const SettingsGroupTitle('Archiviati'),
          SettingsCard(children: [...archived.map(row)]),
        ],
        const SettingsNote(tagsNote),
      ],
    );
  }
}

/// The actions on [tag]: "Ripristina" alone when archived.
class _TagActions extends ConsumerWidget {
  const new({required this.tag, required this.canMerge});

  final CachedTag tag;
  final bool canMerge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final personal = tag.scope == 'personal';
    ManageAction<_TagAction> action(
      IconData icon,
      String title,
      _TagAction action,
    ) => ManageAction(
      icon: icon,
      title: title,
      action: action,
      reason: reachable ? null : needsConnection,
    );
    return ManageSheet(
      title: tag.name,
      subtitle: [
        if (tag.archived) 'Archiviato',
        if (personal) 'Tag personale' else 'Tag condiviso',
      ].join(' · '),
      children: [
        EntryGroup(
          children: [
            if (tag.archived)
              action(
                Symbols.unarchive_rounded,
                restoreLabel,
                _TagAction.restore,
              )
            else ...[
              action(Symbols.edit_rounded, renameLabel, _TagAction.rename),
              if (canMerge)
                action(Symbols.merge_rounded, mergeIntoLabel, _TagAction.merge),
              if (personal)
                action(
                  Symbols.group_add_rounded,
                  'Rendi condiviso',
                  _TagAction.share,
                ),
              action(Symbols.archive_rounded, archiveLabel, _TagAction.archive),
            ],
          ],
        ),
      ],
    );
  }
}
