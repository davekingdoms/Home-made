import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// How many recent categories E2 offers.
const recentCount = 5;

/// The categories a line of [kind] can take (`docs/spec/dettaglio.md`,
/// E2): not archived, of that kind, the shared ones and, on a line "Mia"
/// ([shared] false), the own personal ones.
bool categoryAllowed(
  FinanceSnapshot snapshot,
  CachedCategory category, {
  required String kind,
  required bool shared,
}) =>
    !category.archived &&
    category.kind == kind &&
    (category.scope == 'shared' ||
        (!shared && category.ownerMemberId == snapshot.memberId));

/// "Recenti": the last [recentCount] categories of the own lines of [kind],
/// by the last change, among the ones allowed. An order, not a suggestion.
List<CachedCategory> recentCategories(
  FinanceSnapshot snapshot, {
  required String kind,
  required bool shared,
}) {
  final lines = [
    for (final line in snapshot.lines)
      if (line.paidByMemberId == snapshot.memberId &&
          line.kind == kind &&
          line.categoryId != null)
        line,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final seen = <String>{};
  final recent = <CachedCategory>[];
  for (final line in lines) {
    final category = snapshot.categories[line.categoryId];
    if (category == null || !seen.add(category.id)) continue;
    if (!categoryAllowed(snapshot, category, kind: kind, shared: shared)) {
      continue;
    }
    recent.add(category);
    if (recent.length == recentCount) break;
  }
  return recent;
}

/// The order of the categories in a list: the position, then the name.
int byCategoryPosition(CachedCategory a, CachedCategory b) {
  final byPosition = a.position.compareTo(b.position);
  return byPosition != 0 ? byPosition : a.name.compareTo(b.name);
}

/// The action that makes a category, in E2 and in I6.
const newCategoryLabel = 'Nuova categoria';

/// Opens E2 for a line of [kind]; [shared] when the line has the share of
/// another member. The id chosen, or null. I6 opens it as [title], without
/// the categories of [excluded].
Future<String?> showCategorySheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required String kind,
  required bool shared,
  required String subtitle,
  String? selected,
  String title = 'Categoria',
  Set<String> excluded = const {},
}) => showDetailSheet<String>(
  context,
  (context) => _CategorySheet(
    snapshot: snapshot,
    kind: kind,
    shared: shared,
    subtitle: subtitle,
    selected: selected,
    title: title,
    excluded: excluded,
  ),
  fullHeight: true,
);

