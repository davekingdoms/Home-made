import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/design/notice_card.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/accounts/account_name.dart'
    show accountName, paypalName;
import 'package:homemade/features/finance/accounts/account_notes.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/amount_sheet.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/features/finance/accounts/cash_count_sheet.dart';
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart'
    show CachedLine;
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show directMessage;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart'
    show deleteLabel, movementRefusalSnack, queuedSnack;
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show detailPath;
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/settings/paypal_settings_screen.dart'
    show chooseFundingAccount, notSet;
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of H2 (`docs/spec/conti.md`).
const shownBalanceTitle = 'Saldo mostrato';
const defaultLabel = 'predefinito';
const defaultChoice = 'Predefinito';
const countInTotalTitle = 'Conta nel totale';
const excludedNote = 'Il conto resta nei movimenti e nel bilancio.';
const updateLabel = 'Aggiorna';
const onlyEurosNote = 'Nel totale contano solo gli euro.';
const computedNote = 'Saldo calcolato dai movimenti';
const notGiven = 'Non indicato';
const editLabel = 'Modifica';
const renameLabel = 'Rinomina';
const archiveLabel = 'Archivia';
const restoreLabel = 'Ripristina';
const archivedTitle = 'Archiviato';
const archiveQuestion = 'Archiviare il conto?';
const archiveText =
    'Non si importano più i suoi movimenti e non conta nel totale. Quelli '
    'già arrivati restano.';
const archivedSnack = 'Conto archiviato';
const restoredSnack = 'Conto ripristinato';
const undoLabel = 'Annulla';
const deleteAccountTitle = 'Eliminare il conto?';
const deletedAccountSnack = 'Conto eliminato';
const accountChangesWaiting =
    'Prima invia o scarta le modifiche dei suoi movimenti';
const notAuthorizedText =
    'Non più autorizzato dalla banca: collegalo di nuovo per riprenderlo.';
const linkAgainLabel = 'Collega di nuovo';
const seeAllLabel = 'Vedi tutti';
const fundingTitle = 'Addebiti su';
const needsConnectionText = 'Serve la connessione';
const notSavedText = 'Non salvato: riprova';
const savedText = 'Salvato';
const accountMissingText = 'Conto non disponibile';
const movementsTitle = 'Movimenti';
const cancelLabel = 'Annulla';
const nameFieldLabel = 'Nome';

/// "Saldo iniziale al 1° gen".
String openingTitleOn(DateTime start) => 'Saldo iniziale al ${dayMonth(start)}';

/// "al 1° gen, la tua data di inizio".
String openingSubtitle(DateTime start) =>
    'al ${dayMonth(start)}, la tua data di inizio';

/// What goes with a manual account of [movements] movements, [shared] of
/// them with a share of other members; null when they are not known. To
/// keep the history there is the archive, where an [archived] one already is.
String deleteAccountText({
  int? movements,
  int shared = 0,
  bool archived = false,
}) => [
  switch (movements) {
    null => 'Spariscono il conto e tutti i suoi movimenti.',
    0 => 'Il conto non ha movimenti.',
    1 => 'Spariscono il conto e il suo movimento.',
    _ => 'Spariscono il conto e i suoi $movements movimenti.',
  },
  if (shared == 1)
    'Uno è condiviso: cambia anche il saldo tra i membri.'
  else if (shared > 1)
    '$shared sono condivisi: cambia anche il saldo tra i membri.',
  if (movements != 0) 'I suoi giroconti si annullano.',
  if (movements == 0)
    'Non si può tornare indietro.'
  else if (archived)
    'Non si può tornare indietro: per tenere lo storico lascialo archiviato.'
  else
    'Non si può tornare indietro: per tenere lo storico usa «Archivia».',
].join(' ');

/// "al 6 dic, 13:10".
String balanceDateText(DateTime time) => 'al ${dayMonth(time)}, ${clock(time)}';

/// Dettaglio conto (H2): a bank, card or PayPal account with its balances,
/// the balance shown, "Conta nel totale", the update and the consent; cash
/// and manual accounts with their balance and the opening balance; the
/// last five movements; rename, archive and restore. The changes need the
/// network (it73-5).
class AccountDetailScreen extends ConsumerStatefulWidget {
  const new({required this.accountId, super.key});

  final String accountId;

  @override
  ConsumerState<AccountDetailScreen> createState() =>
      _AccountDetailScreenState();
}

