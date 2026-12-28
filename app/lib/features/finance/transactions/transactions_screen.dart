import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/chip_arrow_label.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/selection_bar.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/summary/expense_total.dart';
import 'package:homemade/features/finance/transactions/bulk_classify.dart';
import 'package:homemade/features/finance/transactions/filters_sheet.dart';
import 'package:homemade/features/finance/transactions/search_field.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Path of Transactions (D1).
const transactionsPath = '/finance/transactions';

/// The path of the screen on top, the pushed ones included: the address of
/// the router does not follow a push, such as the one of E6.
String shownPath(BuildContext context) =>
    GoRouter.of(context)
        .routerDelegate
        .currentConfiguration
        .last
        .matchedLocation;

/// Whether [path] is a detail of the Transactions tab: E1 or E6.
bool isTransactionsDetail(String path) =>
    path.startsWith('$transactionsPath/') || path.startsWith('/finance/plans/');

/// Width of the list in the double pane, on a window [windowWidth] dp wide
/// (`docs/spec/movimenti.md`, Tablet).
double doublePaneListWidth(double windowWidth) =>
    windowWidth >= 1200 ? 412 : 360;

/// The rows of the view [view] of [snapshot], before the filters, with the
/// labels of the queue [marks].
List<TransactionItem> itemsOf(
  FinanceSnapshot snapshot,
  TransactionsView view, {
  Map<String, LineMark> marks = const {},
}) => view == TransactionsView.inbox
    ? inboxItems(snapshot, marks: marks)
    : allItems(snapshot, marks: marks);

/// The rows D1 shows: the view with its filters or, while something is
/// searched, every day from the start date with the accounts and the
/// filters of D2 (D1.9). Null before the first update.
List<TransactionItem>? shownItems(
  FinanceState finance,
  TransactionsViewState views,
) {
  final snapshot = finance.snapshot;
  if (snapshot == null) return null;
  final all = itemsOf(snapshot, views.view, marks: lineMarks(finance.ops));
  final query = views.query?.trim() ?? '';
  final filtered = filterItems(
    all,
    views.current,
    snapshot: snapshot,
    ignorePeriod: query.isNotEmpty,
  );
  final found = query.isEmpty
      ? filtered
      : [
          for (final item in filtered)
            if (matchesSearch(item, snapshot, query)) item,
        ];
  // A PayPal payment is one row: its charge only in the description.
  return withoutFundingCharges(found, snapshot);
}

/// The total row of [items] (D1.7), in "Tutti" when the kind is only
/// Spesa; null otherwise.
ExpenseTotal? shownTotal(
  FinanceSnapshot snapshot,
  TransactionsViewState views,
  List<TransactionItem> items,
) {
  if (views.view != TransactionsView.all || !views.current.lines.expensesOnly) {
    return null;
  }
  // The new movements still on the device do not count yet
  // (`docs/spec/inserimento.md`, "Movimenti non inviati").
  return expenseTotal(
    [
      for (final item in items)
        for (final line in item.lines)
          if (!snapshot.queued.contains(line.transactionId)) line,
    ],
    snapshot.shares,
    memberId: snapshot.memberId,
    startDate: snapshot.memberStartDate,
  );
}

/// Whether the total row says both numbers: with only the shared lines the
/// whole total and the own share differ (`docs/spec/movimenti.md`, D1.7).
bool showsBothTotals(TransactionFilters filters, {required bool many}) =>
    many && setEquals(filters.lines.split, const {SplitFilter.shared});

/// The text of the total row: "Tua quota: 812,00 €", with one member
/// "Totale: 812,00 €", with only the shared lines "Totale 412,00 € · Tua
/// quota 206,00 €".
String totalLabel(
  ExpenseTotal total,
  TransactionFilters filters, {
  required bool many,
}) {
  final own = Money(total.cents).format();
  if (showsBothTotals(filters, many: many)) {
    return 'Totale ${Money(total.wholeCents).format()} · Tua quota $own';
  }
  return '${many ? 'Tua quota' : 'Totale'}: $own';
}

