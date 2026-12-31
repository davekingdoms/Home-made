import 'dart:async';

import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The kinds of the filter "Tipo", in order; Conguaglio only with two
/// members or more.
const _kinds = [
  'expense',
  'income',
  'saving',
  'transfer',
  'settlement',
  'advance',
  'refund',
  'repayment',
];

/// The members of the chips of [snapshot]: the active ones and, when [has]
/// says they have lines, the ones who left; the own member first.
List<String> filterMembers(
  FinanceSnapshot snapshot,
  bool Function(String memberId) has, {
  bool withMe = true,
}) {
  final me = snapshot.memberId;
  final members =
      [
        for (final member in snapshot.members.values)
          if ((withMe || member.id != me) && (member.active || has(member.id)))
            member,
      ]..sort((a, b) {
        if (a.id == me) return -1;
        if (b.id == me) return 1;
        return joinedAtOf(snapshot, a.id).compareTo(joinedAtOf(snapshot, b.id));
      });
  return [for (final member in members) member.id];
}

/// A chip of an active filter of D1, with the "✕" that takes it away.
typedef FilterChipValue = ({String label, LineFilters Function() without});

/// The chips of the filters of [filters] (`docs/spec/movimenti.md`, D2.1):
/// one for each value chosen, in the order of the sheet.
List<FilterChipValue> filterChips(LineFilters filters, FinanceSnapshot s) {
  String name(String id) => id == s.memberId ? 'te' : memberName(s, id);
  return [
    for (final kind in _kinds)
      if (filters.kinds.contains(kind))
        (
          label: kindNames[kind]!,
          without: () =>
              filters.copyWith(kinds: {...filters.kinds}..remove(kind)),
        ),
    for (final split in SplitFilter.values)
      if (filters.split.contains(split))
        (
          label: splitFilterNames[split]!,
          without: () =>
              filters.copyWith(split: {...filters.split}..remove(split)),
        ),
    for (final id in filters.paidBy)
      (
        label: 'Pagato da ${name(id)}',
        without: () =>
            filters.copyWith(paidBy: {...filters.paidBy}..remove(id)),
      ),
    for (final id in filters.sharedWith)
      (
        label: 'Con ${name(id)}',
        without: () =>
            filters.copyWith(sharedWith: {...filters.sharedWith}..remove(id)),
      ),
    for (final id in filters.categoryIds)
      (
        label: s.categories[id]?.name ?? 'Categoria',
        without: () =>
            filters.copyWith(categoryIds: {...filters.categoryIds}..remove(id)),
      ),
    for (final id in filters.tagIds)
      (
        label: s.tags[id]?.name ?? 'Tag',
        without: () =>
            filters.copyWith(tagIds: {...filters.tagIds}..remove(id)),
      ),
    if (filters.only730)
      (label: 'Solo 730', without: () => filters.copyWith(only730: false)),
    if (filters.onlyReimbursable)
      (
        label: 'Solo rimborsabili',
        without: () => filters.copyWith(onlyReimbursable: false),
      ),
  ];
}

/// "Mostra 24 movimenti", "Mostra 1 movimento".
String showLabel(int count) =>
    count == 1 ? 'Mostra 1 movimento' : 'Mostra $count movimenti';

/// Opens D2 on [initial]; [count] gives how many rows a choice shows. The
/// filters to apply, or null when given up.
Future<LineFilters?> showFiltersSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required LineFilters initial,
  required int Function(LineFilters filters) count,
}) => showDetailSheet<LineFilters>(
  context,
  (context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height - AppSpacing.xl,
    ),
    child: FiltersSheet(snapshot: snapshot, initial: initial, count: count),
  ),
);

