import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/swipe_pages.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_logos.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart'
    show credentialsTitle, retryLabel;
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart'
    show showDetailSheet;
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart'
    show readInvestmentsFailedText, retryInvestmentsLabel, savedInvestmentSnack;
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_card.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/prices_sheet.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

export 'package:homemade/features/finance/accounts/sync_snack.dart'
    show accountsPath, renewPath;

/// Texts of H1 (`docs/spec/conti.md`).
const accountsTitle = 'I tuoi conti';
const wealthTitle = 'Patrimonio';
const linkBankLabel = 'Collega banca';
const manualAccountLabel = 'Conto manuale';
const firstBankTitle = 'Collega la tua prima banca';
const firstBankText =
    'I conti e i movimenti arrivano da soli, tre volte al giorno.';
const credentialsSetLabel = 'Impostata';
const credentialsMissingLabel = 'Da impostare';
const renewLabel = 'Rinnova';
const readAccountsFailedMessage = 'Non riesco a leggere i conti';
const othersSeeTheirsText = 'Gli altri membri vedono i loro conti.';
const manualAccountsTitle = 'Conti manuali';
const offlineText = 'Offline';
const firstInvestmentLabel = 'Aggiungi un investimento';

/// "Conti archiviati · 2".
String archivedText(int count) => 'Conti archiviati · $count';

/// "Investimenti archiviati · 1".
String archivedInvestmentsText(int count) => 'Investimenti archiviati · $count';

/// "Potrai collegare le banche dal 1° gen."
String linkFromText(DateTime start) =>
    'Potrai collegare le banche dal ${dayMonth(start)}.';

/// Path of H5.
const manualAccountPath = '/finance/accounts/new';

/// Path of H2 of [id].
String accountPath(String id) => '$accountsPath/$id';