/// Query of E1 opened from "Da classificare": the counter and the next one
/// to classify (`docs/spec/dettaglio.md`, E1.5).
const fromInbox = 'inbox';

/// The path of E1 of [transactionId]; [inbox] when it opens from "Da
/// classificare".
String detailPath(String transactionId, {bool inbox = false}) =>
    '$transactionsPath/$transactionId${inbox ? '?from=$fromInbox' : ''}';

/// The path of E6 of [planId]; [inbox] when it opens from "Da
/// classificare".
String planPath(String planId, {bool inbox = false}) =>
    '/finance/plans/$planId${inbox ? '?from=$fromInbox' : ''}';

/// "8", "99+".
String countLabel(int count) => count > 99 ? '99+' : '$count';

/// The values of `split` that open "Tutti" from the Summary (D2.2):
/// `/finance/transactions?view=all&split=shared`; the own incomes with
/// `kind=income` in its place.
const Map<String, SplitFilter> summarySplits = {
  'shared': SplitFilter.shared,
  'personal': SplitFilter.personal,
};

/// Transactions with their detail (`docs/spec/movimenti.md`, Tablet): on an
/// expanded window the list on the left and [child], the navigator of E1
/// and E6, in the pane on the right, or during the multiple selection the
/// form of "Classifica N movimenti"; otherwise [child] alone, where the
/// list is the first page and the details go above it.
///
/// An address with `view=all` and `split` or `kind` (from the Summary, D2.2)
/// puts its filters on "Tutti", then leaves the address of the list.
class TransactionsLayout extends ConsumerStatefulWidget {
  const new({required this.child, this.uri, super.key});

  final Widget child;
  final Uri? uri;

  @override
  ConsumerState<TransactionsLayout> createState() => _TransactionsLayoutState();
}

class _TransactionsLayoutState extends ConsumerState<TransactionsLayout> {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(TransactionsLayout old) {
    super.didUpdateWidget(old);
    if (old.uri != widget.uri) _open();
  }

  /// The filters of the Summary, once for each address that brings them.
  void _open() {
    final query = widget.uri?.queryParameters ?? const {};
    final split = summarySplits[query['split']];
    final lines = split != null
        ? LineFilters.fromSummary(split)
        : query['kind'] == 'income'
        ? const LineFilters.ownIncome()
        : null;
    if (query['view'] != 'all' || lines == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(transactionsViewControllerProvider.notifier)
          .openFromSummary(lines);
      GoRouter.of(context).go(transactionsPath);
    });
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (WindowClass.of(context) != WindowClass.expanded) return child;
    final selecting = ref.watch(
      transactionsViewControllerProvider.select((state) => state.selecting),
    );
    final location = shownPath(context);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: doublePaneListWidth(MediaQuery.sizeOf(context).width),
          child: TransactionsList(
            doublePane: true,
            detailOpen: isTransactionsDetail(location),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Material(
              color: scheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.card),
              ),
              clipBehavior: Clip.antiAlias,
              // The snackbars of the detail stay in the pane, next to
              // "Classifica", also when it passes to the next one.
              child: selecting
                  ? const BulkClassifyPane()
                  : ScaffoldMessenger(child: child),
            ),
          ),
        ),
      ],
    );
  }
}

/// The first page of the Transactions tab: the list, or in the double pane
/// the empty pane.
class TransactionsPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) =>
      WindowClass.of(context) == WindowClass.expanded
      ? const TransactionsEmptyPane()
      : const TransactionsList();
}

/// The pane on the right without a row chosen: nothing is chosen by itself.
class TransactionsEmptyPane extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final view = ref.watch(
      transactionsViewControllerProvider.select((state) => state.view),
    );
    final done =
        snapshot != null &&
        view == TransactionsView.inbox &&
        inboxItems(snapshot).isEmpty;
    return done
        ? const _Message(
            icon: Symbols.task_alt_rounded,
            title: 'Tutto classificato',
            text: 'I movimenti nuovi arrivano dalla banca tre volte al giorno.',
            accent: true,
          )
        : const _Message(
            icon: Symbols.receipt_long_rounded,
            text: 'Scegli un movimento per vederne il dettaglio.',
          );
  }
}

