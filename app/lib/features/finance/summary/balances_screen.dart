import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/balance_bar.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/settlement_expense.dart';
import 'package:homemade/features/finance/summary/summary_controller.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of C2 (`docs/spec/riepilogo-saldi.md`).
const membersTitle = 'Membri';
const planTitle = 'Piano dei pagamenti';
const planNote =
    'Il piano compensa i debiti: puoi dover pagare un membro con cui non hai '
    'diviso spese.';
const recentTitle = 'Conguagli recenti';
const allLabel = 'Tutti';
const noInitialBalanceText = 'Nessun saldo da riportare';
const readFailedText = 'Dati non disponibili';
const retryText = 'Riprova';

/// Settlements in "Conguagli recenti".
const recentSettlements = 5;

/// Saldi (C2): the own balance, a bar for every member, the plan of the
/// payments with three members or more, the recent settlements, the
/// opening balance among the members and the external people with an open
/// advance; with one member only the external people.
class BalancesScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<BalancesScreen> createState() => _BalancesScreenState();
}

class _BalancesScreenState extends ConsumerState<BalancesScreen> {
  @override
  void initState() {
    super.initState();
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _refresh() =>
      ref.read(summaryControllerProvider.notifier).refresh();

  void _open(String path) => unawaited(
    context.push(path).then((_) {
      if (mounted) unawaited(_refresh());
    }),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(summaryControllerProvider);
    return SummaryPage(
      title: balancesLabel,
      state: state,
      onRefresh: _refresh,
      builder: (data) => _content(context, data, state.online),
    );
  }

  List<Widget> _content(BuildContext context, SummaryData data, bool online) {
    final theme = Theme.of(context);
    final me = data.memberId;
    final shown = [
      for (final member in data.members)
        if (member.active || (data.balances[member.id] ?? 0) != 0) member,
    ];
    final largest = shown.fold<int>(
      0,
      (max, member) => (data.balances[member.id] ?? 0).abs() > max
          ? (data.balances[member.id] ?? 0).abs()
          : max,
    );
    final recent = data.settlements.take(recentSettlements).toList();
    final others = {for (final one in data.settlements) one.otherThan(me)};
    final initial = data.initialBalances;
    final start = formatItalianDayInYear(data.householdStartDate, data.today);
    final ownInitial = Money(initial?[me] ?? 0).format(sign: MoneySign.always);

    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final external = [
      for (final owed in owedAdvances(snapshot))
        if (owed.open) owed,
    ];
    final debts = openDebts(snapshot);
    return [
      if (!data.alone) ...[
        SettlementCard(data: data, online: online, open: _open),
        const SectionTitle(membersTitle),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final member in shown)
                _MemberBar(
                  name: member.id == me
                      ? youName
                      : member.active
                      ? memberName(data, member.id)
                      : exMemberName,
                  cents: data.balances[member.id] ?? 0,
                  largest: largest,
                  own: member.id == me,
                  onTap: member.id == me || !member.active
                      ? null
                      : () => _open(personPath(member.id)),
                ),
            ],
          ),
        ),
      ],
      if (data.activeMembers.length >= 3) ...[
        const SectionTitle(planTitle),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final payment in data.plan)
                plannedPaymentRow(data, payment, online: online, open: _open),
            ],
          ),
        ),
        Text(
          planNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      if (recent.isNotEmpty) ...[
        SectionTitle(
          recentTitle,
          action: others.length == 1
              ? TextButton(
                  onPressed: () => _open(personPath(others.single)),
                  child: const Text(allLabel),
                )
              : null,
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final settlement in recent)
                settlementRow(
                  data,
                  settlement,
                  online: online,
                  open: _open,
                  expense: switch (expenseLine(
                    ref.watch(
                      financeControllerProvider.select(
                        (state) => state.snapshot,
                      ),
                    ),
                    settlement.expenseLineId,
                  )) {
                    final line? => expenseShortText(line),
                    null => null,
                  },
                ),
            ],
          ),
        ),
      ],
      if (!data.alone && initial != null)
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            title: Text('Saldo iniziale al $start'),
            subtitle: Text(
              initial.values.every((cents) => cents == 0)
                  ? noInitialBalanceText
                  : 'Il tuo: $ownInitial',
            ),
            trailing: const Icon(Symbols.chevron_right_rounded),
            enabled: online,
            onTap: () => _open(initialBalancePath),
          ),
        ),
      if (snapshot != null && (external.isNotEmpty || debts.isNotEmpty)) ...[
        const SectionTitle(externalPeopleTitle),
        ExternalPeopleCard(
          snapshot: snapshot,
          advances: external,
          debts: debts,
          today: data.today,
          open: _open,
        ),
      ] else if (data.alone)
        const Text(noOpenAdvancesText),
    ];
  }
}

/// The bar of the balance of a member, with the name, the amount with its
/// sign and the text; a tap opens C3.
class _MemberBar extends StatelessWidget {
  const new({
    required this.name,
    required this.cents,
    required this.largest,
    required this.own,
    this.onTap,
  });

  final String name;
  final int cents;

  /// The largest balance in absolute value, the end of the bars.
  final int largest;
  final bool own;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.cardPadding,
        vertical: AppSpacing.sm,
      ),
      child: BalanceBar(
        value: largest == 0 ? 0 : cents / largest,
        label: '$name · ${memberBalanceText(cents, own: own)}',
        amount: Money(cents).format(sign: MoneySign.always),
      ),
    ),
  );
}

/// The title of a section of C2 and C3, with an optional [action] on the
/// right.
class SectionTitle extends StatelessWidget {
  const new(this.text, {this.action, super.key});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text, style: theme.textTheme.titleMedium),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// A screen of the balances (C2, C3): the bar with [title], the chip
/// "Offline", the content of the numbers or, without numbers, the wait or
/// "Dati non disponibili" with "Riprova".
class SummaryPage extends StatelessWidget {
  const new({
    required this.title,
    required this.state,
    required this.onRefresh,
    required this.builder,
    super.key,
  });

  final String title;
  final SummaryState state;
  final Future<void> Function() onRefresh;
  final List<Widget> Function(SummaryData data) builder;

  @override
  Widget build(BuildContext context) {
    final data = state.data;
    final List<Widget> children;
    if (data != null) {
      children = builder(data);
    } else if (state.freshness == HubFreshness.loading) {
      children = const [Center(child: CircularProgressIndicator())];
    } else {
      children = [
        const Text(readFailedText),
        FilledButton(
          onPressed: () => unawaited(onRefresh()),
          child: const Text(retryText),
        ),
      ];
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (state.freshness == HubFreshness.offline)
            const FinanceStatusChip(offlineText),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            ContentColumn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.cardGap,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