/// I tuoi conti (H1): the total of the own accounts, a card for each own
/// bank with its status, its notes and its accounts, the cash and manual
/// accounts, "Collega banca", "Conto manuale", the Enable Banking
/// application (H6) and the archived accounts. Pulling down syncs the own
/// banks (H-9).
class AccountsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  AccountsOverview? _overview;
  bool _failed = false;
  bool _offline = false;
  bool _showArchived = false;
  bool _showArchivedInvestments = false;

  late final BankLogos _logos = ref.read(bankLogosProvider);

  @override
  void initState() {
    super.initState();
    _logos.addListener(_logosChanged);
    unawaited(_read());
    // After the first frame: a provider does not change while building.
    unawaited(Future.microtask(_readInvestments));
  }

  void _logosChanged() {
    if (mounted) setState(() {});
  }

  DateTime _now() => ref.read(wallClockProvider)();

  Future<void> _readInvestments() =>
      ref.read(investmentsControllerProvider.notifier).refresh();

  Future<void> _readHistory() =>
      ref.read(historyControllerProvider.notifier).refreshTotals();

  Future<void> _read() async {
    setState(() => _failed = false);
    try {
      final overview = await ref
          .read(bankLinkRepositoryProvider)
          .readOverview();
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _offline = false;
      });
      unawaited(_readHistory());
      if (overview.connections.isNotEmpty) _logos.load();
    } on Object catch (error) {
      developer.log(
        'read accounts failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      setState(() {
        _failed = true;
        _offline = BankLinkError.of(error) == BankLinkError.connection;
      });
    }
  }

  /// Pull to refresh: every own bank, then the data again.
  Future<void> _syncAll() async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final outcome = await ref.read(manualSyncProvider.notifier).syncAll();
    if (!mounted) return;
    await Future.wait([_read(), _readInvestments()]);
    if (outcome != null && mounted) {
      showSyncOutcome(messenger, outcome, router: router, ref: ref);
    }
  }

  /// "Riprova" of [connectionId].
  Future<void> _retry(String connectionId) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    await retryBanks(messenger, [connectionId], router: router, ref: ref);
    if (mounted) await _read();
  }

  /// The router, to read again when the tab comes back on top.
  GoRouter? _router;
  bool _onTop = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router == _router) return;
    _router?.routerDelegate.removeListener(_routeChanged);
    _router = router?..routerDelegate.addListener(_routeChanged);
    // Under H2 opened from elsewhere, H1 is not on top yet.
    _onTop = _isOnTop;
  }

  @override
  void dispose() {
    _logos.removeListener(_logosChanged);
    _router?.routerDelegate.removeListener(_routeChanged);
    super.dispose();
  }

  bool get _isOnTop =>
      _router?.routerDelegate.currentConfiguration.uri.path == accountsPath;

  /// Back on H1 from H2 and H4–H8: their changes show.
  void _routeChanged() {
    final onTop = _isOnTop;
    if (onTop && !_onTop && mounted) {
      unawaited(_read());
      unawaited(_readInvestments());
    }
    _onTop = onTop;
  }

  void _open(String path) => context.go(path);

  Future<void> _updatePrices(List<Investment> investments) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await showDetailSheet<bool>(
      context,
      (_) => PricesSheet(investments: investments),
    );
    if (saved ?? false) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(savedInvestmentSnack),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    // A sync that ends elsewhere (the hub, Movimenti) shows here too.
    ref.listen(manualSyncProvider.select((state) => state.finished), (_, _) {
      unawaited(_read());
    });
    ref.listen(investmentsControllerProvider.select((state) => state.data), (
      _,
      data,
    ) {
      // Without the accounts there is no chart: their read does this too.
      if (data != null && _overview != null) unawaited(_readHistory());
    });
    final running = ref.watch(
      manualSyncProvider.select((state) => state.running),
    );
    final investments = ref.watch(investmentsControllerProvider);
    final theme = Theme.of(context);
    final overview = _overview;
    final now = _now();
    final children = <Widget>[];
    if (overview == null) {
      children
        ..add(_Head(total: _failed ? noBalance : null))
        ..add(
          _failed
              ? Column(
                  spacing: AppSpacing.md,
                  children: [
                    const Text(readAccountsFailedMessage),
                    FilledButton(
                      onPressed: () {
                        unawaited(_read());
                        unawaited(_readInvestments());
                      },
                      child: const Text(retryLabel),
                    ),
                  ],
                )
              : const Center(child: CircularProgressIndicator()),
        );
      // The investments have a snapshot on the device, the accounts do not:
      // without network they still show.
      if (_failed && investments.data != null) {
        children
          ..addAll([?_investmentsCard(investments, now)])
          ..addAll(_archivedInvestments(investments, now));
      }
    } else {
      children.addAll(_content(context, overview, now, running, investments));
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
                if (_offline && overview != null)
                  const Align(
                    alignment: Alignment.centerRight,
                    child: FinanceStatusChip(offlineText, padding: 0),
                  ),
                ...children,
                if (overview != null && !_started(overview, now))
                  Text(
                    linkFromText(overview.memberStartDate),
                    style: theme.textTheme.bodyMedium?.copyWith(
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

  bool _started(AccountsOverview overview, DateTime now) =>
      !dateOnly(now).isBefore(overview.memberStartDate);

  List<Widget> _content(
    BuildContext context,
    AccountsOverview overview,
    DateTime now,
    Set<String> running,
    InvestmentsState investments,
  ) {
    final hasCredentials = overview.credentials != null;
    final banks = [
      for (final connection in overview.connections)
        if (bankStatusOf(connection, now, hasCredentials: hasCredentials)
            case final status?)
          (connection, status),
    ];
    final started = _started(overview, now);
    void link() => _open(bankLinkPath);
    final lastSuccess = [
      for (final (connection, _) in banks) ?connection.lastSuccessAt,
    ]..sort();
    final accounts = overview.accounts;
    String name(OwnAccount account) => ownAccountName(accounts, account);
    final statusOf = {
      for (final (connection, status) in banks) connection.id: status,
    };
    final cash = [
      for (final account in accounts)
        if (account.kind == 'cash') account,
    ];
    final manual = [
      for (final account in accounts)
        if (account.kind == 'manual' && !account.archived) account,
    ]..sort((a, b) => name(a).compareTo(name(b)));
    final archived = [
      for (final account in accounts)
        if (account.archived) account,
    ]..sort((a, b) => name(a).compareTo(name(b)));

    _AccountRow row(OwnAccount account) => _AccountRow(
      name: name(account),
      subtitle: accountSubtitle(account),
      balance: balanceText(account),
      excluded: account.excludedFromTotal,
      notUpdated: isNotUpdated(account, statusOf[account.connectionId]),
      otherCurrencies: account.kind == 'paypal'
          ? otherCurrenciesText(account)
          : null,
      note: account.kind == 'cash' && account.openingBalanceCents == null
          ? openingMissingText
          : null,
      onTap: () => _open(accountPath(account.id)),
    );

    final data = investments.data;
    final active = data?.active ?? const <Investment>[];

    return [
      _Head(
        total: Money(overview.total).format(),
        investments: data == null || active.isEmpty
            ? null
            : Money(data.total.valueCents).format(),
        withInvestments: data == null || active.isEmpty
            ? null
            : Money(overview.total + data.total.valueCents).format(),
        updated: lastSuccess.isEmpty
            ? null
            : updatedText(lastSuccess.last.toLocal(), now),
        othersSeeTheirs: overview.otherMembers,
      ),
      if (banks.isEmpty)
        _FirstBankCard(onLink: started ? link : null)
      else
        for (final (connection, status) in banks)
          _BankCard(
            connection: connection,
            logo: _logos.of(connection.bankName),
            status: running.contains(connection.id) ? null : status,
            notes: overview.connectionNotes[connection.id] ?? const [],
            accounts: [
              for (final account in accounts)
                if (account.connectionId == connection.id && !account.archived)
                  row(account),
            ],
            onRenew:
                !running.contains(connection.id) &&
                    status.kind.renews &&
                    started
                ? () => _open(renewPath(connection.id))
                : null,
            onRetry:
                !running.contains(connection.id) &&
                    status.kind == BankStatusKind.syncFailed
                ? () => unawaited(_retry(connection.id))
                : null,
            onCredentials: status.kind == BankStatusKind.credentials
                ? () => _open(credentialsPath)
                : null,
          ),
      ?_investmentsCard(investments, now),
      _ManualCard(
        rows: [
          for (final account in [...cash, ...manual]) row(account),
        ],
      ),
      if (banks.isNotEmpty)
        FilledButton.icon(
          onPressed: started ? link : null,
          icon: const Icon(Symbols.account_balance_rounded),
          label: const Text(linkBankLabel),
        ),
      FilledButton.tonalIcon(
        style: context.buttonStyles.tonal,
        onPressed: () => _open(manualAccountPath),
        icon: const Icon(Symbols.add_rounded),
        label: const Text(manualAccountLabel),
      ),
      if (data != null && active.isEmpty)
        FilledButton.tonalIcon(
          style: context.buttonStyles.tonal,
          onPressed: investments.offline
              ? null
              : () => _open(newInvestmentPath),
          icon: const Icon(Symbols.monitoring_rounded),
          label: const Text(firstInvestmentLabel),
        ),
      _NavigationRow(
        icon: Symbols.key_rounded,
        title: credentialsTitle,
        subtitle: hasCredentials
            ? credentialsSetLabel
            : credentialsMissingLabel,
        onTap: () => _open(credentialsPath),
      ),
      if (archived.isNotEmpty) ...[
        _NavigationRow(
          icon: Symbols.inventory_2_rounded,
          title: archivedText(archived.length),
          expanded: _showArchived,
          onTap: () => setState(() => _showArchived = !_showArchived),
        ),
        if (_showArchived)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [for (final account in archived) row(account)],
              ),
            ),
          ),
      ],
      ..._archivedInvestments(investments, now),
    ];
  }

  /// The card of the investments, or that they cannot be read; null
  /// without any.
  Widget? _investmentsCard(InvestmentsState state, DateTime now) {
    final data = state.data;
    if (data == null) {
      return state.failed
          ? _InvestmentsFailed(onRetry: () => unawaited(_readInvestments()))
          : null;
    }
    final active = data.active;
    if (active.isEmpty) return null;
    return InvestmentsCard(
      investments: active,
      total: data.total,
      today: dateOnly(now),
      onOpen: (id) => _open(investmentPath(id)),
      onUpdatePrices: state.offline
          ? null
          : () => unawaited(_updatePrices(active)),
      onAdd: state.offline ? null : () => _open(newInvestmentPath),
    );
  }

  /// The archived investments, closed until asked.
  List<Widget> _archivedInvestments(InvestmentsState state, DateTime now) {
    final archivedInvestments = state.data?.archived ?? const <Investment>[];
    return [
      if (archivedInvestments.isNotEmpty) ...[
        _NavigationRow(
          icon: Symbols.inventory_2_rounded,
          title: archivedInvestmentsText(archivedInvestments.length),
          expanded: _showArchivedInvestments,
          onTap: () => setState(
            () => _showArchivedInvestments = !_showArchivedInvestments,
          ),
        ),
        if (_showArchivedInvestments)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  for (final investment in archivedInvestments)
                    InvestmentRow(
                      investment: investment,
                      today: dateOnly(now),
                      onTap: () => _open(investmentPath(investment.id)),
                    ),
                ],
              ),
            ),
          ),
      ],
    ];
  }
}