/// The top of Transactions (`docs/spec/movimenti.md`, D1.2, D1.8, D1.9):
/// "‹ Finanze" with "Seleziona" (in "Da classificare") and Cerca; the bar
/// of the selection while rows are chosen; the field of the search. In the
/// bar of the section ([inShell]) or at the top of the list of the double
/// pane.
class TransactionsBar extends ConsumerWidget implements PreferredSizeWidget {
  const new({this.inShell = false, super.key});

  final bool inShell;

  @override
  Size get preferredSize => const Size.fromHeight(AppSizes.topBarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(transactionsViewControllerProvider);
    final controller = ref.read(transactionsViewControllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    Widget top(Widget child, Color color) => inShell
        ? Material(
            color: color,
            child: SafeArea(bottom: false, child: child),
          )
        : child;

    if (views.chosen case final chosen?) {
      return top(
        SelectionBar(
          count: chosen.length,
          onClose: views.classifying ? null : controller.endSelection,
          onAll: views.classifying
              ? null
              : () {
                  final shown =
                      shownItems(ref.read(financeControllerProvider), views) ??
                      const [];
                  controller.choose([
                    for (final item in shown)
                      if (item.selectable) item.key,
                  ], on: true);
                },
        ),
        scheme.surfaceContainerHigh,
      );
    }
    if (views.searching) {
      return top(const TransactionsSearchField(), scheme.surface);
    }
    final status = financeStatusText(
      ref.watch(financeControllerProvider.select((state) => state.freshness)),
    );
    final inbox = views.view == TransactionsView.inbox;
    final row = SizedBox(
      height: AppSizes.topBarHeight,
      child: Row(
        children: [
          const SizedBox(width: AppSpacing.xxs),
          const FinanceBackButton(),
          const Spacer(),
          if (status != null)
            Flexible(
              flex: 1000,
              child: FinanceStatusChip(
                status,
                padding: inbox ? AppSpacing.xxs : AppSpacing.xs,
              ),
            ),
          if (inbox)
            TextButton(
              onPressed: controller.startSelection,
              child: const Text('Seleziona'),
            ),
          IconButton(
            tooltip: 'Cerca movimenti',
            onPressed: () => controller.search(''),
            icon: const Icon(Symbols.search_rounded),
          ),
          const SizedBox(width: AppSpacing.xxs),
        ],
      ),
    );
    return top(row, scheme.surface);
  }
}

/// The bottom of the multiple selection on a compact or medium window:
/// "Classifica N movimenti", which opens its sheet.
class TransactionsSelectionBottom extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = ref.watch(financeControllerProvider);
    final views = ref.watch(transactionsViewControllerProvider);
    final chosen = chosenItems(finance, views.chosen ?? const {});
    final shown = shownItems(finance, views) ?? const [];
    final selection = BulkSelection(items: chosen);
    return SelectionActionBar(
      label: chosen.isEmpty ? 'Classifica' : classifyLabel(chosen.length),
      note: selectionNote(shown, chosen),
      onPressed: chosen.isEmpty || !selection.sameSign || views.classifying
          ? null
          : () => unawaited(showBulkClassifySheet(context, chosen)),
    );
  }
}

/// Transactions (D1): the two views, the period, the accounts and the
/// filters, the search, the total row, the rows by day and the multiple
/// selection (`docs/spec/movimenti.md`, D1).
class TransactionsList extends ConsumerStatefulWidget {
  const new({this.doublePane = false, this.detailOpen = false, super.key});

  /// Whether the list is on the left of the double pane: the row whose
  /// detail is open is marked.
  final bool doublePane;

  /// Whether a detail is open in the pane.
  final bool detailOpen;

  @override
  ConsumerState<TransactionsList> createState() => _TransactionsListState();
}

class _TransactionsListState extends ConsumerState<TransactionsList> {
  late TransactionsView _view;
  late ScrollController _scroll;