class _CategorySheet extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.kind,
    required this.shared,
    required this.subtitle,
    required this.title,
    required this.excluded,
    this.selected,
  });

  final FinanceSnapshot snapshot;
  final String kind;
  final bool shared;
  final String subtitle;
  final String? selected;
  final String title;
  final Set<String> excluded;

  @override
  ConsumerState<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends ConsumerState<_CategorySheet> {
  final _search = TextEditingController();
  late final Set<String> _open = {
    ?widget.snapshot.categories[widget.selected]?.parentId,
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _choose(String id) => Navigator.of(context).pop(id);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A category made here comes with the next update of the cache.
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    bool allowed(CachedCategory category) =>
        !widget.excluded.contains(category.id) &&
        categoryAllowed(
          snapshot,
          category,
          kind: widget.kind,
          shared: widget.shared,
        );
    final macros = [
      for (final category in snapshot.categories.values)
        if (category.parentId == null &&
            category.kind == widget.kind &&
            !category.archived)
          category,
    ]..sort(byCategoryPosition);
    List<CachedCategory> childrenOf(String macro) => [
      for (final category in snapshot.categories.values)
        if (category.parentId == macro && allowed(category)) category,
    ]..sort(byCategoryPosition);
    // The incomes are on one level: "Varie" is chosen as it is, also with
    // Differenza di cassa under it.
    final flat = widget.kind == 'income';
    final query = _search.text.trim().toLowerCase();
    final recent = [
      for (final category in recentCategories(
        snapshot,
        kind: widget.kind,
        shared: widget.shared,
      ))
        if (allowed(category)) category,
    ];

    final List<Widget> rows;
    if (query.isNotEmpty) {
      rows = [
        for (final macro in macros) ...[
          if (allowed(macro) &&
              (flat || childrenOf(macro.id).isEmpty) &&
              macro.name.toLowerCase().contains(query))
            _CategoryRow(
              label: macro.name,
              selected: macro.id == widget.selected,
              onTap: () => _choose(macro.id),
            ),
          for (final child in childrenOf(macro.id))
            if ('${macro.name} ${child.name}'.toLowerCase().contains(query))
              _CategoryRow(
                label: '${macro.name} › ${child.name}',
                selected: child.id == widget.selected,
                onTap: () => _choose(child.id),
              ),
        ],
      ];
    } else if (flat) {
      rows = [
        for (final macro in macros) ...[
          if (allowed(macro))
            _MacroRow(
              macro: macro,
              count: 0,
              selected: macro.id == widget.selected,
              onTap: () => _choose(macro.id),
            ),
          for (final child in childrenOf(macro.id))
            _CategoryRow(
              label: child.name,
              indent: true,
              selected: child.id == widget.selected,
              onTap: () => _choose(child.id),
            ),
        ],
      ];
    } else {
      rows = [
        for (final macro in macros)
          if (childrenOf(macro.id) case final children
              when children.isNotEmpty) ...[
            _MacroRow(
              macro: macro,
              count: children.length,
              open: _open.contains(macro.id),
              onTap: () => setState(() {
                if (!_open.remove(macro.id)) _open.add(macro.id);
              }),
            ),
            if (_open.contains(macro.id))
              for (final child in children)
                _CategoryRow(
                  label: child.name,
                  indent: true,
                  selected: child.id == widget.selected,
                  onTap: () => _choose(child.id),
                ),
          ] else if (allowed(macro))
            _MacroRow(
              macro: macro,
              count: 0,
              selected: macro.id == widget.selected,
              onTap: () => _choose(macro.id),
            ),
      ];
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      children: [
        SheetTitle(widget.title, subtitle: widget.subtitle),
        const SizedBox(height: AppSpacing.md),
        SearchBar(
          controller: _search,
          hintText: 'Cerca categoria',
          leading: const Icon(Symbols.search_rounded),
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStatePropertyAll(
            scheme.surfaceContainerHighest,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        if (recent.isNotEmpty && query.isEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
            child: Text(
              'Recenti',
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final category in recent)
                FilterChip(
                  selected: category.id == widget.selected,
                  label: Text(categoryLabel(snapshot, category.id)!),
                  onSelected: (_) => _choose(category.id),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (rows.isNotEmpty) EntryGroup(children: rows),
        const SizedBox(height: AppSpacing.xs),
        // Not while merging: a new name is "Rinomina".
        if (widget.excluded.isEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: reachable
                  ? () => unawaited(_newCategory(snapshot, macros))
                  : null,
              icon: const Icon(Symbols.add_rounded),
              label: Text(
                reachable
                    ? 'Nuova categoria'
                    : 'Nuova categoria · '
                          'Serve la connessione',
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _newCategory(
    FinanceSnapshot snapshot,
    List<CachedCategory> macros,
  ) async {
    final id = await showDialog<String>(
      context: context,
      builder: (context) => NewCategoryDialog(
        macros: macros,
        kind: widget.kind,
        personalAllowed: !widget.shared,
      ),
    );
    if (id != null && mounted) _choose(id);
  }
}

/// A macro category: its icon, its name, how many subcategories and the
/// arrow; a macro without subcategories is chosen as it is.
class _MacroRow extends StatelessWidget {
  const new({
    required this.macro,
    required this.count,
    required this.onTap,
    this.open = false,
    this.selected = false,
  });

  final CachedCategory macro;
  final int count;
  final bool open;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    return Semantics(
      expanded: count > 0 ? open : null,
      selected: selected,
      child: Material(
        color: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHigh,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.sm,
                0,
              ),
              child: Row(
                spacing: 14,
                children: [
                  Icon(
                    macroIcons[macro.name.toLowerCase()] ?? defaultCategoryIcon,
                    size: 22,
                    color: variant,
                  ),
                  Expanded(
                    child: Text(macro.name, style: theme.textTheme.bodyLarge),
                  ),
                  if (count > 0) ...[
                    Text(
                      '$count',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: variant,
                      ),
                    ),
                    Icon(
                      open
                          ? Symbols.expand_less_rounded
                          : Symbols.expand_more_rounded,
                      size: 22,
                      color: variant,
                    ),
                  ] else if (selected)
                    Icon(
                      Symbols.check_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A category to choose: a subcategory under its macro, or a result of the
/// search.
class _CategoryRow extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    this.indent = false,
  });

  final String label;
  final bool selected;
  final bool indent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHigh,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                indent ? 52 : AppSpacing.md,
                0,
                AppSpacing.md,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: theme.textTheme.bodyMedium),
                  ),
                  if (selected)
                    Icon(
                      Symbols.check_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Nuova categoria": the name, the macro (one of [macros], or a new one,
/// always shared) and shared or personal. An income is on one level: the
/// name alone, always shared. It pops the id of the category made.
class NewCategoryDialog extends ConsumerStatefulWidget {
  const new({
    required this.macros,
    required this.kind,
    required this.personalAllowed,
    super.key,
  });

  final List<CachedCategory> macros;
  final String kind;

  /// Personal only on a line "Mia".
  final bool personalAllowed;

  @override
  ConsumerState<NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends ConsumerState<NewCategoryDialog> {
  final _name = TextEditingController();
  final _macroName = TextEditingController();

  /// Null: a new macro.
  late String? _macro = widget.macros.firstOrNull?.id;
  bool _personal = false;
  bool _saving = false;
  String? _error;

  static const _newMacro = '';

  @override
  void dispose() {
    _name.dispose();
    _macroName.dispose();
    super.dispose();
  }

  bool get _income => widget.kind == 'income';

  bool get _ready =>
      _name.text.trim().isNotEmpty &&
      (_income || _macro != null || _macroName.text.trim().isNotEmpty);

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final id = const Uuid().v4();
    final newMacro = !_income && _macro == null;
    final parent = _income ? null : _macro ?? const Uuid().v4();
    final result = await ref
        .read(financeControllerProvider.notifier)
        .createCategory(
          id: id,
          parentId: parent,
          name: _name.text.trim(),
          kind: widget.kind,
          personal: _personal && !newMacro,
          newMacro: newMacro ? _macroName.text.trim() : null,
        );
    if (!mounted) return;
    switch (result) {
      case OnlineResult.done:
        Navigator.of(context).pop(id);
      case OnlineResult.duplicate:
        setState(() {
          _saving = false;
          _error = 'Esiste già una categoria con questo nome';
        });
      case OnlineResult.offline:
        setState(() {
          _saving = false;
          _error = 'Serve la connessione';
        });
      case OnlineResult.failed:
        setState(() {
          _saving = false;
          _error = 'Non è stato possibile creare la categoria. Riprova.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final newMacro = _macro == null;
    return AlertDialog(
      title: const Text(newCategoryLabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nome',
                helperText: _income ? 'La vedono tutti i membri' : null,
                errorText: _error,
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (!_income)
              DropdownMenu<String>(
                expandedInsets: EdgeInsets.zero,
                label: const Text('Macrocategoria'),
                initialSelection: _macro ?? _newMacro,
                onSelected: (value) => setState(() {
                  _macro = value == _newMacro ? null : value;
                  if (_macro == null) _personal = false;
                }),
                dropdownMenuEntries: [
                  for (final macro in widget.macros)
                    DropdownMenuEntry(value: macro.id, label: macro.name),
                  const DropdownMenuEntry(
                    value: _newMacro,
                    label: 'Nuova macrocategoria',
                  ),
                ],
              ),
            if (newMacro && !_income)
              TextField(
                controller: _macroName,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nome della macrocategoria',
                  helperText: 'Una macrocategoria è sempre condivisa',
                ),
                onChanged: (_) => setState(() {}),
              ),
            if (!_income)
              SegmentedButton<bool>(
                segments: [
                  const ButtonSegment(value: false, label: Text('Condivisa')),
                  ButtonSegment(
                    value: true,
                    label: const Text('Personale'),
                    enabled: widget.personalAllowed && !newMacro,
                  ),
                ],
                selected: {_personal},
                onSelectionChanged: (value) =>
                    setState(() => _personal = value.single),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: _ready && !_saving ? () => unawaited(_save()) : null,
          child: const Text('Crea'),
        ),
      ],
    );
  }
}

/// A personal category on a line that becomes shared
/// (`docs/spec/dettaglio.md`, E2): "Scegli una categoria condivisa" opens
/// E2 with the shared ones of [kind], "Rendi condivisa «…»" (only with the
/// network) makes [category] shared. The id to use, or null when given up;
/// [onMessage] tells why making it shared did not work.
Future<String?> resolvePersonalCategory(
  BuildContext context,
  WidgetRef ref, {
  required CachedCategory category,
  required String kind,
  required FinanceSnapshot snapshot,
  required String subtitle,
  required ValueChanged<String> onMessage,
}) async {
  const needsNetwork = 'Serve la connessione';
  final name = category.name;
  final reachable = ref.read(financeControllerProvider).reachable;
  final choice = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Categoria personale'),
      content: Text(
        'Questa riga ha una categoria personale ($name). Una spesa '
        'condivisa usa una categoria condivisa.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Scegli una categoria condivisa'),
        ),
        TextButton(
          onPressed: reachable ? () => Navigator.of(context).pop(true) : null,
          child: Text(reachable ? 'Rendi condivisa «$name»' : needsNetwork),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice) {
    final result = await ref
        .read(financeControllerProvider.notifier)
        .shareCategory(category.id);
    if (result == OnlineResult.done) return category.id;
    onMessage(switch (result) {
      OnlineResult.offline => needsNetwork,
      OnlineResult.duplicate =>
        'Esiste già una categoria condivisa con questo nome',
      _ => 'Non è stato possibile renderla condivisa. Riprova.',
    });
    return null;
  }
  return await showCategorySheet(
    context,
    snapshot: snapshot,
    kind: kind,
    shared: true,
    subtitle: subtitle,
  );
}

/// Opens E2 with more than one choice, for the filters of D2
/// (`docs/spec/dettaglio.md`, E2 "Scelta multipla"): expenses and incomes
/// together, the archived ones too. A macro ticked stands for itself and
/// its subcategories. "Applica (N)" gives the ids, null when given up.
Future<Set<String>?> showCategoryFilterSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required Set<String> selected,
}) => showDetailSheet<Set<String>>(
  context,
  (context) => CategoryFilterSheet(snapshot: snapshot, selected: selected),
  fullHeight: true,
);

/// The ids [chosen] after a tap on [id] among [categories]: a macro takes
/// or leaves its subcategories, a subcategory of a macro ticked leaves the
/// macro for its sisters, and the last sister ticked becomes the macro.
Set<String> toggleCategory(
  Set<String> chosen,
  String id,
  Map<String, CachedCategory> categories,
) {
  final category = categories[id];
  if (category == null) return chosen;
  List<String> childrenOf(String macro) => [
    for (final child in categories.values)
      if (child.parentId == macro && !child.archived) child.id,
  ];
  final next = {...chosen};
  final parent = category.parentId;
  if (parent == null || category.archived) {
    if (!next.remove(id)) {
      next
        ..add(id)
        ..removeAll(childrenOf(id));
    }
    return next;
  }
  if (next.contains(parent)) {
    next
      ..remove(parent)
      ..addAll(childrenOf(parent))
      ..remove(id);
    return next;
  }
  if (!next.remove(id)) {
    next.add(id);
    final sisters = childrenOf(parent);
    if (sisters.every(next.contains)) {
      next
        ..removeAll(sisters)
        ..add(parent);
    }
  }
  return next;
}

/// E2 with more than one choice: boxes, a macro half ticked when some of
/// its subcategories are, "Spese", "Entrate", "Archiviate", "Azzera" and
/// "Applica (N)".
class CategoryFilterSheet extends StatefulWidget {
  const new({required this.snapshot, required this.selected, super.key});

  final FinanceSnapshot snapshot;
  final Set<String> selected;

  @override
  State<CategoryFilterSheet> createState() => _CategoryFilterSheetState();
}

class _CategoryFilterSheetState extends State<CategoryFilterSheet> {
  final _search = TextEditingController();
  late Set<String> _chosen = {...widget.selected};

  /// The macros open: at first the ones half ticked.
  late final Set<String> _open = {
    for (final id in widget.selected) ?widget.snapshot.categories[id]?.parentId,
  };

  Map<String, CachedCategory> get _categories => widget.snapshot.categories;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(String id) =>
      setState(() => _chosen = toggleCategory(_chosen, id, _categories));

  List<CachedCategory> _children(String macro) => [
    for (final child in _categories.values)
      if (child.parentId == macro && !child.archived) child,
  ]..sort(byCategoryPosition);

  /// True, false, or null when half ticked.
  bool? _macroValue(CachedCategory macro) {
    if (_chosen.contains(macro.id)) return true;
    return _children(macro.id).any((child) => _chosen.contains(child.id))
        ? null
        : false;
  }

  bool _childValue(CachedCategory child) =>
      _chosen.contains(child.id) || _chosen.contains(child.parentId);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final query = _search.text.trim().toLowerCase();
    List<CachedCategory> macros(String kind) => [
      for (final category in _categories.values)
        if (category.parentId == null &&
            category.kind == kind &&
            !category.archived)
          category,
    ]..sort(byCategoryPosition);
    final archived = [
      for (final category in _categories.values)
        if (category.archived) category,
    ]..sort(byCategoryPosition);
    String path(CachedCategory category) =>
        categoryLabel(widget.snapshot, category.id) ?? category.name;

    List<Widget> section(List<CachedCategory> macros) => [
      for (final macro in macros) ...[
        if (query.isEmpty ||
            macro.name.toLowerCase().contains(query) ||
            _children(macro.id)
                .any((child) => child.name.toLowerCase().contains(query))) ...[
          _BoxRow(
            label: macro.name,
            value: _macroValue(macro),
            onTap: () => _toggle(macro.id),
            open: _children(macro.id).isEmpty
                ? null
                : query.isNotEmpty || _open.contains(macro.id),
            onOpen: () => setState(() {
              if (!_open.remove(macro.id)) _open.add(macro.id);
            }),
          ),
          if (query.isNotEmpty || _open.contains(macro.id))
            for (final child in _children(macro.id))
              if (query.isEmpty ||
                  '${macro.name} ${child.name}'.toLowerCase().contains(query))
                _BoxRow(
                  label: child.name,
                  value: _childValue(child),
                  indent: true,
                  onTap: () => _toggle(child.id),
                ),
        ],
      ],
    ];

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );

    final expenses = section(macros('expense'));
    final incomes = section(macros('income'));
    final old = [
      for (final category in archived)
        if (query.isEmpty || path(category).toLowerCase().contains(query))
          _BoxRow(
            label: path(category),
            value: _chosen.contains(category.id),
            muted: true,
            onTap: () => _toggle(category.id),
          ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              const SheetTitle(
                'Categoria',
                subtitle: 'Filtri di Movimenti · scelta multipla',
              ),
              const SizedBox(height: AppSpacing.md),
              SearchBar(
                controller: _search,
                hintText: 'Cerca categoria',
                leading: const Icon(Symbols.search_rounded),
                elevation: const WidgetStatePropertyAll(0),
                backgroundColor: WidgetStatePropertyAll(
                  scheme.surfaceContainerHighest,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (expenses.isNotEmpty) ...[
                heading('Spese'),
                EntryGroup(children: expenses),
              ],
              if (incomes.isNotEmpty) ...[
                heading('Entrate'),
                EntryGroup(children: incomes),
              ],
              if (old.isNotEmpty) ...[
                heading('Archiviate'),
                EntryGroup(children: old),
              ],
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
        _ApplyBar(
          count: _chosen.length,
          onClear: _chosen.isEmpty ? null : () => setState(_chosen.clear),
          onApply: () => Navigator.of(context).pop({..._chosen}),
        ),
      ],
    );
  }
}

/// A row with a box: a macro (with the arrow that opens it), a
/// subcategory, an archived category, a tag.
class _BoxRow extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    required this.onTap,
    this.indent = false,
    this.muted = false,
    this.open,
    this.onOpen,
  });

  final String label;

  /// Null: half ticked.
  final bool? value;
  final VoidCallback onTap;
  final bool indent;

  /// An archived one: the name in `onSurfaceVariant`.
  final bool muted;

  /// Whether the subcategories show; null without any.
  final bool? open;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final open = this.open;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              indent ? 52 : AppSpacing.xs,
              0,
              AppSpacing.xxs,
              0,
            ),
            child: Row(
              children: [
                Checkbox(
                  tristate: value == null,
                  value: value,
                  onChanged: (_) => onTap(),
                  semanticLabel: label,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: muted ? scheme.onSurfaceVariant : null,
                      ),
                    ),
                  ),
                ),
                if (open != null)
                  IconButton(
                    tooltip: open ? 'Chiudi $label' : 'Apri $label',
                    onPressed: onOpen,
                    icon: Icon(
                      open
                          ? Symbols.expand_less_rounded
                          : Symbols.expand_more_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Azzera" and "Applica (N)", at the bottom of a sheet with more than one
/// choice.
class _ApplyBar extends StatelessWidget {
  const new({
    required this.count,
    required this.onClear,
    required this.onApply,
  });

  final int count;
  final VoidCallback? onClear;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.sm,
      AppSpacing.md,
      AppSpacing.xl,
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(onPressed: onClear, child: const Text('Azzera')),
        FilledButton(
          onPressed: onApply,
          child: Text(count == 0 ? 'Applica' : 'Applica ($count)'),
        ),
      ],
    ),
  );
}

/// The tags in the filters of D2, with their boxes: the archived ones
/// under "Archiviati".
class TagFilterList extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.chosen,
    required this.query,
    required this.onToggle,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final Set<String> chosen;
  final String query;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wanted = query.trim().toLowerCase();
    List<CachedTag> tags({required bool archived}) => [
      for (final tag in snapshot.tags.values)
        if (tag.archived == archived && tag.name.toLowerCase().contains(wanted))
          tag,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final active = tags(archived: false);
    final archived = tags(archived: true);
    Widget rows(List<CachedTag> list, {required bool muted}) => EntryGroup(
      children: [
        for (final tag in list)
          _BoxRow(
            label: tag.name,
            value: chosen.contains(tag.id),
            muted: muted,
            onTap: () => onToggle(tag.id),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active.isNotEmpty) rows(active, muted: false),
        if (archived.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Semantics(
              header: true,
              child: Text(
                'Archiviati',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          rows(archived, muted: true),
        ],
      ],
    );
  }
}

/// Opens the sheet of the tags with more than one choice, for the filters
/// of D2: the archived ones too, "Azzera" and "Applica (N)".
Future<Set<String>?> showTagFilterSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required Set<String> selected,
}) => showDetailSheet<Set<String>>(
  context,
  (context) => _TagFilterSheet(snapshot: snapshot, selected: selected),
  fullHeight: true,
);

class _TagFilterSheet extends StatefulWidget {
  const new({required this.snapshot, required this.selected});

  final FinanceSnapshot snapshot;
  final Set<String> selected;

  @override
  State<_TagFilterSheet> createState() => _TagFilterSheetState();
}

class _TagFilterSheetState extends State<_TagFilterSheet> {
  final _search = TextEditingController();
  late final Set<String> _chosen = {...widget.selected};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              const SheetTitle(
                'Tag',
                subtitle: 'Filtri di Movimenti · scelta multipla',
              ),
              const SizedBox(height: AppSpacing.md),
              SearchBar(
                controller: _search,
                hintText: 'Cerca tag',
                leading: const Icon(Symbols.search_rounded),
                elevation: const WidgetStatePropertyAll(0),
                backgroundColor: WidgetStatePropertyAll(
                  scheme.surfaceContainerHighest,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.md),
              TagFilterList(
                snapshot: widget.snapshot,
                chosen: _chosen,
                query: _search.text,
                onToggle: (id) => setState(() {
                  if (!_chosen.remove(id)) _chosen.add(id);
                }),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
        _ApplyBar(
          count: _chosen.length,
          onClear: _chosen.isEmpty ? null : () => setState(_chosen.clear),
          onApply: () => Navigator.of(context).pop({..._chosen}),
        ),
      ],
    );
  }
}