/// The card at the top, as in the Summary: "I tuoi conti", the total, when
/// the banks were last updated and, with other members, that they see their
/// own accounts. With a trend chart (`docs/spec/grafici.md`) the investments
/// and everything together have a page each. A null [total] while loading.
class _Head extends ConsumerStatefulWidget {
  const new({
    this.total,
    this.investments,
    this.withInvestments,
    this.updated,
    this.othersSeeTheirs = false,
  });

  final String? total;

  /// The value of the investments, and the total with them; null without
  /// any.
  final String? investments;
  final String? withInvestments;

  /// "alle 13:10", "ieri alle 20:10"; null without an update.
  final String? updated;
  final bool othersSeeTheirs;

  @override
  ConsumerState<_Head> createState() => _HeadState();
}

class _HeadState extends ConsumerState<_Head> {
  int _page = 0;

  void _open(int page) => setState(() => _page = page);

  @override
  Widget build(BuildContext context) => HighlightCard(
    band: HighlightBand.end,
    child: OnHighlight(child: Builder(builder: _content)),
  );

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.amount.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget number(String text) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(text, style: theme.textTheme.displaySmall?.amount),
    );
    final updated = widget.updated;
    final lock = [
      if (widget.othersSeeTheirs)
        const Padding(
          padding: EdgeInsets.only(top: AppSpacing.xs),
          child: AccountLabel(
            icon: Symbols.lock_rounded,
            text: othersSeeTheirsText,
          ),
        ),
    ];

    final history = ref.watch(historyControllerProvider);
    final pages = [
      for (final (kind, title, total) in [
        (HistoryKind.accounts, accountsTitle, widget.total),
        (HistoryKind.investments, investmentsTitle, widget.investments),
        (HistoryKind.netWorth, wealthTitle, widget.withInvestments),
      ])
        if (total != null) (kind, title, total, history.chart(kind)),
    ];
    final charts = widget.total != null && pages.any((page) => page.$4 != null);
    if (!charts) {
      return Column(
        // As wide as the page while there is only the title.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(accountsTitle, style: small),
          if (widget.total case final total?) number(total),
          if (widget.withInvestments case final all?)
            Text(
              'Con gli investimenti $all',
              style: withWeight(
                theme.textTheme.bodyMedium!.amount,
                FontWeight.w500,
              ),
            ),
          if (updated != null) Text('Aggiornato $updated', style: small),
          ...lock,
        ],
      );
    }

    final page = _page.clamp(0, pages.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwipePages(
          page: page,
          onPage: _open,
          children: [
            for (final (kind, title, total, line) in pages)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    kind == HistoryKind.accounts && updated != null
                        ? '$title · aggiornato $updated'
                        : title,
                    style: small,
                  ),
                  number(total),
                  if (line != null) ...[
                    HistoryChange(
                      line,
                      withoutPayments: kind == HistoryKind.investments,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    HistoryLineChart(
                      line,
                      highlighted: true,
                      dragReads: pages.length == 1,
                    ),
                  ],
                ],
              ),
          ],
        ),
        const HistoryPeriods(highlighted: true),
        if (pages.length > 1)
          PageDots(
            labels: [for (final (_, title, _, _) in pages) title],
            page: page,
            onPage: _open,
          ),
        if (pages[page].$4 case final line?) HistoryNote(line),
        ...lock,
      ],
    );
  }
}

