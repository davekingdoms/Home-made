import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/analytics/analysis_cards.dart'
    show AnalysisMessage;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/savings/link_saving_sheets.dart';
import 'package:homemade/features/finance/savings/piggy_bank_form.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/features/finance/savings/piggy_banks_screen.dart';
import 'package:homemade/features/finance/savings/put_aside_sheet.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show detailPath;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the detail (`docs/spec/riepilogo-saldi.md`, C4).
const piggyBankMissingTitle = 'Salvadanaio non disponibile';
const piggyBankMissingText = 'Non c’è più, o non ne fai più parte.';
const byMemberTitle = 'Quanto ha messo ciascuno';
const historyTitle = 'Storico';
const noEntriesText =
    'Ancora niente: accantona una somma o collega un movimento di tipo '
    'Risparmio.';
const editPiggyBankLabel = 'Modifica';
const archivePiggyBankLabel = 'Archivia';
const restorePiggyBankLabel = 'Ripristina';
const archivedPiggyBankText = 'Archiviato';
const savedPiggyBankSnack = 'Salvato';
const archivedPiggyBankSnack = 'Salvadanaio archiviato';
const restoredPiggyBankSnack = 'Salvadanaio ripristinato';

/// "18 nov · accantonato · Conto di prova"; the account only on the own
/// entries, "versato" with a movement, "prelevato" what went out.
String entryText(
  PiggyBankEntry entry,
  DateTime today, {
  FinanceSnapshot? snapshot,
}) => [
  if (entry.date.year == today.year)
    dayMonth(entry.date)
  else
    dayMonthYear(entry.date),
  if (entry.cents < 0)
    'prelevato'
  else if (entry.real)
    'versato'
  else
    'accantonato',
  if (snapshot != null) ?accountName(snapshot.accounts, entry.accountId),
].join(' · ');

/// Dettaglio del salvadanaio (C4.1): how far it is, what to do, how much
/// each member put in and the history. The changes need the network.
class PiggyBankScreen extends ConsumerStatefulWidget {
  const new({required this.bankId, super.key});

  final String bankId;

  @override
  ConsumerState<PiggyBankScreen> createState() => _PiggyBankScreenState();
}

class _PiggyBankScreenState extends ConsumerState<PiggyBankScreen> {
  bool _saving = false;

  /// Whether the read of the opening is over: only then a piggy bank that
  /// is not there, as a new one from a notification, is missing.
  bool _read = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    await readPiggyBanks(ref);
    if (mounted) setState(() => _read = true);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _sheet(Widget sheet) async {
    final saved = await showDetailSheet<bool>(context, (_) => sheet);
    if (saved ?? false) _snack(savedPiggyBankSnack);
  }

