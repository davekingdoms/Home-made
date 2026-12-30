import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/income_sheet.dart';
import 'package:homemade/features/finance/analytics/period_sheet.dart';
import 'package:homemade/features/finance/analytics/recurring_sheet.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_pages.dart';
import 'package:homemade/features/finance/savings/piggy_bank_cards.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show planPath, transactionsPath;
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Path of the Analysis (G1), and of the reports (G2).
const analysisPath = '/finance/analytics';
const reportsPath = '$analysisPath/reports';

/// Analysis (G1, `docs/spec/analisi.md`): the third tab of Finanze.
///
/// An address with `month` or `view=personal`, from a notification, opens
/// there; then it leaves the address of the tab.
class AnalysisScreen extends ConsumerStatefulWidget {
  const new({this.uri, super.key});

  final Uri? uri;

  @override
  ConsumerState<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends ConsumerState<AnalysisScreen> {
  GoRouter? _router;
  bool _onTop = true;

  AnalysisController get _controller =>
      ref.read(analysisControllerProvider.notifier);

  DateTime get _today => dateOnly(ref.read(wallClockProvider)());

  @override
  void initState() {
    super.initState();
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_openLink()) unawaited(_controller.open());
      unawaited(_readPiggyBanks());
      unawaited(_readHistory());
    });
  }

  @override
  void didUpdateWidget(AnalysisScreen old) {
    super.didUpdateWidget(old);
    if (old.uri == widget.uri) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openLink();
    });
  }

  /// Opens the month and the view of a notification, if the address has them.
  bool _openLink() {
    final query = widget.uri?.queryParameters ?? const {};
    final month = AnalysisPeriod.monthOf(query['month']);
    final personal = query['view'] == AnalysisView.personal.name;
    if (month == null && !personal) return false;
    if (personal) _controller.chooseView(AnalysisView.personal);
    unawaited(_controller.open(month));
    context.go(analysisPath);
    return true;
  }

  Future<void> _readPiggyBanks() =>
      ref.read(piggyBanksControllerProvider.notifier).refresh();

  Future<void> _readHistory() =>
      ref.read(historyControllerProvider.notifier).refreshTotals();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router == _router) return;
    _router?.routerDelegate.removeListener(_routeChanged);
    _router = router?..routerDelegate.addListener(_routeChanged);
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_routeChanged);
    super.dispose();
  }

  /// Back on G1 from another screen: its changes show.
  void _routeChanged() {
    final path = _router?.routerDelegate.currentConfiguration.uri.path;
    final onTop = path == analysisPath;
    if (onTop && !_onTop && mounted) {
      unawaited(_controller.refresh());
      unawaited(_readPiggyBanks());
      unawaited(_readHistory());
    }
    _onTop = onTop;
  }

  /// Pull to refresh: every own bank, then the numbers again.
  Future<void> _syncAll() async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final outcome = await ref.read(manualSyncProvider.notifier).syncAll();
    unawaited(_readPiggyBanks());
    unawaited(_readHistory());
    await _controller.refresh();
    if (outcome != null && mounted) {
      showSyncOutcome(messenger, outcome, router: router, ref: ref);
    }
  }

  Future<void> _choosePeriod(
    AnalysisPeriod period,
    AnalysisOverview overview,
  ) async {
    final chosen = await showDetailSheet<AnalysisPeriod>(
      context,
      (context) => AnalysisPeriodSheet(
        initial: period,
        start: overview.startDate,
        today: _today,
      ),
    );
    if (chosen != null && mounted) {
      unawaited(_controller.choosePeriod(chosen));
    }
  }

  void _openCategory(String id, AnalysisState state) {
    ref
        .read(transactionsViewControllerProvider.notifier)
        .openFromAnalysis(
          from: state.period.from,
          to: state.period.to,
          categoryId: id,
          split: state.shownView == AnalysisView.shared
              ? SplitFilter.shared
              : null,
        );
    context.go(transactionsPath);
  }

  void _openInbox() {
    ref
        .read(transactionsViewControllerProvider.notifier)
        .show(TransactionsView.inbox);
    context.go(transactionsPath);
  }

  /// E6 goes above the list of Movimenti, as from the list itself.
  void _openPlan(String planId) {
    final router = GoRouter.of(context)..go(transactionsPath);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(router.push<void>(planPath(planId))),
    );
  }

  Future<void> _openIncome(
    AnalysisIncome income,
    AnalysisOverview overview,
    AnalysisPeriod period,
  ) => showDetailSheet<void>(
    context,
    (context) =>
        IncomeSheet(income: income, overview: overview, period: period),
  );

  Future<void> _openRecurring(
    RecurringExpense expense, {
    required bool ownPart,
    required DateTime today,
  }) async {
    final action = await showDetailSheet<RecurringAction>(
      context,
      (context) =>
          RecurringSheet(expense: expense, ownPart: ownPart, today: today),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case RecurringAction.movements:
        ref
            .read(transactionsViewControllerProvider.notifier)
            .openForCounterparty(expense.counterparty);
        context.go(transactionsPath);
      case RecurringAction.notRecurring:
        await setRecurringWithUndo(
          _controller,
          ScaffoldMessenger.of(context),
          expense.counterparty,
          recurring: false,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    // A sync that ends elsewhere (the hub, Conti) shows here too.
    ref.listen(manualSyncProvider.select((state) => state.finished), (_, _) {
      unawaited(_controller.refresh());
      unawaited(_readHistory());
    });
    final state = ref.watch(analysisControllerProvider);
    final preferences = ref.watch(preferencesStoreProvider);
    final overview = state.overview;
    // Of the device: the last read may be of a day before.
    final today = _today;
    final start = overview?.startDate;

    return RefreshIndicator(
      onRefresh: _syncAll,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              0,
              AppSpacing.screenMargin,
              AppSpacing.xl,
            ),
            sliver: SliverToBoxAdapter(
              child: ContentColumn(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.cardGap,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xxs,
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Analisi',
                          style: Theme.of(context).textTheme.headlineLarge,
                        ),
                      ),
                    ),
                    if (overview != null && !overview.alone)
                      SegmentedButton<AnalysisView>(
                        showSelectedIcon: false,
                        expandedInsets: EdgeInsets.zero,
                        segments: const [
                          ButtonSegment(
                            value: AnalysisView.shared,
                            label: Text('Comune'),
                          ),
                          ButtonSegment(
                            value: AnalysisView.personal,
                            label: Text('Personale'),
                          ),
                        ],
                        selected: {state.view},
                        onSelectionChanged: (selection) =>
                            _controller.chooseView(selection.single),
                      ),
                    _PeriodRow(
                      period: state.period,
                      before: start == null ? null : state.period.before(start),
                      after: state.period.after(today),
                      onChosen: (period) =>
                          unawaited(_controller.choosePeriod(period)),
                      onOpen:
                          overview == null || today.isBefore(overview.startDate)
                          ? null
                          : () => unawaited(
                              _choosePeriod(state.period, overview),
                            ),
                    ),
                    if (state.freshness
                        case HubFreshness.offline || HubFreshness.notUpdated
                        when state.numbers != null ||
                            state.freshness == HubFreshness.offline)
                      AnalysisFreshnessChip(state.freshness),
                    ListenableBuilder(
                      listenable: preferences,
                      builder: (context, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpacing.cardGap,
                        children: _content(state, preferences),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(AnalysisState state, PreferencesStore preferences) {
    final overview = state.overview;
    final numbers = state.numbers;
    final spending = state.spending;
    if (overview != null && _today.isBefore(overview.startDate)) {
      return [NotStartedMessage(start: overview.startDate, today: _today)];
    }
    if (overview == null || numbers == null || spending == null) {
      return switch (state.freshness) {
        HubFreshness.loading || HubFreshness.fresh => const [AnalysisLoading()],
        HubFreshness.offline => const [
          AnalysisMessage(
            icon: Symbols.cloud_off_rounded,
            title: analysisOfflineTitle,
            text: analysisOfflineText,
          ),
        ],
        HubFreshness.notUpdated => [
          AnalysisMessage(
            icon: Symbols.error_rounded,
            title: analysisErrorText,
            action: FilledButton(
              onPressed: () {
                unawaited(_controller.choosePeriod(state.period));
                unawaited(_readHistory());
              },
              child: const Text('Riprova'),
            ),
          ),
        ],
      };
    }
    final shared = state.shownView == AnalysisView.shared;
    final ownPart = state.ownPart;
    // Alone everything is "Personale", also what was shared with who left.
    bool ofView({required bool shared}) =>
        overview.alone || shared == (state.shownView == AnalysisView.shared);
    final plans = [
      for (final plan in overview.installments)
        if (ofView(shared: plan.shared) && (!ownPart || plan.ownLeftCents > 0))
          plan,
    ];
    final recurring = [
      for (final expense in overview.recurring)
        if (ofView(shared: expense.shared)) expense,
    ];
    final savings = [
      for (final bank
          in ref.watch(piggyBanksControllerProvider).data?.active ??
              const <PiggyBank>[])
        // Before its first entry there is nothing to compare.
        if (ofView(shared: bank.shared) &&
            bank.quarterOf(state.period.to).isNotEmpty)
          bank,
    ];
    final empty = spending.categories.isEmpty;
    final cards = [
      if (!empty) ...[
        if ((spending.yearAgoCents, spending.yearDifferenceCents) case (
          final cents?,
          final difference?,
        ))
          YearAgoCard(
            cents: cents,
            differenceCents: difference,
            period: state.period,
            today: numbers.today,
          ),
        CategoriesCard(
          categories: spending.categories,
          kind: preferences.value.categoryChart,
          onCategory: (id) => _openCategory(id, state),
        ),
      ],
      // One month alone would say the number at the top again.
      if (spending.months.length > 1 &&
          spending.months.any((month) => month.cents != 0))
        MonthsCard(
          months: spending.months,
          end: state.period.to,
          today: numbers.today,
        ),
      if (shared && (!empty || numbers.income.cents != 0))
        IncomeCard(
          income: numbers.income,
          onTotal: () =>
              unawaited(_openIncome(numbers.income, overview, state.period)),
        ),
      if (plans.isNotEmpty)
        InstallmentsCard(plans: plans, ownPart: ownPart, onPlan: _openPlan),
      if (recurring.isNotEmpty)
        RecurringCard(
          expenses: recurring,
          ownPart: ownPart,
          today: overview.today,
          onExpense: (expense) => unawaited(
            _openRecurring(expense, ownPart: ownPart, today: overview.today),
          ),
        ),
      if (savings.isNotEmpty)
        PiggyBanksHistoryCard(
          title: shared ? sharedPiggyBanksTitle : ownPiggyBanksTitle,
          banks: savings,
          end: state.period.to,
          onOpen: (id) => context.go(piggyBankPath(id)),
        ),
      // The accounts are of their owner: never in Comune.
      if (!shared &&
          ref.watch(
            historyControllerProvider.select(
              (history) => HistoryTotalsCard.has(
                history,
                state.period.from,
                state.period.to,
              ),
            ),
          ))
        HistoryTotalsCard(from: state.period.from, to: state.period.to),
    ];
    return [
      // Without spending what is left still says something.
      if (!empty || (!shared && numbers.leftCents != null))
        SpendingHero(
          state: state,
          overview: overview,
          numbers: numbers,
          spending: spending,
          onPart: _controller.choosePart,
        )
      else
        AnalysisMessage(
          icon: Symbols.bar_chart_rounded,
          title: noSpendingText,
          compact: cards.isNotEmpty,
        ),
      ...cards,
      if (overview.unclassified > 0)
        _UnclassifiedRow(count: overview.unclassified, onTap: _openInbox),
    ];
  }
}

/// Saves what the member says of [counterparty] and tells it in a snackbar
/// of [messenger], with "Annulla" that goes back to what they said before.
Future<void> setRecurringWithUndo(
  AnalysisController controller,
  ScaffoldMessengerState messenger,
  String counterparty, {
  required bool recurring,
}) async {
  final before = controller.choiceOf(counterparty);
  Future<bool> save(bool? value) async {
    try {
      await controller.setRecurring(counterparty, recurring: value);
      return true;
    } on Object catch (error) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              error is! Error &&
                      RemoteFailure.of(error) == RemoteFailure.connection
                  ? analysisOfflineTitle
                  : 'Non salvato: riprova',
            ),
          ),
        );
      return false;
    }
  }

  if (!await save(recurring)) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          recurring
              ? 'Segnata come ricorrente'
              : 'Tolta dalle spese ricorrenti',
        ),
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () => unawaited(save(before)),
        ),
      ),
    );
}