/// The investments could not be read: the accounts stay.
class _InvestmentsFailed extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.cardPadding,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          const Expanded(child: Text(readInvestmentsFailedText)),
          TextButton(
            onPressed: onRetry,
            child: const Text(retryInvestmentsLabel),
          ),
        ],
      ),
    ),
  );
}

class _FirstBankCard extends StatelessWidget {
  const new({required this.onLink});

  /// Null before the start date of the member.
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            Text(firstBankTitle, style: theme.textTheme.titleMedium),
            Text(
              firstBankText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            FilledButton.icon(
              onPressed: onLink,
              icon: const Icon(Symbols.account_balance_rounded),
              label: const Text(linkBankLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _BankCard extends StatelessWidget {
  const new({
    required this.connection,
    required this.status,
    required this.logo,
    required this.notes,
    required this.accounts,
    required this.onRenew,
    required this.onRetry,
    required this.onCredentials,
  });

  final OwnConnection connection;

  /// Null while the bank is being updated.
  final BankStatus? status;

  /// The logo of the bank, or null for its initial.
  final Uri? logo;
  final List<String> notes;
  final List<Widget> accounts;

  /// "Rinnova" and "Riprova"; null without the pill.
  final VoidCallback? onRenew;
  final VoidCallback? onRetry;

  /// The status line opens H6; null otherwise.
  final VoidCallback? onCredentials;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = this.status;
    final Widget statusLine;
    if (status == null) {
      statusLine = Row(
        spacing: AppSpacing.xs,
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          Expanded(
            child: Text(
              updatingText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    } else {
      final color = switch (status.tone) {
        BankStatusTone.neutral => scheme.onSurfaceVariant,
        BankStatusTone.warning => context.appColors.avviso,
        BankStatusTone.error => scheme.error,
      };
      final icon = switch (status.kind) {
        BankStatusKind.ok => null,
        BankStatusKind.consentExpiring => Symbols.schedule_rounded,
        BankStatusKind.consentOver => Symbols.link_off_rounded,
        BankStatusKind.syncFailed => Symbols.sync_problem_rounded,
        BankStatusKind.credentials => Symbols.key_off_rounded,
      };
      final line = Row(
        spacing: AppSpacing.xxs,
        children: [
          if (icon != null) Icon(icon, size: 16, color: color),
          Expanded(
            child: Text(
              status.text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          if (onCredentials != null)
            Icon(Symbols.chevron_right_rounded, size: 16, color: color),
        ],
      );
      final open = onCredentials;
      statusLine = open == null ? line : InkWell(onTap: open, child: line);
    }
    final pill = switch ((onRenew, onRetry)) {
      (final renew?, _) => (renewLabel, renew),
      (_, final retry?) => (syncRetryLabel, retry),
      _ => null,
    };
    // With large text the pill goes under the status line.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final pillButton = pill == null
        ? null
        : FilledButton(
            style: context.buttonStyles.compact,
            onPressed: pill.$2,
            child: Text(pill.$1),
          );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.cardPadding,
              ),
              child: Row(
                spacing: AppSpacing.md,
                children: [
                  CookieLogo(name: connection.bankName, logo: logo),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.xxs,
                      children: [
                        Text(
                          connection.bankName,
                          style: theme.textTheme.titleMedium,
                        ),
                        statusLine,
                        if (stacked && pillButton != null) pillButton,
                      ],
                    ),
                  ),
                  if (!stacked && pillButton != null) pillButton,
                ],
              ),
            ),
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.cardPadding,
                ),
                child: SyncNote(note),
              ),
            ...accounts,
          ],
        ),
      ),
    );
  }
}

