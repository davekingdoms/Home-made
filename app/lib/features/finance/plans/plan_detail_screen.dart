import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/money/split_cents.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/share_list.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// An instalment of a plan arrived as a movement: its transaction and the
/// line that holds the instalment.
typedef Instalment = ({CachedTransaction transaction, CachedLine line});

/// The instalments of [plan] in the cache, by date.
List<Instalment> instalmentsOf(FinanceSnapshot snapshot, CachedPlan plan) {
  final lines = {
    for (final line in snapshot.lines)
      if (line.installmentPlanId == plan.id && line.deletedAt == null)
        line.transactionId: line,
  };
  return [
    for (final transaction in snapshot.transactions.values)
      if (transaction.installmentPlanId == plan.id &&
          lines[transaction.id] != null)
        (transaction: transaction, line: lines[transaction.id]!),
  ]..sort((a, b) {
    final byDate = a.transaction.movementDate.compareTo(
      b.transaction.movementDate,
    );
    return byDate != 0 ? byDate : a.transaction.id.compareTo(b.transaction.id);
  });
}

/// The date of the default shares of [plan] (`classify_plan`): the
/// purchase, or the start date of the owner when it came before.
String planDate(FinanceSnapshot snapshot, CachedPlan plan) =>
    plan.purchaseDate.compareTo(snapshot.memberStartDate) >= 0
    ? plan.purchaseDate
    : snapshot.memberStartDate;

/// The choice of the shares saved on [plan]: "Mia" without weights.
ShareChoice planShares(FinanceSnapshot snapshot, CachedPlan plan) {
  final weights = snapshot.planShares[plan.id] ?? const {};
  if (weights.isEmpty ||
      (weights.length == 1 && weights.keys.single == snapshot.memberId)) {
    return const PayerOnlyShares();
  }
  return CustomShares(weights);
}

/// Instalment plan detail (E6, `docs/spec/dettaglio.md`), the minimal part
/// of PR 5.5: the plan, its category and shares with `classify_plan`, the
/// instalments. Only the plans of the own accounts are in the cache.
/// [fromInbox] when it opened from "Da classificare": the counter, and the
/// next one after "Classifica". On an expanded window it sits in the pane
/// of the double pane, without the bar.
class PlanDetailScreen extends ConsumerStatefulWidget {
  const new({required this.planId, this.fromInbox = false, super.key});

  final String planId;
  final bool fromInbox;

  @override
  ConsumerState<PlanDetailScreen> createState() => _PlanDetailScreenState();
}

class _PlanDetailScreenState extends ConsumerState<PlanDetailScreen> {
  /// The choices of a plan to classify, until "Classifica".
  String? _categoryId;
  ShareChoice? _shares;
  bool _saving = false;

  FinanceController get _controller =>
      ref.read(financeControllerProvider.notifier);

