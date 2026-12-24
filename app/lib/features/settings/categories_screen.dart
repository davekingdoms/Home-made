import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show defaultCategoryIcon, macroIcons;
import 'package:homemade/features/settings/manage_parts.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of I6 (`docs/spec/impostazioni.md`).
const categoriesTitle = 'Categorie';
const categoriesSubtitle = 'Condivise e personali';
const systemCategoryNote =
    'Categoria di sistema: non si rinomina, non si sposta, non si unisce e '
    'non si archivia.';
const holdsSystemNote = 'Contiene Differenza di cassa';
const categoryNameTaken = 'Esiste già una categoria condivisa con questo nome';
const categoryRestoreTaken =
    'C’è già una categoria con questo nome: rinomina quella, poi ripristina';

enum _CategoryAction { rename, move, merge, share, archive, restore }

String _subcategories(int count) =>
    '$count ${count == 1 ? 'sottocategoria' : 'sottocategorie'}';

/// The categories of [snapshot] of one kind, as I6 reads them.
class _Categories {
  new(this.snapshot, this.kind)
    : _all = [
        for (final category in snapshot.categories.values)
          if (category.kind == kind) category,
      ]..sort(byCategoryPosition);

  final FinanceSnapshot snapshot;
  final String kind;
  final List<CachedCategory> _all;

  bool get expenses => kind == 'expense';

  late final List<CachedCategory> macros = [
    for (final category in _all)
      if (category.parentId == null && !category.archived) category,
  ];

  late final List<CachedCategory> archived = [
    for (final category in _all)
      if (category.archived) category,
  ];

  /// The subcategories of [macro] not archived.
  List<CachedCategory> childrenOf(String macro) => [
    for (final category in _all)
      if (category.parentId == macro && !category.archived) category,
  ];

  /// The name of the macro of [category], or the kind for a macro.
  String placeOf(CachedCategory category) =>
      snapshot.categories[category.parentId]?.name ??
      (expenses ? 'Spese' : 'Entrate');

  /// The categories that take no line, or are not merged into: the system
  /// ones and the macros with subcategories.
  Set<String> get notMergeable => {
    for (final category in _all)
      if (category.systemKey != null || childrenOf(category.id).isNotEmpty)
        category.id,
  };
}

