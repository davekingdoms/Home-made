import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/money/split_cents.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/detail/tag_sheet.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// "3 movimenti", "1 movimento".
String movementsLabel(int count) =>
    count == 1 ? '1 movimento' : '$count movimenti';

/// "Classifica 3 movimenti", "Classifica 1 movimento".
String classifyLabel(int count) => 'Classifica ${movementsLabel(count)}';

/// The rows chosen in "Da classificare", as "Classifica N movimenti" needs
/// them: the line without a kind of each, all of the same sign.
@immutable
class BulkSelection {
  const new({required this.items});

  final List<TransactionItem> items;

  /// The line to classify of each row.
  List<CachedLine> get lines => [
    for (final item in items) item.linesToClassify.single,
  ];

  int get count => items.length;

  /// Whether every row is an expense (a negative amount).
  bool get expenses => lines.every((line) => line.amountCents < 0);

  /// Whether every row is an income.
  bool get incomes => lines.every((line) => line.amountCents > 0);

  /// Whether the rows can go together: only expenses or only incomes.
  bool get sameSign => items.isNotEmpty && (expenses || incomes);

  /// The sum of the lines, with its sign.
  int get totalCents => lines.fold(0, (sum, line) => sum + line.amountCents);

  /// "3 uscite · −166,39 €", "1 entrata · +45,00 €".
  String get summary {
    final what = expenses
        ? (count == 1 ? '1 uscita' : '$count uscite')
        : (count == 1 ? '1 entrata' : '$count entrate');
    return '$what · ${Money(totalCents).format(sign: MoneySign.always)}';
  }

  /// What E3 splits: the total of the lines, paid by the own member.
  SplitTarget target(String memberId) => SplitTarget(
    total: totalCents.abs(),
    payer: memberId,
    dates: [for (final line in lines) line.movementDate],
  );
}

/// The rows of "Da classificare" whose keys are among [chosen], in the
/// order of the list.
List<TransactionItem> chosenItems(FinanceState finance, Set<String> chosen) {
  final snapshot = finance.snapshot;
  if (snapshot == null) return const [];
  return [
    for (final item in inboxItems(snapshot, marks: lineMarks(finance.ops)))
      if (chosen.contains(item.key) && item.selectable) item,
  ];
}

/// The note under "Classifica" in the selection: why it is off, or why some
/// rows cannot be chosen; null without one.
String? selectionNote(
  List<TransactionItem> list,
  List<TransactionItem> chosen,
) {
  final selection = BulkSelection(items: chosen);
  if (chosen.isNotEmpty && !selection.sameSign) {
    return 'Seleziona solo uscite o solo entrate';
  }
  if (list.any((item) => item.planId != null)) {
    return 'Il piano a rate non si seleziona: si classifica dal suo '
        'dettaglio.';
  }
  return null;
}

/// The choices of "Classifica N movimenti".
@immutable
class BulkDraft {
  const new({
    required this.kind,
    this.categoryId,
    this.shares = const PayerOnlyShares(),
    this.tagIds = const [],
  });

  /// `expense`, `income` or `saving`.
  final String kind;
  final String? categoryId;
  final ShareChoice shares;
  final List<String> tagIds;

  /// Whether it can be sent: a saving, or a kind with its category.
  bool get complete => kind == 'saving' || categoryId != null;

  /// The state of [line]: 730 from the category, in the budget unless the
  /// server left it out (E1.4); a saving only of who paid, without category
  /// or tags.
  LineState stateOf(CachedLine line) => kind == 'saving'
      ? LineState(kind: kind, shares: const PayerOnlyShares())
      : LineState(
          kind: kind,
          categoryId: categoryId,
          shares: shares,
          tagIds: tagIds,
          excludedFromBudget: line.excludedFromBudget,
        );

  BulkDraft copyWith({
    String? kind,
    String? Function()? categoryId,
    ShareChoice? shares,
    List<String>? tagIds,
  }) => BulkDraft(
    kind: kind ?? this.kind,
    categoryId: categoryId == null ? this.categoryId : categoryId(),
    shares: shares ?? this.shares,
    tagIds: tagIds ?? this.tagIds,
  );
}

/// What the snackbars say after "Classifica N movimenti" (D1.8).
List<String> bulkMessages(BulkOutcome outcome, int count) {
  if (!outcome.answered) {
    return ['${movementsLabel(count)} da inviare'];
  }
  final saved = outcome.saved.length;
  final failed = outcome.refused.length + outcome.gone.length;
  final reasons = {
    ...outcome.refused.values,
    if (outcome.gone.isNotEmpty) 'not_found',
  };
  final notDone = failed == 1
      ? '1 non classificato'
      : '$failed non classificati';
  return [
    if (saved > 0) '${movementsLabel(saved)} ${_classified(saved)}',
    if (failed > 0)
      if (reasons.length == 1 && reasons.single == 'conflict')
        '$notDone: modificati altrove'
      else if (reasons.length == 1)
        '$notDone: «${refusalText(reasons.single)}»'
      else
        notDone,
  ];
}

