import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/design/notice_card.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart'
    show needsConnectionText, notSavedText, savedText;
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/accounts/amount_sheet.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/savings/piggy_bank_cards.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/paypal_charges_sheet.dart';
import 'package:homemade/features/finance/summary/summary_controller.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show transactionsPath;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/finance_section.dart' show unknownValue;
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/hub/hub_notices.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of C1 (`docs/spec/riepilogo-saldi.md`).
const allGoodText = 'Tutto a posto';
const onboardingTitle = 'Per iniziare';
const linkBankTitle = 'Collega la tua banca';
const linkBankSubtitle = 'Importa i movimenti in automatico';
const cashTitle = 'Contanti nel portafoglio';
const initialBalanceTitle = 'Saldo iniziale tra i membri';
const accountsCardTitle = 'I tuoi conti';
const noAccountsText = 'Nessun conto collegato';
const hideLabel = 'Nascondi';
const advancesTitle = 'Anticipi';
const ownIncomeLabel = 'Entrate personali';

/// Keys of the items of "Per iniziare" that hide with "×", in the
/// preferences of the account.
const bankItem = 'bank';
const cashItem = 'cash';

/// "Quanti contanti hai adesso?", "avevi il 1° marzo?" or "avrai il 1°
/// marzo?", by the own start date [start] and [today].
String cashQuestion(DateTime start, DateTime today) {
  if (isSameDay(start, today)) return 'Quanti contanti hai adesso?';
  final date = formatItalianDayInYear(start, today);
  return start.isBefore(today)
      ? 'Quanti contanti avevi il $date?'
      : 'Quanti contanti avrai il $date?';
}

/// "1 conto non aggiornato", "2 conti non aggiornati".
String notUpdatedText(int count) =>
    count == 1 ? '1 conto non aggiornato' : '$count conti non aggiornati';

/// "8 transazioni da classificare", as the hub says it.
String unclassifiedTitle(int count) => count == 1
    ? '1 transazione da classificare'
    : '${count > 99 ? '99+' : count} transazioni da classificare';

/// "La casa parte il 1° marzo".
String startText(SummaryData data) =>
    'La casa parte il '
    '${formatItalianDayInYear(data.householdStartDate, data.today)}';

/// Riepilogo (C1): the first tab of Finanze.
class SummaryScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends ConsumerState<SummaryScreen> {
  GoRouter? _router;
  bool _onTop = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _refresh() {
    ref.invalidate(transferSuggestionsProvider);
    unawaited(ref.read(piggyBanksControllerProvider.notifier).refresh());
    return ref.read(summaryControllerProvider.notifier).refresh();
  }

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

  /// Back on C1 from another screen: its changes show.
  void _routeChanged() {
    final path = _router?.routerDelegate.currentConfiguration.uri.path;
    final onTop = path == summaryPath;
    if (onTop && !_onTop && mounted) unawaited(_refresh());
    _onTop = onTop;
  }

  void _open(String path) => context.go(path);