/// The period with the arrows for the one before and the one after; the
/// middle opens the sheet.
class _PeriodRow extends StatelessWidget {
  const new({
    required this.period,
    required this.before,
    required this.after,
    required this.onChosen,
    required this.onOpen,
  });

  final AnalysisPeriod period;
  final AnalysisPeriod? before;
  final AnalysisPeriod? after;
  final ValueChanged<AnalysisPeriod> onChosen;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget arrow(IconData icon, String tooltip, AnalysisPeriod? to) =>
        IconButton(
          tooltip: tooltip,
          onPressed: to == null ? null : () => onChosen(to),
          icon: Icon(icon),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        arrow(Symbols.chevron_left_rounded, 'Periodo precedente', before),
        Flexible(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurface,
              disabledForegroundColor: theme.colorScheme.onSurface,
              textStyle: theme.textTheme.titleMedium,
              minimumSize: const Size.square(AppSizes.minTouchTarget),
              padding: const EdgeInsetsDirectional.only(
                start: AppSpacing.md,
                end: AppSpacing.xs,
              ),
            ),
            onPressed: onOpen,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                Flexible(
                  child: Text(period.label, textAlign: TextAlign.center),
                ),
                const Icon(Symbols.arrow_drop_down_rounded),
              ],
            ),
          ),
        ),
        arrow(Symbols.chevron_right_rounded, 'Periodo successivo', after),
      ],
    );
  }
}

/// "3 movimenti da classificare non sono contati": to Movimenti.
class _UnclassifiedRow extends StatelessWidget {
  const new({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.small),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              child: Row(
                spacing: AppSpacing.xs,
                children: [
                  Expanded(
                    child: Text(
                      unclassifiedNote(count),
                      style: theme.textTheme.bodySmall?.copyWith(color: color),
                    ),
                  ),
                  Icon(Symbols.chevron_right_rounded, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