String _classified(int count) => count == 1 ? 'classificato' : 'classificati';

/// Sends [draft] for the rows [items] (D1.8): the selection is locked
/// while it goes; what is saved leaves it, what Supabase refuses stays
/// chosen; without an answer the selection ends and the rows wait to be
/// sent. [messenger] shows the outcome.
Future<void> classifyChosen(
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  List<TransactionItem> items,
  BulkDraft draft,
) async {
  final views = ref.read(transactionsViewControllerProvider.notifier);
  final selection = BulkSelection(items: items);
  views.setClassifying(on: true);
  final BulkOutcome outcome;
  try {
    outcome = await ref.read(financeControllerProvider.notifier).classifyMany({
      for (final line in selection.lines) line.id: draft.stateOf(line),
    });
  } finally {
    views.setClassifying(on: false);
  }
  final keep = {
    for (final item in items)
      if (item.linesToClassify.any(
        (line) => outcome.refused.containsKey(line.id),
      ))
        item.key,
  };
  if (!outcome.answered || keep.isEmpty) {
    views.endSelection();
  } else {
    views.keepChosen(keep);
  }
  messenger.hideCurrentSnackBar();
  for (final text in bulkMessages(outcome, items.length)) {
    messenger.showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }
}

/// Opens "Classifica N movimenti" from the bottom, for [items].
Future<void> showBulkClassifySheet(
  BuildContext context,
  List<TransactionItem> items,
) {
  final messenger = ScaffoldMessenger.of(context);
  return showDetailSheet<void>(
    context,
    (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height - AppSpacing.xl,
      ),
      child: BulkClassifyForm(
        items: items,
        messenger: messenger,
        onDone: () => Navigator.of(context).maybePop(),
      ),
    ),
  );
}

/// "Classifica N movimenti" (`docs/spec/movimenti.md`, D1.8): Tipo,
/// Categoria, Ripartizione, Tag and the button. A sheet on the phone, the
/// pane on the right of an expanded window ([inPane]).
class BulkClassifyForm extends ConsumerStatefulWidget {
  const new({
    required this.items,
    required this.messenger,
    this.onDone,
    this.inPane = false,
    super.key,
  });

  final List<TransactionItem> items;
  final ScaffoldMessengerState messenger;

  /// After the sending: the sheet closes.
  final VoidCallback? onDone;
  final bool inPane;

  @override
  ConsumerState<BulkClassifyForm> createState() => _BulkClassifyFormState();
}

class _BulkClassifyFormState extends ConsumerState<BulkClassifyForm> {
  late BulkDraft _draft = BulkDraft(
    kind: BulkSelection(items: widget.items).incomes ? 'income' : 'expense',
  );

  void _set(BulkDraft draft) => setState(() => _draft = draft);

  BulkSelection get _selection => BulkSelection(items: widget.items);

  bool _shared(ShareChoice shares, FinanceSnapshot snapshot) =>
      shares is! PayerOnlyShares && manyMembers(snapshot);

  String get _subtitle =>
      '${movementsLabel(_selection.count)} · '
      '${Money(_selection.totalCents).format(sign: MoneySign.always)}';

  Future<void> _chooseCategory(FinanceSnapshot snapshot) async {
    final id = await showCategorySheet(
      context,
      snapshot: snapshot,
      kind: _draft.kind,
      shared: _shared(_draft.shares, snapshot),
      subtitle: _subtitle,
      selected: _draft.categoryId,
    );
    if (id == null || !mounted) return;
    _set(_draft.copyWith(categoryId: () => id));
  }

  /// [shares] chosen: a shared choice keeps only shared tags and asks for
  /// a shared category in place of a personal one, as in E1.
  Future<void> _chooseShares(
    ShareChoice shares,
    FinanceSnapshot snapshot,
  ) async {
    var next = _draft.copyWith(shares: shares);
    if (_shared(shares, snapshot)) {
      next = next.copyWith(
        tagIds: [
          for (final tag in next.tagIds)
            if (snapshot.tags[tag]?.scope == 'shared') tag,
        ],
      );
      final category = snapshot.categories[next.categoryId];
      if (category != null && category.scope == 'personal') {
        final messenger = widget.messenger;
        final id = await resolvePersonalCategory(
          context,
          ref,
          category: category,
          kind: next.kind,
          snapshot: snapshot,
          subtitle: _subtitle,
          onMessage: (text) => messenger.showSnackBar(
            SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
          ),
        );
        if (id == null || !mounted) return;
        next = next.copyWith(categoryId: () => id);
      }
    }
    _set(next);
  }