  /// Pull to refresh: every own bank, then the numbers again.
  Future<void> _syncAll() async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final outcome = await ref.read(manualSyncProvider.notifier).syncAll();
    await _refresh();
    if (outcome != null && mounted) {
      showSyncOutcome(messenger, outcome, router: router, ref: ref);
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

  /// "Contanti nel portafoglio": the opening balance of the cash.
  Future<void> _setCash(SummaryData data, {required bool online}) async {
    final id = data.accounts.cashAccountId;
    if (id == null || _saving) return;
    if (!online) return _snack(needsConnectionText);
    final chosen = await showDetailSheet<AmountChoice>(
      context,
      (context) => AmountSheet(
        title: cashTitle,
        subtitle: cashQuestion(data.memberStartDate, data.today),
        note: openingNote,
      ),
    );
    if (chosen == null || chosen.skipped || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(bankLinkRepositoryProvider)
          .updateAccount(id, AccountChange(openingBalanceCents: chosen.cents));
      unawaited(_refreshCache());
      await _refresh();
      if (mounted) _snack(savedText);
    } on Object catch (error) {
      developer.log(
        'save cash failed: ${bankLinkErrorCode(error)}',
        name: 'summary',
      );
      if (mounted) {
        _snack(
          BankLinkError.of(error) == BankLinkError.connection
              ? needsConnectionText
              : notSavedText,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _refreshCache() async {
    try {
      await ref.read(financeControllerProvider.notifier).refresh();
    } on Object {
      // The cache says on its own that it was not updated.
    }
  }

  @override
  Widget build(BuildContext context) {
    // A sync that ends elsewhere (the hub, Conti) shows here too.
    ref.listen(manualSyncProvider.select((state) => state.finished), (_, _) {
      unawaited(_refresh());
    });
    final state = ref.watch(summaryControllerProvider);
    final preferences = ref.watch(preferencesStoreProvider);
    final data = state.data;
    final online = state.online;
    final now = ref.read(wallClockProvider)();
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final advances = [
      for (final owed in owedAdvances(snapshot))
        if (owed.open) owed,
    ];
    final debts = openDebts(snapshot);
    final debtTotal = debts.fold(0, (sum, owed) => sum + owed.residual);
    final owedTotal = advances.fold(0, (sum, owed) => sum + owed.owedCents);
    final savings = ref.watch(piggyBanksControllerProvider);

    final List<Widget> children;
    if (data == null) {
      children = state.freshness == HubFreshness.loading
          ? const [
              Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            ]
          : [
              _SpendingCard(month: dateOnly(now)),
              _AccountsCard(onTap: () => _open(accountsPath)),
            ];
    } else {
      children = [
        if (data.beforeStart) _InfoRow(text: startText(data)),
        ..._notices(data, now, advances, debts),
        ListenableBuilder(
          listenable: preferences,
          builder: (context, _) => _OnboardingCard(
            data: data,
            dismissed: preferences.value.onboardingDismissed,
            onLinkBank: () => _open(bankLinkPath),
            onCash: () => unawaited(_setCash(data, online: online)),
            onInitialBalance: () => _open(initialBalancePath),
            onDismiss: preferences.dismissOnboarding,
          ),
        ),
        if (_showsSettlement(data))
          SettlementCard(
            data: data,
            online: online,
            open: _open,
            onBalances: () => _open(balancesPath),
          ),
        _SpendingCard(
          month: data.today,
          data: data,
          onShared: () => _open('$transactionsPath?view=all&split=shared'),
          onPersonal: () => _open('$transactionsPath?view=all&split=personal'),
          onIncome: () => _open('$transactionsPath?view=all&kind=income'),
        ),
        _AccountsCard(
          accounts: data.accounts,
          now: now,
          onTap: () => _open(accountsPath),
        ),
        // Without the card of the settlement, the way to Saldi.
        if ((advances.isNotEmpty || debts.isNotEmpty) &&
            !_showsSettlement(data))
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Symbols.group_rounded),
              title: Text(debts.isEmpty ? advancesTitle : externalPeopleTitle),
              subtitle: Text(
                [
                  if (advances.length == 1)
                    '${personName(snapshot!, advances.single.advance)} ti '
                        'deve ${Money(advances.single.owedCents).format()}'
                  else if (advances.isNotEmpty)
                    'Ti devono ${Money(owedTotal).format()}',
                  if (debts.length == 1)
                    'Devi ${Money(debtTotal).format()} a ${debts.single.name}'
                  else if (debts.isNotEmpty)
                    'Devi ${Money(debtTotal).format()}',
                ].join(' · '),
              ),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => _open(balancesPath),
            ),
          ),
        if (savings.data case final piggyBanks?)
          PiggyBanksCard(
            data: piggyBanks,
            onAll: () => _open(piggyBanksPath),
            onOpen: (id) => _open(piggyBankPath(id)),
            onCreate: savings.offline ? null : () => _open(newPiggyBankPath),
          ),
      ];
    }

    return RefreshIndicator(
      onRefresh: _syncAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          ContentColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.cardGap,
              children: [
                if (state.freshness == HubFreshness.offline)
                  const Align(
                    alignment: Alignment.centerRight,
                    child: FinanceStatusChip(offlineText, padding: 0),
                  ),
                ...children,
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The card of the settlement: with two members or more; before the
  /// start of the household only with an opening balance that is not zero
  /// (C1.4).
  bool _showsSettlement(SummaryData data) {
    if (data.alone) return false;
    if (!data.beforeStart) return true;
    return data.initialBalances?.values.any((cents) => cents != 0) ?? false;
  }

  /// The notices, the most serious first, or "Tutto a posto" (C1.2): the
  /// ones of the banks as in the hub (the screen lock stays in the hub),
  /// then the items to classify, the transfers proposed, the advances and
  /// the debts that wait for more than 30 days.
  List<Widget> _notices(
    SummaryData data,
    DateTime now,
    List<OwedAdvance> advances,
    List<OwedDebt> debts,
  ) {
    final banks = hubNotices(
      bankProblems: data.bankProblems,
      deviceSecure: null,
      openAccounts: () => _open(accountsPath),
      openSecuritySettings: () {},
      retryBanks: (ids) => unawaited(
        retryBanks(
          ScaffoldMessenger.of(context),
          ids,
          router: GoRouter.of(context),
          ref: ref,
        ).then((_) => _refresh()),
      ),
      renewBank: (id) => _open(renewPath(id)),
    );
    final unclassified = data.beforeStart ? 0 : data.unclassified;
    final charges = [
      ...?ref
          .watch(transferSuggestionsProvider)
          .value
          ?.where((one) => one.hasPayment),
    ];
    final old = advances
        .where((owed) => owed.daysOn(now) > oldAdvanceDays)
        .length;
    final oldDebts = debts
        .where((owed) => owed.daysOn(now) > oldAdvanceDays)
        .length;
    if (banks.isEmpty &&
        unclassified == 0 &&
        charges.isEmpty &&
        old == 0 &&
        oldDebts == 0) {
      return [_AllGoodRow(updated: data.accounts.lastSuccessAt, now: now)];
    }
    return [
      for (final notice in banks)
        NoticeCard(
          kind: switch (notice.kind) {
            HubNoticeKind.consentExpiring => NoticeKind.warning,
            _ => NoticeKind.error,
          },
          title: notice.title,
          subtitle: notice.subtitle,
          actionLabel: notice.actionLabel,
          onAction: notice.onAction,
          onTap: notice.onTap,
        ),
      if (unclassified > 0)
        NoticeCard(
          kind: NoticeKind.info,
          title: unclassifiedTitle(unclassified),
          subtitle: 'Finanze · Movimenti',
          actionLabel: 'Apri',
          onAction: () => _open(transactionsPath),
          onTap: () => _open(transactionsPath),
        ),
      if (charges.isNotEmpty)
        NoticeCard(
          kind: NoticeKind.info,
          title: suggestionsTitle(charges.length),
          subtitle: suggestionsSubtitle,
          actionLabel: 'Apri',
          onAction: () => unawaited(showPaypalChargesSheet(context)),
          onTap: () => unawaited(showPaypalChargesSheet(context)),
        ),
      if (old > 0)
        NoticeCard(
          kind: NoticeKind.info,
          title: oldAdvancesTitle(old),
          subtitle: 'Finanze · Saldi',
          actionLabel: 'Apri',
          onAction: () => _open(balancesPath),
          onTap: () => _open(balancesPath),
        ),
      if (oldDebts > 0)
        NoticeCard(
          kind: NoticeKind.info,
          title: oldDebtsTitle(oldDebts),
          subtitle: 'Finanze · Saldi',
          actionLabel: 'Apri',
          onAction: () => _open(balancesPath),
          onTap: () => _open(balancesPath),
        ),
    ];
  }
}

/// A line of information at the top: "La casa parte il 1° marzo".
class _InfoRow extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: AppSpacing.sm,
      children: [
        Icon(Symbols.info_rounded, color: theme.colorScheme.primary),
        Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
      ],
    );
  }
}

/// "Tutto a posto", with when the own banks were last updated.
class _AllGoodRow extends StatelessWidget {
  const new({required this.updated, required this.now});

  final DateTime? updated;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final updated = this.updated;
    return Semantics(
      container: true,
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          Icon(Symbols.check_circle_rounded, color: theme.colorScheme.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(allGoodText, style: theme.textTheme.titleMedium),
                if (updated != null)
                  Text(
                    'Aggiornato ${updatedText(updated.toLocal(), now)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Per iniziare" (C1.3): up to three items; null when none is left.
class _OnboardingCard extends StatelessWidget {
  const new({
    required this.data,
    required this.dismissed,
    required this.onLinkBank,
    required this.onCash,
    required this.onInitialBalance,
    required this.onDismiss,
  });

  final SummaryData data;
  final Set<String> dismissed;
  final VoidCallback onLinkBank;
  final VoidCallback onCash;
  final VoidCallback onInitialBalance;
  final void Function(String item) onDismiss;

  @override
  Widget build(BuildContext context) {
    final accounts = data.accounts;
    final items = <Widget>[
      if (!accounts.hasBank && !dismissed.contains(bankItem))
        _OnboardingItem(
          icon: Symbols.account_balance_rounded,
          title: linkBankTitle,
          subtitle: linkBankSubtitle,
          onTap: onLinkBank,
          onDismiss: () => onDismiss(bankItem),
        ),
      if (accounts.cashAccountId != null &&
          !accounts.cashOpeningSet &&
          !dismissed.contains(cashItem))
        _OnboardingItem(
          icon: Symbols.payments_rounded,
          title: cashTitle,
          subtitle: cashQuestion(data.memberStartDate, data.today),
          onTap: onCash,
          onDismiss: () => onDismiss(cashItem),
        ),
      // It cannot be skipped: it leaves when the rows exist.
      if (!data.alone && data.initialBalances == null)
        _OnboardingItem(
          icon: Symbols.balance_rounded,
          title: initialBalanceTitle,
          subtitle:
              'Quanto vi dovevate al '
              '${formatItalianDayInYear(data.householdStartDate, data.today)}?',
          onTap: onInitialBalance,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.cardPadding,
              ),
              child: Text(onboardingTitle, style: theme.textTheme.titleMedium),
            ),
            ...items,
          ],
        ),
      ),
    );
  }
}

/// An item of "Per iniziare": round icon, title, subtitle, arrow; with
/// [onDismiss] the "×".
class _OnboardingItem extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onDismiss,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dismiss = onDismiss;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.listRowMinHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: AppSizes.listAvatar,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const CircleBorder(),
                      color: scheme.secondaryContainer,
                    ),
                    child: Icon(icon, color: scheme.onSecondaryContainer),
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  button: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (dismiss != null)
                IconButton(
                  onPressed: dismiss,
                  tooltip: hideLabel,
                  icon: const Icon(Symbols.close_rounded),
                )
              else
                ExcludeSemantics(
                  child: Icon(
                    Symbols.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Le tue spese di marzo" (C1.5): the own share of the shared lines plus
/// the personal ones; with other members the two parts, and last the own
/// incomes, not part of the total; each opens Movimenti with its filters.
/// Without [data] or before the start, "—".
class _SpendingCard extends StatelessWidget {
  const new({
    required this.month,
    this.data,
    this.onShared,
    this.onPersonal,
    this.onIncome,
  });

  final DateTime month;
  final SummaryData? data;
  final VoidCallback? onShared;
  final VoidCallback? onPersonal;
  final VoidCallback? onIncome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final data = this.data;
    final known = data != null && !data.beforeStart;
    final title = 'Le tue spese di ${italianMonth(month)}';
    final total = known
        ? Money(data.sharedCents + data.personalCents).format()
        : unknownValue;
    Widget part(
      String label,
      int cents,
      VoidCallback? onTap, {
      bool income = false,
    }) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$label '),
              TextSpan(
                text: Money(cents).format(
                  sign: income ? MoneySign.always : MoneySign.negativeOnly,
                ),
                style: theme.textTheme.bodyMedium?.amount.copyWith(
                  color: income && cents > 0
                      ? context.appColors.credito
                      : theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
          style: theme.textTheme.bodyMedium?.copyWith(color: variant),
        ),
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.xxs,
          children: [
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(color: variant),
            ),
            Semantics(
              label: '$title: $total',
              excludeSemantics: true,
              child: Text(total, style: theme.textTheme.headlineMedium?.amount),
            ),
            if (known && !data.alone)
              Wrap(
                spacing: AppSpacing.md,
                children: [
                  part('Condivise (tua quota)', data.sharedCents, onShared),
                  part('Personali', data.personalCents, onPersonal),
                ],
              ),
            if (known)
              if (data.incomeCents case final income?)
                part(ownIncomeLabel, income, onIncome, income: true),
          ],
        ),
      ),
    );
  }
}