  void _snack(String text) {
    final embedded = WindowClass.of(context) == WindowClass.expanded;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          margin: embedded
              ? const EdgeInsets.fromLTRB(32, 0, 200, AppSpacing.lg)
              : null,
        ),
      );
  }

  /// `classify_plan` with [categoryId] and [shares]; the outcome as a
  /// snackbar. True when saved.
  Future<bool> _save(
    CachedPlan plan,
    FinanceSnapshot snapshot,
    String categoryId,
    ShareChoice shares, {
    required bool inbox,
  }) async {
    setState(() => _saving = true);
    final outcome = await _controller.direct<PlanResult>(
      lineIds: {
        for (final instalment in instalmentsOf(snapshot, plan))
          instalment.line.id,
      },
      stillValid: (saved) => saved.plans.containsKey(plan.id),
      call: (saved) => ref
          .read(classificationRemoteProvider)
          .classifyPlan(
            planId: plan.id,
            version: saved.plans[plan.id]?.version ?? plan.version,
            categoryId: categoryId,
            shares: shares.toJson(),
          ),
      outcome: (answer) => answer.result,
    );
    if (!mounted) return false;
    setState(() => _saving = false);
    final left = outcome.value?.notClassified ?? 0;
    final done = inbox
        ? 'Classificato'
        : left == 0
        ? 'Piano classificato'
        : left == 1
        ? 'Piano classificato · 1 rata da classificare a parte'
        : 'Piano classificato · $left rate da classificare a parte';
    _snack(directMessage(outcome, done: done));
    return outcome.status == DirectStatus.done;
  }

  Future<void> _chooseCategory(
    CachedPlan plan,
    FinanceSnapshot snapshot,
    ShareChoice shares,
    String? selected,
  ) async {
    final weights = targetWeights(shares, _target(plan, snapshot), snapshot);
    final id = await showCategorySheet(
      context,
      snapshot: snapshot,
      kind: 'expense',
      shared: weights.keys.any((member) => member != snapshot.memberId),
      subtitle: _subtitle(plan),
      selected: selected,
    );
    if (id == null || !mounted || id == selected) return;
    if (plan.categoryId == null) {
      setState(() => _categoryId = id);
    } else {
      await _save(plan, snapshot, id, shares, inbox: false);
    }
  }

  Future<void> _chooseShares(
    CachedPlan plan,
    FinanceSnapshot snapshot,
    ShareChoice shares,
    String? categoryId,
  ) async {
    final choice = await showGroupSplitSheet(
      context,
      snapshot: snapshot,
      target: _target(plan, snapshot),
      current: shares,
      subtitle: _subtitle(plan),
    );
    if (choice == null || !mounted) return;
    if (plan.categoryId == null || categoryId == null) {
      setState(() => _shares = choice);
    } else {
      await _save(plan, snapshot, categoryId, choice, inbox: false);
    }
  }

  SplitTarget _target(CachedPlan plan, FinanceSnapshot snapshot) => SplitTarget(
    total: plan.totalCents,
    payer: snapshot.memberId,
    dates: [planDate(snapshot, plan)],
  );

  String _subtitle(CachedPlan plan) =>
      '${plan.merchant} · Piano in ${plan.installmentsCount} rate · '
      '${Money(plan.totalCents).format()}';

  /// "Classifica": the plan, then the next one from "Da classificare".
  Future<void> _classify(
    CachedPlan plan,
    FinanceSnapshot snapshot,
    String categoryId,
    ShareChoice shares,
  ) async {
    final before = inboxList(
      ref.read(financeControllerProvider),
      ref.read(transactionsViewControllerProvider),
    );
    final saved = await _save(
      plan,
      snapshot,
      categoryId,
      shares,
      inbox: widget.fromInbox,
    );
    if (!saved || !mounted || !widget.fromInbox) return;
    _next(before);
  }

  /// The next one to classify after this plan (E1.5): the one after it in
  /// [before], or the first left; without one, back to the list.
  void _next(List<TransactionItem> before) {
    final after = inboxList(
      ref.read(financeControllerProvider),
      ref.read(transactionsViewControllerProvider),
    );
    final left = {for (final item in after) item.key};
    final index = before.indexWhere((item) => item.planId == widget.planId);
    TransactionItem? next;
    for (final item in before.skip(index + 1)) {
      if (left.contains(item.key)) {
        next = item;
        break;
      }
    }
    next ??= after.firstOrNull;
    final views = ref.read(transactionsViewControllerProvider.notifier);
    final router = GoRouter.of(context);
    if (next == null) {
      views.select(null);
      router.go(transactionsPath);
    } else if (next.planId case final plan?) {
      views.select(next.key);
      unawaited(router.pushReplacement<void>(planPath(plan, inbox: true)));
    } else {
      views.select(next.key);
      router.go(detailPath(next.transactionId!, inbox: true));
    }
  }

  void _back(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(transactionsPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final views = ref.watch(transactionsViewControllerProvider);
    final embedded = WindowClass.of(context) == WindowClass.expanded;
    final snapshot = finance.snapshot;
    final plan = snapshot?.plans[widget.planId];
    final offline =
        !finance.reachable || finance.freshness == FinanceFreshness.offline;

    String? counter;
    if (widget.fromInbox && !embedded) {
      final list = inboxList(finance, views);
      final index = list.indexWhere((item) => item.planId == widget.planId);
      if (index >= 0) counter = '${index + 1} di ${list.length}';
    }

    final classified = plan?.categoryId != null;
    final categoryId = plan?.categoryId ?? _categoryId;
    final shares = plan == null || snapshot == null
        ? const PayerOnlyShares()
        : (classified ? planShares(snapshot, plan) : null) ??
              _shares ??
              const PayerOnlyShares();

    final Widget content;
    if (snapshot == null || plan == null) {
      content = snapshot == null && finance.freshness != FinanceFreshness.failed
          ? const Center(child: CircularProgressIndicator())
          : _Unavailable(onRetry: () => unawaited(_controller.refresh()));
    } else {
      content = _content(
        plan,
        snapshot,
        categoryId: categoryId,
        shares: shares,
        offline: offline,
        embedded: embedded,
      );
    }

    final classify = plan != null && !classified
        ? FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: categoryId != null && !offline && !_saving
                ? () =>
                      unawaited(_classify(plan, snapshot!, categoryId, shares))
                : null,
            child: const Text('Classifica'),
          )
        : null;

    if (embedded) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 56,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [if (offline) const FinanceStatusChip('Offline')],
              ),
            ),
            Expanded(child: content),
            if (classify != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.sm,
                  AppSpacing.xl,
                  AppSpacing.lg,
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(width: 200, child: classify),
                ),
              ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: AppSizes.topBarHeight,
              child: Row(
                children: [
                  const SizedBox(width: AppSpacing.xxs),
                  IconButton(
                    tooltip: 'Indietro',
                    onPressed: () => _back(context),
                    icon: const Icon(Symbols.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Center(
                      child: counter == null
                          ? null
                          : Text(
                              counter,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.amount,
                            ),
                    ),
                  ),
                  if (offline)
                    const FinanceStatusChip('Offline')
                  else
                    const SizedBox(width: AppSizes.minTouchTarget + 4),
                ],
              ),
            ),
            Expanded(child: ContentColumn(child: content)),
          ],
        ),
      ),
      bottomNavigationBar: classify == null
          ? null
          : SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.maxContentWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.xl,
                    ),
                    child: classify,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _content(
    CachedPlan plan,
    FinanceSnapshot snapshot, {
    required String? categoryId,
    required ShareChoice shares,
    required bool offline,
    required bool embedded,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final padding = embedded ? 32.0 : AppSpacing.md;
    final count = plan.installmentsCount;
    final arrived = instalmentsOf(snapshot, plan);
    final before = plan.installmentsBeforeStart.clamp(0, count);
    final paid = (before + arrived.length).clamp(0, count);
    final beforeStart =
        plan.purchaseDate.compareTo(snapshot.memberStartDate) < 0;
    final account = accountName(snapshot.accounts, plan.accountId);
    final classified = plan.categoryId != null;
    final many = manyMembers(snapshot);
    final weights = targetWeights(shares, _target(plan, snapshot), snapshot);
    final cents = splitCents(plan.totalCents, {
      for (final MapEntry(:key, :value) in weights.entries)
        key: (weight: value, joinedAt: joinedAtOf(snapshot, key)),
    }, payer: snapshot.memberId);
    final ordered = [
      if (cents.containsKey(snapshot.memberId)) snapshot.memberId,
      for (final id in cents.keys)
        if (id != snapshot.memberId) id,
    ];
    final note = offline ? needsConnection : null;
    final heading = theme.textTheme.titleSmall?.copyWith(color: variant);

    Widget section(String title) => Padding(
      padding: EdgeInsets.fromLTRB(
        embedded ? padding : AppSpacing.lg,
        AppSpacing.lg,
        padding,
        AppSpacing.xs,
      ),
      child: Semantics(header: true, child: Text(title, style: heading)),
    );

    return ListView(
      padding: EdgeInsets.only(bottom: AppSpacing.xl + (embedded ? 0 : 60)),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            embedded ? padding : AppSpacing.lg,
            AppSpacing.xxs,
            padding,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xxs,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: scheme.surfaceContainerHighest,
                  foregroundColor: variant,
                  child: const Icon(Symbols.calendar_month_rounded, size: 28),
                ),
              ),
              Text(plan.merchant, style: theme.textTheme.titleLarge),
              Text(
                ['Piano in $count rate', ?account].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(color: variant),
              ),
              Text(
                Money(plan.totalCents).format(),
                style: withWeight(
                  theme.textTheme.headlineMedium!,
                  FontWeight.w600,
                ).amount.copyWith(color: variant),
              ),
              Text(
                'Acquisto del ${shortDayText(plan.purchaseDate)}'
                '${beforeStart ? ', prima dell’inizio' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(color: variant),
              ),
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Semantics(
                  label: '$paid/$count pagate',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      LinearProgressIndicator(
                        value: count == 0 ? 0 : paid / count,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(4),
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                      Text(
                        '$paid/$count pagate',
                        style: theme.textTheme.bodySmall?.amount,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        section('Classificazione del piano'),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padding),
          child: EntryGroup(
            children: [
              DetailEntry(
                icon: Symbols.category_rounded,
                title: 'Categoria',
                value: categoryLabel(snapshot, categoryId) ?? 'Da scegliere',
                strongValue: !classified && categoryId != null,
                disabledNote: note,
                onTap: offline || _saving
                    ? null
                    : () => unawaited(
                        _chooseCategory(plan, snapshot, shares, categoryId),
                      ),
              ),
              if (many) ...[
                DetailEntry(
                  icon: Symbols.group_rounded,
                  title: 'Ripartizione',
                  value: sharingLabel(
                    snapshot,
                    snapshot.memberId,
                    cents.keys.toSet(),
                  ),
                  strongValue: !classified,
                  disabledNote: note,
                  onTap: offline || _saving
                      ? null
                      : () => unawaited(
                          _chooseShares(plan, snapshot, shares, categoryId),
                        ),
                ),
                // "Mia" has no list, as in the reference of E6.
                if (cents.length > 1 || !cents.containsKey(snapshot.memberId))
                  ColoredBox(
                    color: scheme.surfaceContainerHigh,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        50,
                        0,
                        AppSpacing.md,
                        12,
                      ),
                      child: ShareList(
                        entries: [
                          for (final id in ordered)
                            (
                              name: memberName(snapshot, id),
                              avatar: avatarName(snapshot, id),
                              note: id == snapshot.memberId
                                  ? 'ha pagato'
                                  : null,
                              amount: Money(cents[id]!).format(),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (classified)
          Padding(
            padding: EdgeInsets.fromLTRB(
              padding + AppSpacing.xs,
              AppSpacing.xs,
              padding,
              0,
            ),
            child: Text(
              'Vale per le prossime rate e per quelle ancora da classificare.',
              style: theme.textTheme.bodySmall?.copyWith(color: variant),
            ),
          ),
        section('Rate'),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padding),
          child: EntryGroup(
            children: [
              for (var number = 1; number <= before; number++)
                _InstalmentRow(
                  title: 'Rata $number/$count',
                  label: 'Prima dell’inizio',
                ),
              for (final (index, instalment) in arrived.indexed)
                _InstalmentRow(
                  title: 'Rata ${before + index + 1}/$count',
                  date: shortDayText(instalment.transaction.movementDate),
                  amount: Money(instalment.line.amountCents).format(),
                  label: instalment.line.kind == null
                      ? 'Da classificare'
                      : null,
                  onTap: () =>
                      GoRouter.of(context)
                          .go(detailPath(instalment.transaction.id)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// An instalment: "Rata 2/3", the date with its label, the amount; the
/// ones before the start date have neither date nor amount and do not
/// open.
class _InstalmentRow extends StatelessWidget {
  const new({
    required this.title,
    this.date,
    this.amount,
    this.label,
    this.onTap,
  });

  final String title;
  final String? date;
  final String? amount;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      Wrap(
                        spacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (date case final date?)
                            Text(
                              date,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: variant,
                              ),
                            ),
                          if (label case final label?)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                  vertical: 2,
                                ),
                                child: Text(
                                  label,
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (amount case final amount?)
                  Text(amount, style: theme.textTheme.titleMedium?.listAmount),
                if (onTap != null)
                  Icon(Symbols.chevron_right_rounded, size: 22, color: variant)
                else
                  const SizedBox(width: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Movimento non disponibile" with "Riprova": the plan is not in the
/// cache (another member's, or gone).
class _Unavailable extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.md,
      children: [
        Text(
          'Movimento non disponibile',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        OutlinedButton(onPressed: onRetry, child: const Text('Riprova')),
      ],
    ),
  );
}