class _AccountDetailScreenState extends ConsumerState<AccountDetailScreen> {
  AccountsOverview? _overview;
  bool _failed = false;
  bool _saving = false;

  BankLinkRepository get _banks => ref.read(bankLinkRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    try {
      final overview = await _banks.readOverview();
      if (mounted) {
        setState(() {
          _overview = overview;
          _failed = false;
        });
        unawaited(
          ref
              .read(historyControllerProvider.notifier)
              .refresh(HistoryKind.account, widget.accountId),
        );
      }
    } on Object catch (error) {
      developer.log(
        'read account failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  void _snack(String text, {String? actionLabel, VoidCallback? onAction}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          action: actionLabel != null && onAction != null
              ? SnackBarAction(label: actionLabel, onPressed: onAction)
              : null,
        ),
      );
  }

  /// Saves [change]; false when it failed (the snackbar says why).
  Future<bool> _save(AccountChange change, {String? done = savedText}) async {
    setState(() => _saving = true);
    try {
      await _banks.updateAccount(widget.accountId, change);
      await _read();
      unawaited(_refreshCache());
      if (done != null && mounted) _snack(done);
      return true;
    } on Object catch (error) {
      developer.log(
        'save account failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (mounted) {
        _snack(
          BankLinkError.of(error) == BankLinkError.connection
              ? needsConnectionText
              : notSavedText,
        );
      }
      return false;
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

  Future<void> _rename(OwnAccount account, String defaultName) async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(initial: account.name),
    );
    if (chosen == null || !mounted) return;
    final name = chosen.trim().isEmpty ? defaultName : chosen.trim();
    if (name == account.name || name.isEmpty) return;
    await _save(AccountChange(name: name));
  }

