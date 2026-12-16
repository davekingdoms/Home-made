import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart'
    show accountKindLabel;
import 'package:homemade/features/finance/accounts/bank_logos.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart'
    show credentialsTitle, retryLabel;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of H1 (`docs/spec/conti.md`).
const accountsTitle = 'I tuoi conti';
const linkBankLabel = 'Collega banca';
const firstBankTitle = 'Collega la tua prima banca';
const firstBankText =
    'I conti e i movimenti arrivano da soli, tre volte al giorno.';
const credentialsSetLabel = 'Impostata';
const credentialsMissingLabel = 'Da impostare';
const renewLabel = 'Rinnova';
const readAccountsFailedMessage = 'Non riesco a leggere i conti';

/// "Potrai collegare le banche dal 1° gen."
String linkFromText(DateTime start) {
  final day = start.day == 1 ? '1°' : '${start.day}';
  const months = [
    'gen',
    'feb',
    'mar',
    'apr',
    'mag',
    'giu',
    'lug',
    'ago',
    'set',
    'ott',
    'nov',
    'dic',
  ];
  return 'Potrai collegare le banche dal $day ${months[start.month - 1]}.';
}

/// Path of H1.
const accountsPath = '/finance/accounts';

/// Path of "Rinnova" of the connection [id].
String renewPath(String id) => '$bankLinkPath?connection=$id';

/// I tuoi conti (H1), the part of iteration 7.2: a card for each own bank
/// with its status line and the names of its accounts, "Collega banca"
/// and the row of the Enable Banking application (H6). The total, the
/// balances, cash and manual accounts and H2 come with iteration 7.3.
class AccountsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  AccountsOverview? _overview;
  bool _failed = false;

  late final BankLogos _logos = ref.read(bankLogosProvider);

  @override
  void initState() {
    super.initState();
    _logos.addListener(_logosChanged);
    unawaited(_read());
  }

  void _logosChanged() {
    if (mounted) setState(() {});
  }

  DateTime _now() => ref.read(wallClockProvider)();

  Future<void> _read() async {
    setState(() => _failed = false);
    try {
      final overview = await ref
          .read(bankLinkRepositoryProvider)
          .readOverview();
      if (!mounted) return;
      setState(() => _overview = overview);
      if (overview.connections.isNotEmpty) _logos.load();
    } on Object catch (error) {
      developer.log(
        'read accounts failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (mounted) setState(() => _failed = true);
    }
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
  }

  @override
  void dispose() {
    _logos.removeListener(_logosChanged);
    _router?.routerDelegate.removeListener(_routeChanged);
    super.dispose();
  }

  /// Back on H1 from H4 or H6: their changes show.
  void _routeChanged() {
    final path = _router?.routerDelegate.currentConfiguration.uri.path;
    final onTop = path == accountsPath;
    if (onTop && !_onTop && mounted) unawaited(_read());
    _onTop = onTop;
  }

  void _open(String path) => context.go(path);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overview = _overview;
    final now = _now();
    final logos = _logos;
    final children = <Widget>[
      Text(accountsTitle, style: theme.textTheme.headlineLarge),
    ];
    if (overview == null) {
      children.add(
        _failed
            ? Column(
                spacing: AppSpacing.md,
                children: [
                  const Text(readAccountsFailedMessage),
                  FilledButton(
                    onPressed: () => unawaited(_read()),
                    child: const Text(retryLabel),
                  ),
                ],
              )
            : const Center(child: CircularProgressIndicator()),
      );
    } else {
      final hasCredentials = overview.credentials != null;
      final banks = [
        for (final connection in overview.connections)
          if (bankStatusOf(connection, now, hasCredentials: hasCredentials)
              case final status?)
            (connection, status),
      ];
      final started = !dateOnly(now).isBefore(overview.memberStartDate);
      void link() => _open(bankLinkPath);
      if (banks.isEmpty) {
        children.add(_FirstBankCard(onLink: started ? link : null));
      } else {
        for (final (connection, status) in banks) {
          children.add(
            _BankCard(
              connection: connection,
              logo: logos.of(connection.bankName),
              status: status,
              onRenew: status.kind.renews && started
                  ? () => _open(renewPath(connection.id))
                  : null,
              onCredentials: status.kind == BankStatusKind.credentials
                  ? () => _open(credentialsPath)
                  : null,
            ),
          );
        }
        children.add(
          FilledButton.icon(
            onPressed: started ? link : null,
            icon: const Icon(Symbols.account_balance_rounded),
            label: const Text(linkBankLabel),
          ),
        );
      }
      if (!started) {
        children.add(
          Text(
            linkFromText(overview.memberStartDate),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      children.add(
        // Its own Material: the shell paints the background of the tabs.
        Material(
          type: MaterialType.transparency,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: AppSizes.listRowMinHeight,
            leading: const Icon(Symbols.key_rounded),
            title: const Text(credentialsTitle),
            subtitle: Text(
              hasCredentials ? credentialsSetLabel : credentialsMissingLabel,
            ),
            trailing: const Icon(Symbols.chevron_right_rounded),
            onTap: () => _open(credentialsPath),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _read,
      child: ListView(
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
    );
  }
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
    required this.onRenew,
    required this.onCredentials,
  });

  final OwnConnection connection;
  final BankStatus status;

  /// The logo of the bank, or null for its initial.
  final Uri? logo;

  /// "Rinnova"; null without the pill.
  final VoidCallback? onRenew;

  /// The status line opens H6; null otherwise.
  final VoidCallback? onCredentials;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
    final onRenew = this.onRenew;
    final statusLine = Row(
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            Row(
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
                      if (onCredentials case final open?)
                        InkWell(onTap: open, child: statusLine)
                      else
                        statusLine,
                    ],
                  ),
                ),
                if (onRenew != null)
                  FilledButton(
                    style: context.buttonStyles.compact,
                    onPressed: onRenew,
                    child: const Text(renewLabel),
                  ),
              ],
            ),
            for (final account in connection.accounts)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(account.name, style: theme.textTheme.bodyLarge),
                  Text(
                    accountKindLabel(account.kind),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