/// "I tuoi conti" (C1.6): the total of the own accounts, when they were
/// updated and how many are not; a tap opens Conti.
class _AccountsCard extends StatelessWidget {
  const new({required this.onTap, this.accounts, this.now});

  final SummaryAccounts? accounts;
  final DateTime? now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final accounts = this.accounts;
    final has = accounts != null && accounts.hasAccounts;
    final total = has ? Money(accounts.totalCents).format() : unknownValue;
    final updated = accounts?.lastSuccessAt;
    final now = this.now;
    final notUpdated = accounts?.notUpdated ?? 0;
    final small = theme.textTheme.bodySmall?.copyWith(color: variant);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xxs,
            children: [
              Text(
                accountsCardTitle,
                style: theme.textTheme.labelLarge?.copyWith(color: variant),
              ),
              Semantics(
                label: '$accountsCardTitle: $total',
                excludeSemantics: true,
                child: Text(
                  total,
                  style: theme.textTheme.headlineMedium?.amount,
                ),
              ),
              if (accounts != null && !accounts.hasAccounts)
                Text(noAccountsText, style: small)
              else if (updated != null && now != null)
                Text(
                  'Aggiornato ${updatedText(updated.toLocal(), now)}',
                  style: small,
                ),
              if (notUpdated > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.xxs,
                  children: [
                    Icon(
                      Symbols.warning_rounded,
                      size: AppSizes.iconSmall,
                      color: context.appColors.avviso,
                    ),
                    Flexible(
                      child: Text(
                        notUpdatedText(notUpdated),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.appColors.avviso,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