  TransactionsViewController get _views =>
      ref.read(transactionsViewControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _view = ref.read(transactionsViewControllerProvider).view;
    _scroll = ScrollController(initialScrollOffset: _views.offsetOf(_view));
    // The cache is updated whenever Transactions opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_reload());
    });
  }

  @override
  void dispose() {
    _saveOffset();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() =>
      ref.read(financeControllerProvider.notifier).refresh();

  /// Pull to refresh: the own banks synced by hand (H-9), then the cache.
  Future<void> _refresh() async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final outcome = await ref.read(manualSyncProvider.notifier).syncAll();
    if (outcome != null && mounted) {
      showSyncOutcome(messenger, outcome, router: router, ref: ref);
    }
  }

  void _saveOffset() {
    if (_scroll.hasClients) _views.saveOffset(_view, _scroll.offset);
  }

  /// Each view keeps where it was scrolled to.
  void _show(TransactionsView view) {
    if (view == _view) return;
    _saveOffset();
    _views.show(view);
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final views = ref.watch(transactionsViewControllerProvider);
    final today = dateOnly(ref.watch(wallClockProvider)());
    if (views.view != _view) {
      final old = _scroll;
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _view = views.view;
      _scroll = ScrollController(initialScrollOffset: _views.offsetOf(_view));
    }
    final snapshot = finance.snapshot;
    final filters = views.current;
    final all = snapshot == null
        ? null
        : itemsOf(snapshot, _view, marks: lineMarks(finance.ops));
    final items = shownItems(finance, views);
    final theme = Theme.of(context);
    final searching = views.searching;
    final selecting = views.selecting;

    // The rows chosen that left "Da classificare" leave the selection.
    if (views.chosen case final chosen? when all != null) {
      final present = {for (final item in all) item.key};
      if (!chosen.every(present.contains)) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _views.keepChosen(present),
        );
      }
    }

    final total = snapshot == null || items == null
        ? null
        : shownTotal(snapshot, views, items);

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!searching && !selecting)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text('Movimenti', style: theme.textTheme.headlineLarge),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: _ViewChoice(
            view: _view,
            unclassified: finance.unclassified ?? 0,
            onChanged: views.classifying ? null : _show,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xxs,
          ),
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              // The search covers every day: the period does not apply.
              if (!searching)
                ActionChip(
                  label: ChipArrowLabel(periodLabel(filters.period, today)),
                  onPressed: () => unawaited(_choosePeriod(filters, today)),
                ),
              ActionChip(
                label: ChipArrowLabel(accountsLabel(filters, snapshot)),
                onPressed: snapshot == null
                    ? null
                    : () => unawaited(_chooseAccounts(snapshot)),
              ),
              if (_view == TransactionsView.all && snapshot != null) ...[
                FilterChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpacing.xxs,
                    children: [
                      Text(
                        filters.lines.count == 0
                            ? 'Filtri'
                            : 'Filtri · ${filters.lines.count}',
                      ),
                      const Icon(
                        Symbols.tune_rounded,
                        size: AppSizes.iconHouse,
                      ),
                    ],
                  ),
                  showCheckmark: false,
                  selected: !filters.lines.isEmpty,
                  onSelected: (_) =>
                      unawaited(_chooseFilters(finance, views, snapshot)),
                ),
                for (final chip in filterChips(filters.lines, snapshot))
                  InputChip(
                    label: Text(chip.label),
                    selected: true,
                    showCheckmark: false,
                    deleteButtonTooltipMessage: 'Togli ${chip.label}',
                    onPressed: () =>
                        unawaited(_chooseFilters(finance, views, snapshot)),
                    onDeleted: () => _views.setFilters(
                      filters.copyWith(lines: chip.without()),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (total != null && snapshot != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              0,
            ),
            child: TotalRow(
              label: totalLabel(total, filters, many: manyMembers(snapshot)),
              count: total.count == 1
                  ? '1 movimento'
                  : '${total.count} movimenti',
              stacked: showsBothTotals(filters, many: manyMembers(snapshot)),
            ),
          ),
      ],
    );

    final List<Widget> body;
    if (snapshot == null || items == null || all == null) {
      body = [
        if (finance.freshness == FinanceFreshness.failed)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _Message(
              icon: Symbols.cloud_off_rounded,
              title: 'Movimenti non disponibili',
              action: FilledButton.tonal(
                style: context.buttonStyles.tonal,
                onPressed: () => unawaited(_reload()),
                child: const Text('Riprova'),
              ),
            ),
          )
        else
          const SliverToBoxAdapter(child: _LoadingRows()),
      ];
    } else {
      body = _body(snapshot, all, items, views, today);
    }

    final list = RefreshIndicator(
      onRefresh: _refresh,
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          _saveOffset();
          return false;
        },
        child: CustomScrollView(
          key: ValueKey(_view),
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: header),
            ...body,
            // Room for the "+" button above the bottom bar.
            if (!widget.doublePane)
              const SliverToBoxAdapter(
                child: SizedBox(height: AppSizes.fab + AppSpacing.xl),
              ),
          ],
        ),
      ),
    );
    if (!widget.doublePane) return ContentColumn(child: list);
    // On the left of the double pane the list has the top bar of the tab.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TransactionsBar(),
        Expanded(child: list),
      ],
    );
  }

  List<Widget> _body(
    FinanceSnapshot snapshot,
    List<TransactionItem> all,
    List<TransactionItem> items,
    TransactionsViewState views,
    DateTime today,
  ) {
    final filters = views.current;
    final start = dateOnly(DateTime.parse(snapshot.memberStartDate));
    final beforeStart = today.isBefore(start);
    final hasBank = snapshot.accounts.values.any(
      (account) => const {'bank', 'card', 'paypal'}.contains(account.kind),
    );
    final empty = inboxItems(snapshot).isEmpty && allItems(snapshot).isEmpty;
    final defaults =
        filters.accountIds.isEmpty &&
        (_view == TransactionsView.inbox
            ? filters.period.isAll
            : filters ==
                  TransactionFilters.initial(TransactionsView.all, today));
    final query = views.query?.trim() ?? '';

    Widget? message;
    if (beforeStart) {
      message = _Message(
        icon: Symbols.event_upcoming_rounded,
        text:
            'La casa parte il ${formatItalianDayInYear(start, today)}. '
            'I movimenti compaiono da quel giorno.',
      );
    } else if (empty && !hasBank) {
      message = _Message(
        icon: Symbols.account_balance_rounded,
        title: 'Collega la tua banca',
        text: 'Oppure aggiungi una spesa con +',
        action: FilledButton.tonal(
          style: context.buttonStyles.tonal,
          onPressed: () => context.go(screenByCode('H1').location!),
          child: const Text('Collega la tua banca'),
        ),
      );
    } else if (items.isEmpty && query.isNotEmpty) {
      message = _Message(
        icon: Symbols.search_off_rounded,
        title: 'Nessun movimento trovato per «$query»',
      );
    } else if (items.isEmpty) {
      message = _view == TransactionsView.inbox && all.isEmpty && defaults
          ? const _Message(
              icon: Symbols.task_alt_rounded,
              title: 'Tutto classificato',
              text:
                  'I movimenti nuovi arrivano dalla banca tre volte al giorno.',
              accent: true,
            )
          : _Message(
              icon: Symbols.filter_alt_off_rounded,
              title: 'Nessun movimento con questi filtri',
              action: TextButton(
                onPressed: _views.clearFilters,
                child: const Text('Togli i filtri'),
              ),
            );
    }

    final entries = groupByDay(items, today);
    // The rows of each day, for a press on its header.
    final days = <int, List<TransactionItem>>{};
    int? day;
    for (final (index, entry) in entries.indexed) {
      if (entry is DayHeader) day = index;
      if (entry is ItemEntry && day != null) {
        (days[day] ??= []).add(entry.item);
      }
    }
    final selected = views.selectedKey;
    final chosen = views.chosen;
    final inbox = _view == TransactionsView.inbox;
    return [
      if (message != null && items.isEmpty)
        SliverFillRemaining(hasScrollBody: false, child: message)
      else if (message != null)
        SliverToBoxAdapter(child: message),
      SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) => switch (entries[index]) {
          MonthHeader(:final label) => _Header(label, month: true),
          DayHeader(:final label) => _Header(
            label,
            onPress: inbox ? () => _chooseDay(days[index] ?? const []) : null,
          ),
          ItemEntry(:final item) => _row(item, selected, chosen, inbox),
        },
      ),
    ];
  }

  Widget _row(
    TransactionItem item,
    String? selected,
    Set<String>? chosen,
    bool inbox,
  ) {
    final RowCheck? check;
    var secondLine = item.secondLine;
    if (chosen == null) {
      check = null;
    } else if (!item.selectable) {
      check = RowCheck.disabled;
      if (item.planId == null) secondLine = 'Si classifica dal dettaglio';
    } else {
      check = chosen.contains(item.key) ? RowCheck.on : RowCheck.off;
    }
    return TransactionRow(
      key: ValueKey(item.key),
      icon: item.icon,
      classified: item.classified,
      title: item.title,
      subtitle: item.subtitle,
      secondLine: secondLine,
      amount: item.amount,
      tone: switch (item.tone) {
        AmountTone.income => TransactionRowTone.income,
        AmountTone.expense => TransactionRowTone.expense,
        AmountTone.offBudget => TransactionRowTone.offBudget,
        AmountTone.muted => TransactionRowTone.muted,
      },
      share: item.share,
      tags: item.tags,
      semanticLabel: item.semanticLabel,
      selected:
          chosen == null &&
          widget.doublePane &&
          widget.detailOpen &&
          selected == item.key,
      check: check,
      onTap: switch (check) {
        null => () => _open(item),
        RowCheck.disabled => null,
        final RowCheck state => () => _views.choose([
          item.key,
        ], on: state == RowCheck.off),
      },
      onLongPress: inbox && chosen == null
          ? () => _views.startSelection({if (item.selectable) item.key})
          : null,
    );
  }

  /// A press on the header of a day: its rows are chosen, or left when they
  /// all were.
  void _chooseDay(List<TransactionItem> items) {
    final keys = [
      for (final item in items)
        if (item.selectable) item.key,
    ];
    final chosen = ref.read(transactionsViewControllerProvider).chosen;
    if (chosen == null) {
      _views.startSelection(keys.toSet());
      return;
    }
    _views.choose(keys, on: !keys.every(chosen.contains));
  }

  /// Opens E1, or E6 for a plan: above the list, or in the pane.
  void _open(TransactionItem item) {
    final router = GoRouter.of(context);
    _views.select(item.key);
    if (item.planId case final planId?) {
      final location = planPath(planId, inbox: _view == TransactionsView.inbox);
      if (widget.detailOpen) {
        unawaited(router.pushReplacement<void>(location));
      } else {
        unawaited(router.push<void>(location));
      }
      return;
    }
    router.go(
      detailPath(item.transactionId!, inbox: _view == TransactionsView.inbox),
    );
  }

  /// D2: the filters of "Tutti", with "Mostra N movimenti" counted on the
  /// rows of the period and the accounts.
  Future<void> _chooseFilters(
    FinanceState finance,
    TransactionsViewState views,
    FinanceSnapshot snapshot,
  ) async {
    final filters = views.current;
    final rows = filterItems(
      allItems(snapshot, marks: lineMarks(finance.ops)),
      filters.copyWith(lines: const LineFilters()),
    );
    final chosen = await showFiltersSheet(
      context,
      snapshot: snapshot,
      initial: filters.lines,
      count: (lines) => withoutFundingCharges([
        for (final item in rows)
          if (lineFiltersMatch(lines, item, snapshot)) item,
      ], snapshot).length,
    );
    if (chosen == null || !mounted) return;
    final now = ref.read(transactionsViewControllerProvider).current;
    _views.setFilters(now.copyWith(lines: chosen));
  }

  Future<void> _choosePeriod(TransactionFilters filters, DateTime today) =>
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (context) => _PeriodSheet(
          initial: filters.period,
          today: today,
          onChosen: (period) =>
              _views.setFilters(filters.copyWith(period: period)),
        ),
      );

  Future<void> _chooseAccounts(FinanceSnapshot snapshot) =>
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (context) => _AccountsSheet(snapshot: snapshot),
      );
}