/// D2 (`docs/spec/movimenti.md`, D2): Ripartizione, Pagato da, Condivisa
/// con, Tipo, Categoria, Tag and Altro; at the bottom "Azzera" and "Mostra N
/// movimenti", with N counted on the cache at every choice.
class FiltersSheet extends StatefulWidget {
  const new({
    required this.snapshot,
    required this.initial,
    required this.count,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final LineFilters initial;
  final int Function(LineFilters filters) count;

  @override
  State<FiltersSheet> createState() => _FiltersSheetState();
}

class _FiltersSheetState extends State<FiltersSheet> {
  late LineFilters _filters = widget.initial;

  FinanceSnapshot get _s => widget.snapshot;

  void _set(LineFilters filters) => setState(() => _filters = filters);

  Set<T> _toggled<T>(Set<T> values, T value) => values.contains(value)
      ? ({...values}..remove(value))
      : {...values, value};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final many = manyMembers(_s);
    final filters = _filters;
    final payers = {for (final line in _s.lines) line.paidByMemberId};
    final holders = {
      for (final shares in _s.shares.values)
        for (final share in shares) share.memberId,
    };

    Widget section(String title, List<Widget> chips) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: chips,
        ),
      ],
    );

    Widget chip(String label, {required bool on, required VoidCallback tap}) =>
        FilterChip(label: Text(label), selected: on, onSelected: (_) => tap());

    final categories = filters.categoryIds;
    final tags = filters.tagIds;
    final shown = widget.count(filters);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.xs,
          ),
          child: SheetTitle('Filtri'),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xxs,
              AppSpacing.xl,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 18,
              children: [
                if (many) ...[
                  section('Ripartizione', [
                    for (final split in SplitFilter.values)
                      chip(
                        splitFilterNames[split]!,
                        on: filters.split.contains(split),
                        tap: () => _set(
                          filters.copyWith(
                            split: _toggled(filters.split, split),
                          ),
                        ),
                      ),
                  ]),
                  section('Pagato da', [
                    for (final id in filterMembers(_s, payers.contains))
                      chip(
                        memberName(_s, id),
                        on: filters.paidBy.contains(id),
                        tap: () => _set(
                          filters.copyWith(
                            paidBy: _toggled(filters.paidBy, id),
                          ),
                        ),
                      ),
                  ]),
                  section('Condivisa con', [
                    for (final id in filterMembers(
                      _s,
                      holders.contains,
                      withMe: false,
                    ))
                      chip(
                        memberName(_s, id),
                        on: filters.sharedWith.contains(id),
                        tap: () => _set(
                          filters.copyWith(
                            sharedWith: _toggled(filters.sharedWith, id),
                          ),
                        ),
                      ),
                  ]),
                ],
                section('Tipo', [
                  for (final kind in _kinds)
                    if (kind != 'settlement' || many)
                      chip(
                        kindNames[kind]!,
                        on: filters.kinds.contains(kind),
                        tap: () => _set(
                          filters.copyWith(
                            kinds: _toggled(filters.kinds, kind),
                          ),
                        ),
                      ),
                ]),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.xs,
                  children: [
                    EntryGroup(
                      children: [
                        DetailEntry(
                          icon: Symbols.category_rounded,
                          title: 'Categoria',
                          value: categories.isEmpty
                              ? 'Tutte'
                              : categories.length == 1
                              ? '1 scelta'
                              : '${categories.length} scelte',
                          onTap: () => unawaited(_chooseCategories()),
                        ),
                        DetailEntry(
                          icon: Symbols.sell_rounded,
                          title: 'Tag',
                          value: tags.isEmpty
                              ? 'Tutti'
                              : tags.length == 1
                              ? '1 scelto'
                              : '${tags.length} scelti',
                          onTap: () => unawaited(_chooseTags()),
                        ),
                      ],
                    ),
                    if (categories.isNotEmpty || tags.isNotEmpty)
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final id in categories)
                            InputChip(
                              label: Text(_s.categories[id]?.name ?? ''),
                              deleteButtonTooltipMessage: 'Togli',
                              onDeleted: () => _set(
                                filters.copyWith(
                                  categoryIds: {...categories}..remove(id),
                                ),
                              ),
                            ),
                          for (final id in tags)
                            InputChip(
                              label: Text(_s.tags[id]?.name ?? ''),
                              deleteButtonTooltipMessage: 'Togli',
                              onDeleted: () => _set(
                                filters.copyWith(tagIds: {...tags}..remove(id)),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Altro',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    _Toggle(
                      'Solo detraibili 730',
                      value: filters.only730,
                      onChanged: (on) => _set(filters.copyWith(only730: on)),
                    ),
                    _Toggle(
                      'Solo rimborsabili',
                      value: filters.onlyReimbursable,
                      onChanged: (on) =>
                          _set(filters.copyWith(onlyReimbursable: on)),
                    ),
                    _Toggle(
                      'Mostra anche fuori dal bilancio',
                      value: filters.withExcluded,
                      onChanged: (on) =>
                          _set(filters.copyWith(withExcluded: on)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.lg,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: filters.isEmpty
                        ? null
                        : () => _set(const LineFilters()),
                    child: const Text('Azzera'),
                  ),
                  Flexible(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, AppSizes.buttonHeight),
                      ),
                      onPressed: () => Navigator.of(context).pop(filters),
                      child: Text(
                        showLabel(shown),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _chooseCategories() async {
    final chosen = await showCategoryFilterSheet(
      context,
      snapshot: _s,
      selected: _filters.categoryIds,
    );
    if (chosen == null || !mounted) return;
    _set(_filters.copyWith(categoryIds: chosen));
  }

  Future<void> _chooseTags() async {
    final chosen = await showTagFilterSheet(
      context,
      snapshot: _s,
      selected: _filters.tagIds,
    );
    if (chosen == null || !mounted) return;
    _set(_filters.copyWith(tagIds: chosen));
  }
}

/// A switch of "Altro", the whole row a target.
class _Toggle extends StatelessWidget {
  const new(this.title, {required this.value, required this.onChanged});

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    value: value,
    onChanged: onChanged,
  );
}