  Future<void> _custom(FinanceSnapshot snapshot) async {
    final choice = await showGroupSplitSheet(
      context,
      snapshot: snapshot,
      target: _selection.target(snapshot.memberId),
      current: _draft.shares,
      subtitle: _subtitle,
    );
    if (choice == null || !mounted) return;
    await _chooseShares(choice, snapshot);
  }

  Future<void> _chooseTags(FinanceSnapshot snapshot) async {
    final tags = await showTagSheet(
      context,
      snapshot: snapshot,
      shared: _shared(_draft.shares, snapshot),
      selected: _draft.tagIds,
      subtitle: _subtitle,
    );
    if (tags == null || !mounted) return;
    _set(_draft.copyWith(tagIds: tags));
  }

  Future<void> _send() async {
    await classifyChosen(ref, widget.messenger, widget.items, _draft);
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final busy = ref.watch(
      transactionsViewControllerProvider.select((state) => state.classifying),
    );
    if (snapshot == null) return const SizedBox.shrink();
    final selection = _selection;
    final draft = _draft;
    final saving = draft.kind == 'saving';
    final many = manyMembers(snapshot);
    final category = snapshot.categories[draft.categoryId];
    final macro = category?.parentId == null
        ? category
        : snapshot.categories[category!.parentId];
    final label = classifyLabel(selection.count);

    Widget heading(String text) => Semantics(
      header: true,
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    Widget note(String text) => Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 18,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            heading('Tipo'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: widget.inPane ? 320 : double.infinity,
                child: SegmentedButton<String>(
                  expandedInsets: EdgeInsets.zero,
                  segments: [
                    if (selection.incomes)
                      const ButtonSegment(
                        value: 'income',
                        label: Text('Entrata'),
                      )
                    else
                      const ButtonSegment(
                        value: 'expense',
                        label: Text('Spesa'),
                      ),
                    const ButtonSegment(
                      value: 'saving',
                      label: Text('Risparmio'),
                    ),
                  ],
                  selected: {draft.kind},
                  onSelectionChanged: busy
                      ? null
                      : (value) => _set(
                          BulkDraft(
                            kind: value.single,
                            shares: value.single == 'saving'
                                ? const PayerOnlyShares()
                                : draft.shares,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
        if (!saving) ...[
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.xs,
            children: [
              heading('Categoria'),
              _CategoryEntry(
                icon: macro == null
                    ? null
                    : macroIcons[macro.name.toLowerCase()] ??
                          defaultCategoryIcon,
                name: category?.name,
                path: categoryLabel(snapshot, category?.id),
                onTap: busy ? null : () => unawaited(_chooseCategory(snapshot)),
              ),
            ],
          ),
          if (many)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.xs,
              children: [
                heading('Ripartizione'),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    FilterChip(
                      label: const Text('Mia'),
                      selected: draft.shares is PayerOnlyShares,
                      onSelected: busy
                          ? null
                          : (_) => unawaited(
                              _chooseShares(const PayerOnlyShares(), snapshot),
                            ),
                    ),
                    FilterChip(
                      label: const Text('Con tutti'),
                      selected: draft.shares is DefaultShares,
                      onSelected: busy
                          ? null
                          : (_) => unawaited(
                              _chooseShares(const DefaultShares(), snapshot),
                            ),
                    ),
                    FilterChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: AppSpacing.xxs,
                        children: [
                          const Text('Personalizzata'),
                          Icon(
                            Symbols.chevron_right_rounded,
                            size: AppSizes.iconHouse,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      selected: draft.shares is CustomShares,
                      showCheckmark: false,
                      onSelected: busy
                          ? null
                          : (_) => unawaited(_custom(snapshot)),
                    ),
                  ],
                ),
                if (_sharesNote(snapshot, draft.shares) case final text?)
                  note(text),
              ],
            ),
          EntryGroup(
            children: [
              DetailEntry(
                icon: Symbols.sell_rounded,
                title: 'Tag',
                value: tagsLabel(snapshot, draft.tagIds),
                onTap: busy ? null : () => unawaited(_chooseTags(snapshot)),
              ),
            ],
          ),
        ],
        note(
          'Giroconti, rimborsi, anticipi e divisione in righe: uno per uno '
          'dal dettaglio.',
        ),
      ],
    );

    final button = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: Size(
          widget.inPane ? 0 : double.infinity,
          AppSizes.buttonHeight,
        ),
      ),
      onPressed: draft.complete && !busy && selection.sameSign
          ? () => unawaited(_send())
          : null,
      child: busy
          ? Semantics(
              label: 'Invio in corso',
              child: SizedBox.square(
                dimension: AppSizes.iconSmall,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: scheme.onSurface.withValues(
                    alpha: AppOpacities.disabledContent,
                  ),
                ),
              ),
            )
          : Text(label),
    );

    final title = Padding(
      padding: EdgeInsets.fromLTRB(
        widget.inPane ? AppSpacing.xxl : AppSpacing.md,
        widget.inPane ? AppSpacing.xl : 0,
        widget.inPane ? AppSpacing.xxl : AppSpacing.md,
        0,
      ),
      child: SheetTitle(label, subtitle: selection.summary),
    );

    return Column(
      mainAxisSize: widget.inPane ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        Flexible(
          fit: widget.inPane ? FlexFit.tight : FlexFit.loose,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              widget.inPane ? AppSpacing.xxl + AppSpacing.xs : AppSpacing.xl,
              18,
              widget.inPane ? AppSpacing.xxl + AppSpacing.xs : AppSpacing.xl,
              AppSpacing.md,
            ),
            child: form,
          ),
        ),
        if (widget.inPane)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xxl,
              AppSpacing.sm,
              AppSpacing.xxl,
              AppSpacing.xl,
            ),
            child: Align(alignment: Alignment.centerRight, child: button),
          )
        else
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
                child: button,
              ),
            ),
          ),
      ],
    );
  }

  /// "Quote predefinite alla data di ogni movimento (oggi 50/50 con
  /// Bruno)." under "Con tutti".
  String? _sharesNote(FinanceSnapshot snapshot, ShareChoice shares) {
    if (shares is! DefaultShares) return null;
    final today = dateOnly(ref.read(wallClockProvider)());
    final date =
        '${today.year.toString().padLeft(4, '0')}-'
        '${today.month.toString().padLeft(2, '0')}-'
        '${today.day.toString().padLeft(2, '0')}';
    final weights = defaultWeightsAt(snapshot, date);
    const text = 'Quote predefinite alla data di ogni movimento';
    if (weights.isEmpty) return '$text.';
    final me = snapshot.memberId;
    final members = weights.keys.toList()
      ..sort((a, b) {
        if (a == me) return -1;
        if (b == me) return 1;
        return joinedAtOf(snapshot, a).compareTo(joinedAtOf(snapshot, b));
      });
    final percents = splitCents(100, {
      for (final member in members)
        member: (
          weight: weights[member]!,
          joinedAt: joinedAtOf(snapshot, member),
        ),
    }, payer: me);
    final others = [
      for (final member in members)
        if (member != me) memberName(snapshot, member),
    ];
    final split = [for (final member in members) percents[member]].join('/');
    final names = others.length <= 1
        ? others.join()
        : '${others.sublist(0, others.length - 1).join(', ')} e '
              '${others.last}';
    return '$text (oggi $split con $names).';
  }
}