  Future<void> _archive(PiggyBank bank) async {
    setState(() => _saving = true);
    final outcome = await ref
        .read(piggyBanksControllerProvider.notifier)
        .save(
          (repository) => repository.archive(
            id: bank.id,
            version: bank.version,
            archived: !bank.archived,
          ),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    _snack(
      !outcome.saved
          ? piggyBankRefusal(outcome)
          : bank.archived
          ? restoredPiggyBankSnack
          : archivedPiggyBankSnack,
    );
  }

  /// An own entry: the sheet to change it, or its movement.
  VoidCallback? _onEntry(PiggyBank bank, PiggyBankEntry entry, bool enabled) {
    if (entry.transactionId case final id?) {
      return () => context.go(detailPath(id));
    }
    return entry.accountId == null || bank.archived || !enabled
        ? null
        : () => unawaited(_sheet(PutAsideSheet(bank: bank, entry: entry)));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(piggyBanksControllerProvider.select((state) => state.data), (
      _,
      data,
    ) {
      if (data == null) return;
      unawaited(
        ref
            .read(historyControllerProvider.notifier)
            .refresh(HistoryKind.piggyBank, widget.bankId),
      );
    });
    final state = ref.watch(piggyBanksControllerProvider);
    final data = state.data;
    final bank = data?.bank(widget.bankId);
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final enabled = !state.offline && !_saving;
    return Scaffold(
      appBar: AppBar(
        title: Text(bank?.name ?? piggyBanksTitle, maxLines: 2),
        actions: [
          if (state.offline) const FinanceStatusChip(offlineText),
          if (bank != null)
            PopupMenuButton<VoidCallback>(
              enabled: enabled,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () =>
                      unawaited(_sheet(PiggyBankEditSheet(bank: bank))),
                  child: const Text(editPiggyBankLabel),
                ),
                PopupMenuItem(
                  value: () => unawaited(_archive(bank)),
                  child: Text(
                    bank.archived
                        ? restorePiggyBankLabel
                        : archivePiggyBankLabel,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: ref.read(piggyBanksControllerProvider.notifier).refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.xs,
            AppSpacing.screenMargin,
            AppSpacing.xl,
          ),
          children: [
            ContentColumn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.lg,
                children:
                    data == null || bank == null && (!_read || state.failed)
                    ? [PiggyBanksMissing(state: state)]
                    : bank == null
                    ? const [
                        AnalysisMessage(
                          icon: Symbols.savings_rounded,
                          title: piggyBankMissingTitle,
                          text: piggyBankMissingText,
                        ),
                      ]
                    : _content(bank, snapshot, enabled: enabled),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    PiggyBank bank,
    FinanceSnapshot? snapshot, {
    required bool enabled,
  }) {
    final theme = Theme.of(context);
    final today = dateOnly(ref.read(wallClockProvider)());
    String nameOf(String memberId) =>
        snapshot == null ? '…' : memberName(snapshot, memberId);
    // Who never put anything in has no part to show.
    final parts = [
      for (final one in bank.byMember)
        if (one.cents != 0) one,
    ];
    final put = parts.fold(
      0,
      (sum, one) => one.cents > 0 ? sum + one.cents : sum,
    );
    void open(Widget sheet) => unawaited(_sheet(sheet));
    return [
      _Hero(
        bank: bank,
        history: ref.watch(
          historyControllerProvider.select(
            (state) => state.chart(HistoryKind.piggyBank, bank.id),
          ),
        ),
        onPutAside: enabled ? () => open(PutAsideSheet(bank: bank)) : null,
        // Nothing to take out of what was never put in.
        onTakeOut:
            enabled && snapshot != null && bank.centsOf(snapshot.memberId) > 0
            ? () => open(PutAsideSheet(bank: bank, takeOut: true))
            : null,
        onLink: enabled ? () => open(LinkSavingSheet(bank: bank)) : null,
        onRestore: enabled ? () => unawaited(_archive(bank)) : null,
      ),
      if (parts.length > 1)
        _Section(
          title: byMemberTitle,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.cardPadding),
              child: Column(
                spacing: AppSpacing.sm,
                children: [
                  for (final (:memberId, :cents) in parts)
                    MergeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          Row(
                            spacing: AppSpacing.sm,
                            children: [
                              Expanded(
                                child: Text(
                                  nameOf(memberId),
                                  style: theme.textTheme.bodyLarge,
                                ),
                              ),
                              Text(
                                Money(cents).format(),
                                style: theme.textTheme.bodyLarge?.listAmount,
                              ),
                            ],
                          ),
                          SavingsBar(part: cents, whole: put),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      _Section(
        title: historyTitle,
        child: bank.entries.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Text(noEntriesText, style: theme.textTheme.bodyMedium),
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.card),
                child: Column(
                  spacing: 2,
                  children: [
                    for (final entry in bank.entries)
                      PiggyBankRow(
                        title: nameOf(entry.memberId),
                        subtitle: entryText(entry, today, snapshot: snapshot),
                        cents: entry.cents,
                        onTap: _onEntry(bank, entry, enabled),
                      ),
                  ],
                ),
              ),
      ),
    ];
  }
}

/// How much there is, the bar towards the target and the actions.
class _Hero extends StatelessWidget {
  const new({
    required this.bank,
    required this.history,
    required this.onPutAside,
    required this.onTakeOut,
    required this.onLink,
    required this.onRestore,
  });

  final PiggyBank bank;

  /// Null without a chart.
  final HistoryLine? history;

  /// Null offline and while saving.
  final VoidCallback? onPutAside;
  final VoidCallback? onTakeOut;
  final VoidCallback? onLink;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final target = bank.targetCents;
    final styles = context.buttonStyles;
    final tonal = styles.compact.merge(styles.tonal);
    final putAside = FilledButton(
      style: styles.compact,
      onPressed: onPutAside,
      child: const Text(putAsideLabel),
    );
    final takeOut = FilledButton.tonal(
      style: tonal,
      onPressed: onTakeOut,
      child: const Text(takeOutLabel),
    );
    // Side by side, with a large text, the words would break.
    final large =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Text.rich(
              TextSpan(
                text: shortAmount(bank.totalCents),
                children: [
                  TextSpan(
                    text: target == null
                        ? ' accantonati'
                        : ' di ${shortAmount(target)}',
                    style: theme.textTheme.bodyMedium?.amount.copyWith(
                      color: variant,
                    ),
                  ),
                ],
              ),
              style: theme.textTheme.headlineMedium?.amount,
            ),
            if (target != null)
              SavingsBar(part: bank.totalCents, whole: target),
            const SizedBox.shrink(),
            if (history case final history?) ...[
              HistoryChart(history),
              const SizedBox.shrink(),
            ],
            if (bank.archived) ...[
              Text(
                archivedPiggyBankText,
                style: theme.textTheme.bodySmall?.copyWith(color: variant),
              ),
              FilledButton.tonal(
                style: tonal,
                onPressed: onRestore,
                child: const Text(restorePiggyBankLabel),
              ),
            ] else ...[
              if (large) ...[
                putAside,
                takeOut,
              ] else
                Row(
                  spacing: AppSpacing.xs,
                  children: [
                    Expanded(child: putAside),
                    Expanded(child: takeOut),
                  ],
                ),
              FilledButton.tonalIcon(
                style: tonal,
                onPressed: onLink,
                icon: const Icon(Symbols.link_rounded),
                label: const Text(linkMovementLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const new({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