/// Text of the period chip: "Tutto il periodo", "Novembre", "Novembre 2025",
/// or the one of a period that comes from the Analysis: "Luglio – settembre
/// 2025".
String periodLabel(TransactionPeriod period, DateTime today) {
  final (from, to) = (period.from, period.to);
  if (from == null || to == null) return 'Tutto il periodo';
  final month = period.month;
  if (month == null) return AnalysisPeriod.of(from, to).label;
  final label = monthLabel(month);
  return month.year == today.year ? label.split(' ').first : label;
}

/// Text of the accounts chip: "Tutti i conti", the one account, "2 conti".
String accountsLabel(TransactionFilters filters, FinanceSnapshot? snapshot) {
  final ids = filters.accountIds;
  if (ids.isEmpty) return 'Tutti i conti';
  if (ids.length == 1) {
    return (snapshot == null
            ? null
            : accountName(snapshot.accounts, ids.single)) ??
        '1 conto';
  }
  return '${ids.length} conti';
}

/// "Da classificare" with its number, and "Tutti".
class _ViewChoice extends StatelessWidget {
  const new({
    required this.view,
    required this.unclassified,
    required this.onChanged,
  });

  final TransactionsView view;
  final int unclassified;

  /// Null while "Classifica N movimenti" is sending.
  final ValueChanged<TransactionsView>? onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<TransactionsView>(
    showSelectedIcon: false,
    expandedInsets: EdgeInsets.zero,
    segments: [
      ButtonSegment(
        value: TransactionsView.inbox,
        label: Semantics(
          label: unclassified > 0
              ? 'Da classificare, $unclassified'
              : 'Da classificare',
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.xs - 2,
            children: [
              const Flexible(child: Text('Da classificare')),
              if (unclassified > 0)
                Badge(label: Text(countLabel(unclassified))),
            ],
          ),
        ),
      ),
      const ButtonSegment(value: TransactionsView.all, label: Text('Tutti')),
    ],
    selected: {view},
    onSelectionChanged: onChanged == null
        ? null
        : (selection) => onChanged!(selection.single),
  );
}

