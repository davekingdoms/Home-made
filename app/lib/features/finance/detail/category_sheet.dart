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

int _byPosition(CachedCategory a, CachedCategory b) {
  final byPosition = a.position.compareTo(b.position);
  return byPosition != 0 ? byPosition : a.name.compareTo(b.name);
}

/// Opens E2 for a line of [kind]; [shared] when the line has the share of
/// another member. The id chosen, or null.
Future<String?> showCategorySheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required String kind,
  required bool shared,
  required String subtitle,
  String? selected,
}) => showDetailSheet<String>(
  context,
  (context) => _CategorySheet(
    snapshot: snapshot,
    kind: kind,
    shared: shared,
    subtitle: subtitle,
    selected: selected,
  ),
  fullHeight: true,
);

class _CategorySheet extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.kind,
    required this.shared,
    required this.subtitle,
    this.selected,
  });

  final FinanceSnapshot snapshot;
  final String kind;
  final bool shared;
  final String subtitle;
  final String? selected;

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
    bool allowed(CachedCategory category) => categoryAllowed(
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
    ]..sort(_byPosition);
    List<CachedCategory> childrenOf(String macro) => [
      for (final category in snapshot.categories.values)
        if (category.parentId == macro && allowed(category)) category,
    ]..sort(_byPosition);
    final query = _search.text.trim().toLowerCase();
    final recent = recentCategories(
      snapshot,
      kind: widget.kind,
      shared: widget.shared,
    );

    final List<Widget> rows;
    if (query.isNotEmpty) {
      rows = [
        for (final macro in macros) ...[
          if (childrenOf(macro.id).isEmpty &&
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
        SheetTitle('Categoria', subtitle: widget.subtitle),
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
      builder: (context) => _NewCategoryDialog(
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
/// always shared) and shared or personal. It pops the id of the category
/// made.
class _NewCategoryDialog extends ConsumerStatefulWidget {
  const new({
    required this.macros,
    required this.kind,
    required this.personalAllowed,
  });

  final List<CachedCategory> macros;
  final String kind;

  /// Personal only on a line "Mia".
  final bool personalAllowed;

  @override
  ConsumerState<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends ConsumerState<_NewCategoryDialog> {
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

  bool get _ready =>
      _name.text.trim().isNotEmpty &&
      (_macro != null || _macroName.text.trim().isNotEmpty);

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final id = const Uuid().v4();
    final newMacro = _macro == null;
    final parent = _macro ?? const Uuid().v4();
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
      title: const Text('Nuova categoria'),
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
              decoration: InputDecoration(labelText: 'Nome', errorText: _error),
              onChanged: (_) => setState(() => _error = null),
            ),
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
            if (newMacro)
              TextField(
                controller: _macroName,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nome della macrocategoria',
                  helperText: 'Una macrocategoria è sempre condivisa',
                ),
                onChanged: (_) => setState(() {}),
              ),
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