/// The card "Conti manuali": Contanti, then the manual accounts.
class _ManualCard extends StatelessWidget {
  const new({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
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
              child: Text(
                manualAccountsTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            ...rows,
          ],
        ),
      ),
    );
  }
}

/// A row of an account: name and subtitle on the left, the balance on the
/// right, the labels under them.
class _AccountRow extends StatelessWidget {
  const new({
    required this.name,
    required this.subtitle,
    required this.balance,
    required this.onTap,
    this.excluded = false,
    this.notUpdated = false,
    this.otherCurrencies,
    this.note,
  });

  final String name;
  final String subtitle;
  final String balance;
  final VoidCallback onTap;
  final bool excluded;
  final bool notUpdated;

  /// "Anche 12,40 USD · 3,00 GBP".
  final String? otherCurrencies;

  /// "Saldo iniziale non indicato".
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final balanceText = Text(
      balance,
      style: theme.textTheme.bodyLarge?.amount.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: theme.textTheme.bodyLarge),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: variant),
        ),
      ],
    );
    final twoLines = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.cardPadding,
            vertical: AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xxs,
            children: [
              if (twoLines) ...[
                texts,
                balanceText,
              ] else
                Row(
                  spacing: AppSpacing.md,
                  children: [
                    Expanded(child: texts),
                    balanceText,
                  ],
                ),
              if (otherCurrencies case final text?)
                Text(
                  text,
                  style: theme.textTheme.bodySmall?.amount.copyWith(
                    color: variant,
                  ),
                ),
              if (note case final note?)
                Text(
                  note,
                  style: theme.textTheme.bodySmall?.copyWith(color: variant),
                ),
              if (excluded || notUpdated)
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    if (excluded)
                      const AccountLabel(
                        icon: Symbols.visibility_off_rounded,
                        text: excludedLabel,
                      ),
                    if (notUpdated)
                      AccountLabel(
                        icon: Symbols.sync_problem_rounded,
                        text: notUpdatedLabel,
                        color: context.appColors.avviso,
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

/// A row that opens something: the application, the archived accounts.
class _NavigationRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.expanded,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// Null for a row that opens a screen.
  final bool? expanded;

  @override
  Widget build(BuildContext context) => Material(
    // Its own Material: the shell paints the background of the tabs.
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: AppSizes.listRowMinHeight,
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Icon(switch (expanded) {
        true => Symbols.expand_less_rounded,
        false => Symbols.expand_more_rounded,
        null => Symbols.chevron_right_rounded,
      }),
      onTap: onTap,
    ),
  );
}