/// The category chosen: its macro icon in a circle, the name and the path,
/// or "Scegli una categoria".
class _CategoryEntry extends StatelessWidget {
  const new({
    required this.icon,
    required this.name,
    required this.path,
    required this.onTap,
  });

  final IconData? icon;
  final String? name;
  final String? path;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = this.name;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppRadii.inner),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              6,
              AppSpacing.sm,
              6,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                SizedBox.square(
                  dimension: 36,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const CircleBorder(),
                      color: name == null
                          ? scheme.surfaceContainerHighest
                          : scheme.secondaryContainer,
                    ),
                    child: Icon(
                      icon ?? Symbols.category_rounded,
                      size: AppSizes.iconSmall,
                      color: name == null
                          ? scheme.onSurfaceVariant
                          : scheme.onSecondaryContainer,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name ?? 'Scegli una categoria',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: name == null ? scheme.onSurfaceVariant : null,
                        ),
                      ),
                      if (name != null && path != null && path != name)
                        Text(
                          path!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Symbols.chevron_right_rounded,
                  size: 22,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The pane on the right of an expanded window during the selection: the
/// form of "Classifica N movimenti", or a word on what to choose.
class BulkClassifyPane extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = ref.watch(financeControllerProvider);
    final chosen = ref.watch(
      transactionsViewControllerProvider.select((state) => state.chosen),
    );
    final items = chosenItems(finance, chosen ?? const {});
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selection = BulkSelection(items: items);
    if (items.isEmpty || !selection.sameSign) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.sm,
            children: [
              Icon(
                Symbols.checklist_rounded,
                size: 48,
                color: scheme.onSurfaceVariant,
              ),
              Text(
                items.isEmpty
                    ? 'Scegli i movimenti da classificare insieme.'
                    : 'Seleziona solo uscite o solo entrate',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }
    // A new choice of rows starts the form again with its kind.
    return BulkClassifyForm(
      key: ValueKey(selection.incomes),
      items: items,
      messenger: ScaffoldMessenger.of(context),
      inPane: true,
    );
  }
}