/// Categorie (I6): the categories of the expenses and of the incomes, with
/// their actions. It shows the cache; every change needs the network.
class CategoriesScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen>
    with ManageWrites {
  String _kind = 'expense';
  final _open = <String>{};

  @override
  void initState() {
    super.initState();
    refreshOnOpen();
  }

  Future<void> _actions(_Categories categories, CachedCategory category) async {
    final action = await showDetailSheet<_CategoryAction>(
      context,
      (context) => _CategoryActions(categoryId: category.id),
    );
    if (action == null || !mounted) return;
    final name = category.name;
    switch (action) {
      case _CategoryAction.rename:
        final chosen = await _askName(category);
        if (chosen == null || chosen == name || !mounted) return;
        await write(
          (controller) => controller.updateCategory(category.id, name: chosen),
          done: 'Nome salvato',
          duplicate: categoryNameTaken,
        );
      case _CategoryAction.move:
        await _move(categories, category);
      case _CategoryAction.merge:
        final into = await showCategorySheet(
          context,
          snapshot: categories.snapshot,
          kind: category.kind,
          shared: category.scope == 'shared',
          title: mergeIntoLabel,
          subtitle: 'I movimenti di «$name» passano a…',
          excluded: {category.id, ...categories.notMergeable},
        );
        if (into == null || !mounted) return;
        await _merge(category, into);
      case _CategoryAction.share:
        await _share(categories, category);
      case _CategoryAction.archive:
        await _archive(categories, category);
      case _CategoryAction.restore:
        await write(
          (controller) =>
              controller.archiveCategory(category.id, archived: false),
          done: '«$name» ripristinata',
          duplicate: categoryRestoreTaken,
        );
    }
  }

  Future<String?> _askName(CachedCategory category) => showDialog<String>(
    context: context,
    builder: (context) => SettingsTextDialog(
      title: 'Nome',
      initial: category.name,
      help: 'Cambia anche sui movimenti passati.',
      maxLength: manageNameLength,
      emptyError: 'Scrivi un nome',
    ),
  );

  /// "Sposta": to another macro.
  Future<void> _move(_Categories categories, CachedCategory category) async {
    final macro = await showManageChoice(
      context,
      title: 'Sposta',
      subtitle: '«${category.name}» passa a…',
      icon: Symbols.drive_file_move_rounded,
      choices: [
        for (final macro in categories.macros)
          if (macro.id != category.parentId) (id: macro.id, name: macro.name),
      ],
    );
    if (macro == null || !mounted) return;
    await write(
      (controller) => controller.updateCategory(category.id, parentId: macro),
      done: 'Categoria spostata',
      duplicate: categoryNameTaken,
    );
  }

  /// The confirmation of "Unisci in…", then the merge.
  Future<void> _merge(CachedCategory category, String into) async {
    final snapshot = ref.read(financeControllerProvider).snapshot;
    final target = snapshot?.categories[into]?.name;
    if (target == null) return;
    final name = category.name;
    final confirmed = await confirmManage(
      context,
      title: 'Unire «$name» a «$target»?',
      text:
          'I movimenti di «$name» passano a «$target» e «$name» va tra le '
          'archiviate. Non si separano più: ripristinandola torna vuota.',
      confirm: 'Unisci',
    );
    if (!confirmed || !mounted) return;
    await write(
      (controller) => controller.mergeCategories(from: category.id, into: into),
      done: 'Categorie unite',
    );
  }

  /// "Rendi condivisa"; with a name already used it proposes to merge or to
  /// rename.
  Future<void> _share(_Categories categories, CachedCategory category) async {
    final taken = categories
        .childrenOf(category.parentId!)
        .where(
          (other) =>
              other.scope == 'shared' &&
              other.name.toLowerCase() == category.name.toLowerCase(),
        )
        .firstOrNull;
    if (taken == null) {
      await write(
        (controller) => controller.shareCategory(category.id),
        done: '«${category.name}» ora è condivisa',
        duplicate: categoryNameTaken,
      );
      return;
    }
    final choice = await askTakenName(
      context,
      title: 'C’è già «${taken.name}»',
      text:
          'In ${categories.placeOf(category)} c’è già una categoria condivisa '
          'con questo nome. Puoi unire la tua a quella oppure rinominarla.',
      canMerge: taken.systemKey == null,
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case TakenName.merge:
        await _merge(category, taken.id);
      case TakenName.rename:
        final name = await _askName(category);
        if (name == null || !mounted) return;
        await write(
          (controller) =>
              controller.updateCategory(category.id, name: name, share: true),
          done: '«$name» ora è condivisa',
          duplicate: categoryNameTaken,
        );
    }
  }

  /// "Archivia": a macro with subcategories asks first.
  Future<void> _archive(_Categories categories, CachedCategory category) async {
    final count = categories.childrenOf(category.id).length;
    final name = category.name;
    if (count > 0) {
      final confirmed = await confirmManage(
        context,
        title: 'Archiviare «$name»?',
        text:
            '${count == 1 ? 'Si archivia anche la sua sottocategoria. '
                      'Sparisce' : 'Si archiviano anche le sue $count '
                      'sottocategorie. Spariscono'} '
            'dalle scelte e ${count == 1 ? 'resta' : 'restano'} sui movimenti '
            'passati. Puoi ${count == 1 ? 'ripristinarla' : 'ripristinarle'} '
            'dalle Archiviate.',
        confirm: archiveLabel,
      );
      if (!confirmed || !mounted) return;
    }
    await write(
      (controller) => controller.archiveCategory(category.id, archived: true),
      done: '«$name» archiviata',
    );
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    if (snapshot == null) return const SettingsLoading(categoriesTitle);
    final categories = _Categories(snapshot, _kind);

    VoidCallback? open(CachedCategory category) =>
        saving ? null : () => unawaited(_actions(categories, category));

    return SettingsPage(
      title: categoriesTitle,
      children: [
        SettingsSegments<String>(
          values: const ['expense', 'income'],
          labelOf: (kind) => kind == 'expense' ? 'Spese' : 'Entrate',
          selected: _kind,
          onSelected: (kind) => setState(() => _kind = kind),
        ),
        const SizedBox(height: AppSpacing.md),
        SettingsCard(
          children: [
            for (final macro in categories.macros)
              if (categories.childrenOf(macro.id) case final children
                  when categories.expenses && children.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MacroTile(
                      macro: macro,
                      count: children.length,
                      open: _open.contains(macro.id),
                      onToggle: () => setState(() {
                        if (!_open.remove(macro.id)) _open.add(macro.id);
                      }),
                      onActions: open(macro),
                    ),
                    if (_open.contains(macro.id))
                      for (final child in children)
                        _CategoryTile(
                          category: child,
                          indent: true,
                          onTap: open(child),
                        ),
                  ],
                )
              else ...[
                _CategoryTile(category: macro, icon: true, onTap: open(macro)),
                // The incomes are on one level.
                for (final child in categories.childrenOf(macro.id))
                  _CategoryTile(
                    category: child,
                    icon: true,
                    subtitle: child.systemKey == null ? macro.name : null,
                    onTap: open(child),
                  ),
              ],
            SettingsActionRow(
              key: const ValueKey('categories-add'),
              icon: Symbols.add_rounded,
              label: newCategoryLabel,
              reason: finance.reachable ? null : needsConnection,
              onTap: () => showDialog<String>(
                context: context,
                builder: (context) => NewCategoryDialog(
                  macros: categories.macros,
                  kind: _kind,
                  personalAllowed: true,
                ),
              ),
            ),
          ],
        ),
        if (categories.archived.isNotEmpty) ...[
          const SettingsGroupTitle('Archiviate'),
          SettingsCard(
            children: [
              for (final category in categories.archived)
                SettingsTile(
                  key: ValueKey('category-${category.id}'),
                  icon: Symbols.archive_rounded,
                  title: category.name,
                  subtitle: [
                    categories.placeOf(category),
                    if (snapshot.categories[category.mergedIntoId]?.name
                        case final into?)
                      'unita a $into',
                  ].join(' · '),
                  trailing: manageMoreIcon,
                  onTap: open(category),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A macro with its subcategories: the tap opens and closes them, the ⋮
/// opens its actions.
class _MacroTile extends StatelessWidget {
  const new({
    required this.macro,
    required this.count,
    required this.open,
    required this.onToggle,
    required this.onActions,
  });

  final CachedCategory macro;
  final int count;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback? onActions;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          expanded: open,
          child: SettingsTile(
            key: ValueKey('category-${macro.id}'),
            icon: macroIcons[macro.name.toLowerCase()] ?? defaultCategoryIcon,
            title: macro.name,
            subtitle: _subcategories(count),
            trailing: Icon(
              open ? Symbols.expand_less_rounded : Symbols.expand_more_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            onTap: onToggle,
          ),
        ),
      ),
      IconButton(
        key: ValueKey('actions-${macro.id}'),
        icon: manageMoreIcon,
        tooltip: 'Azioni per ${macro.name}',
        onPressed: onActions,
      ),
      const SizedBox(width: AppSpacing.xxs),
    ],
  );
}

/// A category that takes the lines, with its label: "di sistema",
/// "Personale" or "730".
class _CategoryTile extends StatelessWidget {
  const new({
    required this.category,
    required this.onTap,
    this.icon = false,
    this.indent = false,
    this.subtitle,
  });

  final CachedCategory category;
  final VoidCallback? onTap;

  /// With its icon, on the first level.
  final bool icon;

  /// Under its macro.
  final bool indent;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => SettingsTile(
    key: ValueKey('category-${category.id}'),
    leading: indent ? const SizedBox(width: AppSizes.icon) : null,
    icon: icon
        ? macroIcons[category.name.toLowerCase()] ?? defaultCategoryIcon
        : null,
    title: category.name,
    subtitle: subtitle,
    minHeight: indent ? AppSizes.minTouchTarget : AppSizes.listRowMinHeight,
    trailing: category.systemKey != null
        ? const DetailLabel(icon: Symbols.lock_rounded, label: 'di sistema')
        : category.scope == 'personal'
        ? const DetailLabel(icon: Symbols.person_rounded, label: 'Personale')
        : category.deductible730Default
        ? const DetailLabel(icon: Symbols.receipt_long_rounded, label: '730')
        : const SizedBox.shrink(),
    onTap: onTap,
  );
}

/// The actions on a category, by what it is: a macro, a category that takes
/// the lines, a system one or an archived one. "Detraibile 730" saves at
/// once and the sheet stays open.
class _CategoryActions extends ConsumerStatefulWidget {
  const new({required this.categoryId});

  final String categoryId;

  @override
  ConsumerState<_CategoryActions> createState() => _CategoryActionsState();
}

class _CategoryActionsState extends ConsumerState<_CategoryActions> {
  /// The value being saved.
  bool? _deductible;
  String? _error;

  Future<void> _setDeductible(bool value) async {
    setState(() {
      _deductible = value;
      _error = null;
    });
    final result = await ref
        .read(financeControllerProvider.notifier)
        .updateCategory(widget.categoryId, deductible: value);
    if (!mounted) return;
    setState(() {
      _deductible = null;
      _error = switch (result) {
        OnlineResult.done => null,
        OnlineResult.offline => needsConnection,
        _ => changeNotSaved,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    final category = snapshot?.categories[widget.categoryId];
    if (snapshot == null || category == null) return const SizedBox.shrink();
    final categories = _Categories(snapshot, category.kind);
    final children = categories.childrenOf(category.id);
    final place = categories.placeOf(category);
    final system = category.systemKey != null;
    final macro = children.isNotEmpty;
    final personal = category.scope == 'personal';
    final offline = finance.reachable ? null : needsConnection;

    ManageAction<_CategoryAction> action(
      IconData icon,
      String title,
      _CategoryAction action, {
      String? reason,
    }) => ManageAction(
      icon: icon,
      title: title,
      action: action,
      reason: reason ?? offline,
    );

    final deductible = _deductible ?? category.deductible730Default;
    return ManageSheet(
      title: category.name,
      subtitle: category.archived
          ? 'Archiviata · $place'
          : macro
          ? 'Macrocategoria · ${_subcategories(children.length)}'
          // The cash is personal: so are the lines of its difference.
          : '$place · ${personal || system ? 'Personale' : 'Condivisa'}',
      children: [
        if (system)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              systemCategoryNote,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          )
        else if (category.archived)
          EntryGroup(
            children: [
              action(
                Symbols.unarchive_rounded,
                restoreLabel,
                _CategoryAction.restore,
              ),
            ],
          )
        else ...[
          if (!macro && !personal && categories.expenses)
            EntryGroup(
              children: [
                DetailSwitch(
                  icon: Symbols.receipt_long_rounded,
                  title: 'Detraibile 730',
                  note: offline ?? 'Vale per le nuove classificazioni.',
                  value: deductible,
                  onChanged: offline != null || _deductible != null
                      ? null
                      : (value) => unawaited(_setDeductible(value)),
                ),
              ],
            ),
          if (_error case final error?) SheetError(error),
          EntryGroup(
            children: [
              action(Symbols.edit_rounded, renameLabel, _CategoryAction.rename),
              if (category.parentId != null && categories.macros.length > 1)
                action(
                  Symbols.drive_file_move_rounded,
                  'Sposta',
                  _CategoryAction.move,
                ),
              if (!macro)
                action(
                  Symbols.merge_rounded,
                  mergeIntoLabel,
                  _CategoryAction.merge,
                ),
              if (personal)
                action(
                  Symbols.group_add_rounded,
                  'Rendi condivisa',
                  _CategoryAction.share,
                ),
              action(
                Symbols.archive_rounded,
                archiveLabel,
                _CategoryAction.archive,
                reason: children.any((child) => child.systemKey != null)
                    ? holdsSystemNote
                    : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