/// A header of the list: a day, or a month. A long press on a day, or a
/// tap during the selection, chooses its rows ([onPress]).
class _Header extends ConsumerWidget {
  const new(this.label, {this.month = false, this.onPress});

  final String label;
  final bool month;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selecting = ref.watch(
      transactionsViewControllerProvider.select((state) => state.selecting),
    );
    final press = onPress;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xxs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: month
              ? theme.textTheme.titleMedium
              : theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
        ),
      ),
    );
    if (press == null) return header;
    return Semantics(
      onTapHint: selecting ? 'seleziona il giorno' : null,
      child: InkWell(
        onTap: selecting ? press : null,
        onLongPress: press,
        child: header,
      ),
    );
  }
}

/// A message in place of the list, with an optional action.
class _Message extends StatelessWidget {
  const new({
    required this.icon,
    this.title,
    this.text,
    this.action,
    this.accent = false,
  });

  final IconData icon;
  final String? title;
  final String? text;
  final Widget? action;

  /// The icon in `primary` instead of `onSurfaceVariant`.
  final bool accent;

  /// Size of the icon of a message.
  static const iconSize = 48.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxl + AppSpacing.xs,
        vertical: AppSpacing.xl,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.sm,
          children: [
            Icon(
              icon,
              size: iconSize,
              color: accent ? scheme.primary : scheme.onSurfaceVariant,
            ),
            if (title case final title?)
              Text(
                title,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
            if (text case final text?)
              Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ?action,
          ],
        ),
      ),
    );
  }
}