  Future<void> _archive() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(archiveQuestion),
        content: const Text(archiveText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(cancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(archiveLabel),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final done = await _save(const AccountChange(archived: true), done: null);
    if (done && mounted) {
      _snack(
        archivedSnack,
        actionLabel: undoLabel,
        onAction: () =>
            unawaited(_save(const AccountChange(archived: false), done: null)),
      );
    }
  }

  /// "Elimina" of a manual account: the confirmation with the red button
  /// says what goes with it, then `delete_manual_account`, only online.
  Future<void> _delete(OwnAccount account) async {
    final finance = ref.read(financeControllerProvider);
    final snapshot = finance.snapshot;
    final lines = [
      if (snapshot != null)
        for (final line in snapshot.lines)
          if (snapshot.transactions[line.transactionId]?.accountId ==
              account.id)
            line,
    ];
    final sure = await confirmDanger(
      context,
      title: deleteAccountTitle,
      text: deleteAccountText(
        movements: snapshot == null
            ? null
            : {for (final line in lines) line.transactionId}.length,
        shared: {
          for (final line in lines)
            if (_shared(snapshot!, line)) line.transactionId,
        }.length,
        archived: account.archived,
      ),
      action: deleteLabel,
    );
    if (!sure || !mounted) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final views = ref.read(transactionsViewControllerProvider.notifier);
    final outcome = await ref
        .read(financeControllerProvider.notifier)
        .direct<OpResult>(
          lineIds: {for (final line in lines) line.id},
          call: (_) =>
              _banks.deleteManualAccount(account.id, version: account.version),
          outcome: (answer) => answer,
          // Changed elsewhere: H2 shows it again before another try.
          stillValid: (_) => false,
        );
    // Also when H2 was left meanwhile.
    if (outcome.status == DirectStatus.done) views.forgetAccount(account.id);
    if (!mounted) return;
    if (outcome.status != DirectStatus.done) {
      setState(() => _saving = false);
      _snack(
        outcome.status == DirectStatus.blocked
            ? accountChangesWaiting
            : directMessage(outcome, done: deletedAccountSnack),
      );
      if (outcome.status == DirectStatus.conflict) await _read();
      return;
    }
    context.go(accountsPath);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(deletedAccountSnack),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  static bool _shared(FinanceSnapshot snapshot, CachedLine line) =>
      snapshot.shares[line.id]?.any(
        (share) => share.memberId != line.paidByMemberId,
      ) ??
      false;

  Future<void> _chooseShownBalance(OwnAccount account) async {
    final euros = [
      for (final balance in account.balances)
        if (balance.currency == 'EUR') balance,
    ];
    final fallback = defaultBalanceType(euros.map((b) => b.type));
    final chosen = await showDetailSheet<({String? type})>(
      context,
      (context) => _ShownBalanceSheet(
        balances: euros,
        defaultType: fallback,
        selected: account.preferredBalanceType,
        card: account.cashAccountType == 'CARD',
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen.type == account.preferredBalanceType) return;
    await _save(
      chosen.type == null
          ? const AccountChange(defaultBalanceType: true)
          : AccountChange(preferredBalanceType: chosen.type),
    );
  }

  Future<void> _chooseOpening(OwnAccount account, DateTime start) async {
    final chosen = await showDetailSheet<AmountChoice>(
      context,
      (context) => AmountSheet(
        title: openingTitle,
        subtitle: openingSubtitle(start),
        initialCents: account.openingBalanceCents,
        debtSwitch:
            account.kind == 'manual' && account.cashAccountType == 'CARD',
        note: openingNote,
        skipLabel: account.kind == 'cash' && account.openingBalanceCents == null
            ? dontKnowLabel
            : null,
      ),
    );
    if (chosen == null || chosen.skipped || !mounted) return;
    if (chosen.cents == account.openingBalanceCents) return;
    await _save(AccountChange(openingBalanceCents: chosen.cents));
  }

  /// H3 "Conta i contanti" (`docs/spec/conti.md`): the difference goes
  /// through the queue, with "Annulla"; the first count sets the opening
  /// balance, only online, and a negative rest becomes a difference.
  Future<void> _countCash(OwnAccount account, DateTime start) async {
    final balance = account.balance?.cents ?? account.openingBalanceCents ?? 0;
    final chosen = await showDetailSheet<CashCount>(
      context,
      (context) => CashCountSheet(
        balance: balance,
        openingBalance: account.openingBalanceCents,
        startDay: dayMonth(start),
      ),
    );
    if (chosen == null || !mounted) return;
    switch (chosen) {
      case RecordDifference(:final cents):
        await _recordDifference(account, cents, undo: true);
      case SetOpening(:final opening, :final rest):
        final saved = await _save(
          AccountChange(openingBalanceCents: opening),
          done: rest == 0 ? savedText : null,
        );
        if (saved && rest != 0) {
          await _recordDifference(account, rest, undo: false);
        }
    }
  }

  /// A Differenza di cassa of [cents] (negative: an expense) on the cash,
  /// today, the own share: a new manual movement through the queue.
  Future<void> _recordDifference(
    OwnAccount account,
    int cents, {
    required bool undo,
  }) async {
    final controller = ref.read(financeControllerProvider.notifier);
    final snapshot = ref.read(financeControllerProvider).snapshot;
    final kind = cents < 0 ? MovementKind.expense : MovementKind.income;
    final category = snapshot?.categories.values
        .where(
          (category) =>
              category.systemKey == 'cash_difference' &&
              category.kind == kind.key,
        )
        .firstOrNull;
    if (category == null) {
      _snack(notSavedText);
      return;
    }
    final outcome = await controller.saveMovement(
      ManualMovement(
        id: const Uuid().v4(),
        kind: kind,
        cents: cents.abs(),
        date: isoDate(dateOnly(ref.read(wallClockProvider)())),
        accountId: account.id,
        categoryId: category.id,
      ),
      hold: undo,
    );
    if (!mounted) return;
    final enqueued = outcome.enqueued;
    if (outcome.status == MovementSaved.refused || enqueued == null) {
      _snack(movementRefusalSnack(outcome.error));
      return;
    }
    if (!undo) {
      _snack(
        outcome.status == MovementSaved.saved
            ? differenceRecordedSnack
            : queuedSnack,
      );
      unawaited(_read());
      return;
    }
    var undone = false;
    final closed = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final snack = closed.showSnackBar(
      SnackBar(
        content: const Text(differenceRecordedSnack),
        behavior: SnackBarBehavior.floating,
        persist: false,
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () {
            undone = true;
            unawaited(controller.undo(enqueued));
          },
        ),
      ),
    );
    await snack.closed;
    if (undone) return;
    await controller.release(enqueued.op.id);
    await controller.send();
    if (mounted) await _read();
  }

  Future<void> _sync(OwnConnection connection) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final outcome = await ref.read(manualSyncProvider.notifier).sync([
      (id: connection.id, bankName: connection.bankName),
    ]);
    if (!mounted) return;
    await _read();
    showSyncOutcome(messenger, outcome, router: router, ref: ref);
  }

  void _seeAll() {
    ref
        .read(transactionsViewControllerProvider.notifier)
        .openForAccount(widget.accountId);
    context.go(screenPathOfTransactions);
  }

  @override
  Widget build(BuildContext context) {
    final running = ref.watch(
      manualSyncProvider.select((state) => state.running),
    );
    final overview = _overview;
    final account = overview?.account(widget.accountId);
    final theme = Theme.of(context);
    if (overview == null || account == null) {
      return Scaffold(
        appBar: AppBar(),
        body: ContentColumn(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              if (overview == null && !_failed)
                const Center(child: CircularProgressIndicator())
              else ...[
                Text(
                  overview == null
                      ? readAccountsFailedMessage
                      : accountMissingText,
                  textAlign: TextAlign.center,
                ),
                if (overview == null)
                  Center(
                    child: FilledButton(
                      onPressed: () => unawaited(_read()),
                      child: const Text(syncRetryLabel),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    final now = ref.read(wallClockProvider)();
    final connection = overview.connection(account.connectionId);
    final status = connection == null
        ? null
        : bankStatusOf(
            connection,
            now,
            hasCredentials: overview.credentials != null,
          );
    final name = ownAccountName(overview.accounts, account);
    final variant = theme.colorScheme.onSurfaceVariant;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: variant);
    final started = !dateOnly(now).isBefore(overview.memberStartDate);
    final fromBank = account.fromBank;
    final paypal = account.kind == 'paypal';
    final syncing = connection != null && running.contains(connection.id);

    final subtitle = [
      if (connection != null) connection.bankName,
      if (account.kind == 'manual')
        '${accountKindText(account)} · conto manuale'
      else if (account.kind != 'cash')
        accountKindText(account),
      if (account.identifier case final identifier? when fromBank)
        maskedIdentifier(identifier),
    ].join(' · ');

    final balance = account.balance;
    final card = account.cashAccountType == 'CARD';
    final head = <Widget>[
      if (account.archivedByServer)
        NoticeCard(
          kind: NoticeKind.warning,
          title: notAuthorizedText,
          actionLabel: connection == null ? null : linkAgainLabel,
          onAction: connection == null
              ? null
              : () => context.go(renewPath(connection.id)),
        )
      else if (account.archived)
        const NoticeCard(kind: NoticeKind.info, title: archivedTitle),
      if (subtitle.isNotEmpty) Text(subtitle, style: muted),
      Text(
        balance == null ? noBalance : Money(balance.cents).format(),
        style: theme.textTheme.displaySmall?.amount,
      ),
      if (!fromBank)
        Text(computedNote, style: muted)
      else if (balance != null)
        Text(
          [
            balanceTypeName(balance.type, card: card),
            if (balance.fetchedAt case final at?) balanceDateText(at),
          ].join(' · '),
          style: muted,
        ),
    ];

    final history = ref.watch(
      historyControllerProvider.select(
        (state) => state.chart(HistoryKind.account, account.id),
      ),
    );

    final otherBalances = <Widget>[
      if (paypal) ...[
        for (final other in currencyBalances(account))
          if (other.currency != 'EUR')
            _BalanceLine(
              label: other.currency,
              amount: Money(other.cents, currency: other.currency).format(),
            ),
        Text(onlyEurosNote, style: muted),
      ] else if (fromBank)
        for (final other in account.balances)
          if (other.currency == 'EUR' && other.type != balance?.type)
            _BalanceLine(
              label: balanceTypeName(other.type, card: card),
              amount: Money(other.cents).format(),
            ),
    ];

    final editable = !account.archived && !_saving;
    final euros = account.balances.where((b) => b.currency == 'EUR');
    final defaultType = defaultBalanceType(euros.map((b) => b.type));
    final validUntil = connection?.validUntil?.toLocal();
    final consentAction =
        status != null && status.kind.renews && started && connection != null;
    final snapshot = ref.watch(financeControllerProvider).snapshot;
    final entries = <Widget>[
      if (fromBank && !paypal && euros.isNotEmpty)
        DetailEntry(
          icon: Symbols.account_balance_wallet_rounded,
          title: shownBalanceTitle,
          value: switch (account.preferredBalanceType) {
            final type? when euros.any((b) => b.type == type) =>
              balanceTypeName(type, card: card),
            _ =>
              '${balanceTypeName(defaultType ?? '', card: card)} · '
                  '$defaultLabel',
          },
          onTap: editable
              ? () => unawaited(_chooseShownBalance(account))
              : null,
        ),
      if (!fromBank)
        DetailEntry(
          icon: Symbols.flag_rounded,
          title: openingTitleOn(overview.memberStartDate),
          value: account.openingBalanceCents == null
              ? notGiven
              : Money(account.openingBalanceCents!).format(),
          onTap: editable
              ? () =>
                    unawaited(_chooseOpening(account, overview.memberStartDate))
              : null,
        ),
      DetailSwitch(
        icon: Symbols.functions_rounded,
        title: countInTotalTitle,
        value: !account.excludedFromTotal,
        onChanged: editable
            ? (on) => unawaited(_save(AccountChange(excludedFromTotal: !on)))
            : null,
      ),
      if (connection != null && !account.archived) ...[
        _ActionEntry(
          icon: Symbols.sync_rounded,
          title: syncing
              ? updatingText
              : connection.lastSuccessAt == null
              ? waitingFirstSyncText
              : 'Aggiornato '
                    '${updatedText(connection.lastSuccessAt!.toLocal(), now)}',
          busy: syncing,
          actionLabel: updateLabel,
          onAction: syncing || connection.status != 'active'
              ? null
              : () => unawaited(_sync(connection)),
        ),
        if (validUntil != null)
          _ActionEntry(
            icon: Symbols.verified_user_rounded,
            title: 'Consenso fino al ${dayMonthYear(validUntil)}',
            actionLabel: consentAction ? renewLabel : null,
            onAction: consentAction
                ? () => context.go(renewPath(connection.id))
                : null,
          ),
      ],
      if (paypal && !account.archived)
        DetailEntry(
          icon: Symbols.account_balance_rounded,
          title: fundingTitle,
          value:
              accountName(
                snapshot?.accounts ?? const {},
                snapshot?.accounts[account.id]?.fundingAccountId,
              ) ??
              notSet,
          onTap: snapshot?.accounts[account.id] == null || _saving
              ? null
              : () => unawaited(chooseFundingAccount(context, ref, account.id)),
        ),
    ];

    final items = snapshot == null
        ? const <TransactionItem>[]
        : filterItems(
            allItems(
              snapshot,
              marks: lineMarks(ref.watch(financeControllerProvider).ops),
            ),
            TransactionFilters(
              period: const TransactionPeriod.all(),
              accountIds: {account.id},
            ),
          ).take(5).toList();

    final errorColor = theme.colorScheme.error;
    final menu = <PopupMenuEntry<VoidCallback>>[
      if (account.kind != 'cash' && !account.archivedByServer) ...[
        PopupMenuItem(
          value: () =>
              unawaited(_rename(account, _defaultName(account, connection))),
          child: const Text(renameLabel),
        ),
        if (account.archived)
          PopupMenuItem(
            value: () => unawaited(
              _save(const AccountChange(archived: false), done: restoredSnack),
            ),
            child: const Text(restoreLabel),
          )
        else
          PopupMenuItem(
            value: () => unawaited(_archive()),
            child: const Text(archiveLabel),
          ),
      ] else if (account.archivedByServer)
        PopupMenuItem(
          value: () =>
              unawaited(_rename(account, _defaultName(account, connection))),
          child: const Text(renameLabel),
        ),
      if (account.kind == 'manual')
        PopupMenuItem(
          value: () => unawaited(_delete(account)),
          child: Text(deleteLabel, style: TextStyle(color: errorColor)),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          if (menu.isNotEmpty)
            PopupMenuButton<VoidCallback>(
              enabled: !_saving,
              itemBuilder: (_) => menu,
              onSelected: (action) => action(),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _read,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            ContentColumn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.md,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.xxs,
                    children: head,
                  ),
                  if (history != null) HistoryChart(history),
                  if (otherBalances.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.xxs,
                      children: otherBalances,
                    ),
                  EntryGroup(children: entries),
                  if (account.kind == 'cash' && !account.archived)
                    FilledButton.tonalIcon(
                      icon: const Icon(Symbols.payments_rounded),
                      label: const Text(cashCountTitle),
                      onPressed: started && !_saving
                          ? () => unawaited(
                              _countCash(account, overview.memberStartDate),
                            )
                          : null,
                    ),
                  if (account.excludedFromTotal)
                    Text(excludedNote, style: muted),
                  for (final note in account.notes) SyncNote(note),
                  if (items.isNotEmpty) ...[
                    Text(movementsTitle, style: theme.textTheme.titleMedium),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (final item in items)
                            TransactionRow(
                              key: ValueKey(item.key),
                              icon: item.icon,
                              classified: item.classified,
                              title: item.title,
                              subtitle: item.subtitle,
                              secondLine: item.secondLine,
                              amount: item.amount,
                              tone: switch (item.tone) {
                                AmountTone.income => TransactionRowTone.income,
                                AmountTone.expense =>
                                  TransactionRowTone.expense,
                                AmountTone.offBudget =>
                                  TransactionRowTone.offBudget,
                                AmountTone.muted => TransactionRowTone.muted,
                              },
                              share: item.share,
                              tags: item.tags,
                              semanticLabel: item.semanticLabel,
                              onTap: item.transactionId == null
                                  ? null
                                  : () => context.go(
                                      detailPath(item.transactionId!),
                                    ),
                            ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _seeAll,
                        child: const Text(seeAllLabel),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The name an empty "Rinomina" goes back to: "PayPal", "Banca 1234",
  /// the name it has for a manual account.
  static String _defaultName(OwnAccount account, OwnConnection? connection) {
    if (account.kind == 'paypal') return paypalName;
    final digits = lastDigits(account);
    if (connection != null && digits != null) {
      return '${connection.bankName} $digits';
    }
    return account.name;
  }
}

/// The path of Movimenti.
const screenPathOfTransactions = '/finance/transactions';

/// A balance of another type or currency: "Contabile 1.234,56 €".
class _BalanceLine extends StatelessWidget {
  const new({required this.label, required this.amount});

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        Text(amount, style: theme.textTheme.bodyMedium?.amount),
      ],
    );
  }
}

/// An entry with a text button on the right: "Aggiornato alle 13:10 ·
/// Aggiorna", "Consenso fino al 14 mag 2031 · Rinnova".
class _ActionEntry extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            6,
            AppSpacing.sm,
            6,
          ),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              if (busy)
                const SizedBox.square(
                  dimension: 22,
                  child: Padding(
                    padding: EdgeInsets.all(3),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Icon(icon, size: 22, color: scheme.onSurfaceVariant),
              Expanded(child: Text(title, style: theme.textTheme.bodyLarge)),
              if (actionLabel case final label?)
                TextButton(onPressed: onAction, child: Text(label)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sheet "Saldo mostrato": "Predefinito" with the type it gives, then
/// one row for each type in EUR.
class _ShownBalanceSheet extends StatelessWidget {
  const new({
    required this.balances,
    required this.defaultType,
    required this.selected,
    required this.card,
  });

  final List<AccountBalance> balances;
  final String? defaultType;
  final String? selected;

  /// Whether the account is a credit card, for the name of `OTHR`.
  final bool card;

  @override
  Widget build(BuildContext context) {
    final fallback = balances
        .where((balance) => balance.type == defaultType)
        .firstOrNull;
    final known = balances.any((balance) => balance.type == selected);
    Widget option(String? type, String title, String? subtitle) {
      final on = type == null ? !known : type == selected;
      return Semantics(
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: ListTile(
          leading: Icon(
            on
                ? Symbols.radio_button_checked_rounded
                : Symbols.radio_button_unchecked_rounded,
          ),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          onTap: () =>
              Navigator.of(context).pop<({String? type})>((type: type)),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: SheetTitle(shownBalanceTitle),
            ),
            const SizedBox(height: AppSpacing.sm),
            option(
              null,
              defaultChoice,
              fallback == null
                  ? null
                  : '${balanceTypeName(fallback.type, card: card)} · '
                        '${Money(fallback.cents).format()}',
            ),
            for (final balance in balances)
              option(
                balance.type,
                '${balanceTypeName(balance.type, card: card)} · '
                '${Money(balance.cents).format()}',
                null,
              ),
          ],
        ),
      ),
    );
  }
}

/// "Rinomina": the field with the name; empty goes back to the default.
class _RenameDialog extends StatefulWidget {
  const new({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text(renameLabel),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 60,
      decoration: const InputDecoration(labelText: nameFieldLabel),
      onSubmitted: (value) => Navigator.of(context).pop(value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text(cancelLabel),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text(saveLabel),
      ),
    ],
  );
}