/// Headers and rows as still shapes while the first update runs.
class _LoadingRows extends StatelessWidget {
  const new();

  static const _rows = 6;

  @override
  Widget build(BuildContext context) {
    final shape = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: shape,
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
    );
    return Semantics(
      label: 'Caricamento dei movimenti',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: bar(64, 16),
            ),
            for (var i = 0; i < _rows; i++)
              SizedBox(
                height: AppSizes.listRowMinHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: Row(
                    spacing: AppSpacing.md,
                    children: [
                      Container(
                        width: AppSizes.listAvatar,
                        height: AppSizes.listAvatar,
                        decoration: ShapeDecoration(
                          shape: const CircleBorder(),
                          color: shape,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: AppSpacing.xs,
                          children: [bar(140, 14), bar(96, 12)],
                        ),
                      ),
                      bar(56, 14),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The period: a month with the arrows, or every day. A choice applies at
/// once.
class _PeriodSheet extends StatefulWidget {
  const new({
    required this.initial,
    required this.today,
    required this.onChosen,
  });

  final TransactionPeriod initial;
  final DateTime today;
  final ValueChanged<TransactionPeriod> onChosen;

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late TransactionPeriod _period = widget.initial;

  /// The month the arrows show.
  late TransactionPeriod _month = TransactionPeriod.month(
    // A period of the Analysis may end after today.
    switch (widget.initial.to) {
      final to? when to.isBefore(widget.today) => to,
      _ => widget.today,
    },
  );

  void _choose(TransactionPeriod period) {
    setState(() => _period = period);
    widget.onChosen(period);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final last = TransactionPeriod.month(widget.today);
    final month = _month.month!;
    final monthSelected = _period == _month;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('Periodo', style: theme.textTheme.titleLarge),
            ),
            Material(
              color: monthSelected
                  ? scheme.secondaryContainer
                  : Colors.transparent,
              shape: const StadiumBorder(),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Mese precedente',
                    onPressed: () {
                      _month = _month.shift(-1);
                      _choose(_month);
                    },
                    icon: const Icon(Symbols.chevron_left_rounded),
                  ),
                  Expanded(
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => _choose(_month),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppSizes.minTouchTarget,
                        ),
                        child: Center(
                          child: Text(
                            monthLabel(month),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mese successivo',
                    onPressed: _month == last
                        ? null
                        : () {
                            _month = _month.shift(1);
                            _choose(_month);
                          },
                    icon: const Icon(Symbols.chevron_right_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            ListTile(
              shape: const StadiumBorder(),
              selected: _period.isAll,
              selectedTileColor: scheme.secondaryContainer,
              selectedColor: scheme.onSecondaryContainer,
              title: const Text('Tutto il periodo'),
              trailing: _period.isAll
                  ? const Icon(Symbols.check_rounded)
                  : null,
              onTap: () {
                _choose(const TransactionPeriod.all());
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The own accounts, more than one at a time. A choice applies at once.
class _AccountsSheet extends ConsumerWidget {
  const new({required this.snapshot});

  final FinanceSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final filters = ref.watch(
      transactionsViewControllerProvider.select((state) => state.current),
    );
    final views = ref.read(transactionsViewControllerProvider.notifier);
    String name(CachedAccount account) =>
        accountLabel(snapshot.accounts.values, account);
    final accounts = snapshot.accounts.values.toList()
      ..sort((a, b) => name(a).compareTo(name(b)));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Text('Conti', style: theme.textTheme.titleLarge),
              ),
              CheckboxListTile(
                title: const Text('Tutti i conti'),
                value: filters.accountIds.isEmpty,
                onChanged: (_) =>
                    views.setFilters(filters.copyWith(accountIds: const {})),
              ),
              for (final account in accounts)
                CheckboxListTile(
                  title: Text(name(account)),
                  value: filters.accountIds.contains(account.id),
                  onChanged: (checked) => views.setFilters(
                    filters.copyWith(
                      accountIds: checked ?? false
                          ? {...filters.accountIds, account.id}
                          : ({...filters.accountIds}..remove(account.id)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
