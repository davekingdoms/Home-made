import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/investments/investment_form_screen.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart';
import 'package:homemade/features/finance/investments/price_history_sheet.dart';
import 'package:homemade/features/finance/investments/prices_sheet.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of H7 (`docs/spec/investimenti.md`).
const investmentMissingText = 'Investimento non disponibile';
const readInvestmentsFailedText = 'Non riesco a leggere gli investimenti';
const retryInvestmentsLabel = 'Riprova';
const sincePurchaseTitle = "Dall'acquisto";
const sinceYearStartTitle = "Dall'inizio dell'anno";
const missingYearPriceText = 'Manca il prezzo del 31 dic';
const addPriceLabel = 'Aggiungi';
const updatePriceLabel = 'Aggiorna';
const noPriceTitle = 'Nessun prezzo';
const averageCostTitle = 'Prezzo medio di carico';
const operationsTitle = 'Operazioni';
const noOperationsText = 'Nessuna operazione';
const beforeTaxText = 'Guadagni al lordo delle tasse.';
const missingSharesText = 'Quote da inserire';
const completeLabel = 'Completa';
const addIncomeLabel = 'Aggiungi una cedola';
const editInvestmentLabel = 'Modifica';
const archiveInvestmentLabel = 'Archivia';
const restoreInvestmentLabel = 'Ripristina';
const archivedInvestmentText = 'Archiviato';
const archivedInvestmentSnack = 'Investimento archiviato';
const restoredInvestmentSnack = 'Investimento ripristinato';
const soldOutText =
    'Non hai più quote. Puoi archiviarlo: resta tra gli investimenti '
    'archiviati, con le sue operazioni.';
const savedInvestmentSnack = 'Salvato';

/// Dettaglio investimento (H7): value, weight and gains, last price, shares
/// and cost, "Acquisto" and "Vendita", the operations. The changes need the
/// network.
class InvestmentDetailScreen extends ConsumerStatefulWidget {
  const new({required this.investmentId, super.key});

  final String investmentId;

  @override
  ConsumerState<InvestmentDetailScreen> createState() =>
      _InvestmentDetailScreenState();
}

class _InvestmentDetailScreenState
    extends ConsumerState<InvestmentDetailScreen> {
  bool _saving = false;

  InvestmentsController get _controller =>
      ref.read(investmentsControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider does not change while building.
    unawaited(Future.microtask(() => _controller.refresh()));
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
    if (saved ?? false) _snack(savedInvestmentSnack);
  }

  Future<void> _archive(Investment investment, {required bool archived}) async {
    setState(() => _saving = true);
    final outcome = await _controller.save(
      (repository) => repository.updateInvestment(
        id: investment.id,
        version: investment.version,
        name: investment.name,
        isin: investment.isin,
        assetClass: investment.assetClass,
        archived: archived,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    _snack(
      !outcome.saved
          ? investmentRefusal(outcome)
          : archived
          ? archivedInvestmentSnack
          : restoredInvestmentSnack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(investmentsControllerProvider);
    final data = state.data;
    final investment = data?.investment(widget.investmentId);
    final enabled = !state.offline && !_saving;
    return Scaffold(
      appBar: AppBar(
        // The names of the funds are long: smaller than the other titles.
        title: Text(
          investment?.name ?? investmentsTitle,
          style: Theme.of(context).textTheme.titleMedium,
          maxLines: 2,
        ),
        actions: [
          if (state.offline && investment != null)
            const FinanceStatusChip('Offline'),
          if (investment != null)
            PopupMenuButton<VoidCallback>(
              // Offline the history can still be read.
              enabled: !_saving,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: enabled,
                  value: () => unawaited(
                    _sheet(
                      OperationSheet(
                        investment: investment,
                        kind: OperationKind.income,
                      ),
                    ),
                  ),
                  child: const Text(addIncomeLabel),
                ),
                PopupMenuItem(
                  enabled: enabled,
                  value: () => unawaited(
                    _sheet(InvestmentEditSheet(investment: investment)),
                  ),
                  child: const Text(editInvestmentLabel),
                ),
                PopupMenuItem(
                  value: () => unawaited(
                    _sheet(PriceHistorySheet(investmentId: investment.id)),
                  ),
                  child: const Text(priceHistoryTitle),
                ),
                PopupMenuItem(
                  enabled: enabled,
                  value: () => unawaited(
                    _archive(investment, archived: !investment.archived),
                  ),
                  child: Text(
                    investment.archived
                        ? restoreInvestmentLabel
                        : archiveInvestmentLabel,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _controller.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            ContentColumn(
              child: investment == null || data == null
                  ? _Missing(
                      loading: data == null && !state.failed,
                      failed: state.failed,
                      onRetry: () => unawaited(_controller.refresh()),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.md,
                      children: _content(investment, data, enabled: enabled),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    Investment investment,
    InvestmentsData data, {
    required bool enabled,
  }) {
    final theme = Theme.of(context);
    final variant = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final today = dateOnly(ref.read(wallClockProvider)());
    final operations = data.operationsOf(investment.id);
    final yearStart = data.yearStartPrice(investment.id, today);
    final date = investment.priceDate;
    final soldOut =
        investment.shares == 0 &&
        investment.pendingCents == 0 &&
        operations.isNotEmpty;
    final weight = switch (investment.weightBp) {
      final weight? => formatBasisPoints(weight),
      null => noBalance,
    };
    final pending = Money(investment.pendingCents).format();
    final sharesCost = Money(investment.costCents - investment.pendingCents);
    final priceDay = switch (date) {
      null => null,
      final date when date.year == today.year => dayMonth(date),
      final date => dayMonthYear(date),
    };
    final origin = investment.priceByHand ? 'inserito a mano' : 'automatico';
    void open(Widget sheet) => unawaited(_sheet(sheet));

    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xxs,
        children: [
          Text(
            [
              investment.assetClass.label,
              ?investment.isin,
              if (investment.archived) archivedInvestmentText,
            ].join(' · '),
            style: variant,
          ),
          Text(
            Money(investment.valueCents).format(),
            style: theme.textTheme.displaySmall?.amount,
          ),
          Text(
            [
              if (!investment.archived) '$weight del patrimonio',
              if (investment.pendingCents > 0) '$pending in attesa delle quote',
            ].join(' · '),
            style: variant,
          ),
        ],
      ),
      EntryGroup(
        children: [
          _Row(
            title: sincePurchaseTitle,
            value: signedAmount(investment.gainCents),
            second: _percent(investment.gainBp),
          ),
          if (investment.yearGainCents case final gain?)
            _Row(
              title: sinceYearStartTitle,
              subtitle: yearStart == null
                  ? null
                  : 'Prezzo del ${dayMonth(yearStart.date)} '
                        '${yearStart.price.asPrice}',
              value: signedAmount(gain),
              second: _percent(investment.yearGainBp),
            )
          else
            _Row(
              title: sinceYearStartTitle,
              subtitle: missingYearPriceText,
              actionLabel: addPriceLabel,
              onAction: enabled
                  ? () => open(
                      PricesSheet(
                        investments: [investment],
                        date: DateTime(today.year - 1, 12, 31),
                      ),
                    )
                  : null,
            ),
        ],
      ),
      EntryGroup(
        children: [
          _Row(
            title: investment.price == null
                ? noPriceTitle
                : 'Ultimo prezzo ${investment.price!.asPrice}',
            subtitle: priceDay == null ? null : '$priceDay · $origin',
            warning:
                date != null &&
                investment.shares > 0 &&
                isStalePrice(date, today),
            actionLabel: updatePriceLabel,
            onAction: enabled
                ? () => open(PricesSheet(investments: [investment]))
                : null,
          ),
          _Row(
            title: sharesLabel,
            value: MicroNumber(investment.shares).asShares,
          ),
          _Row(
            title: averageCostTitle,
            subtitle: 'Costo totale ${sharesCost.format()}',
            value: investment.averagePrice?.asAveragePrice ?? noBalance,
          ),
          if (investment.realizedCents != 0)
            _Row(
              title: realizedLabel,
              value: signedAmount(investment.realizedCents),
            ),
        ],
      ),
      if (soldOut && !investment.archived) ...[
        const InvestmentNote(soldOutText),
        FilledButton.tonal(
          style: context.buttonStyles.tonal,
          onPressed: enabled
              ? () => unawaited(_archive(investment, archived: true))
              : null,
          child: const Text(archiveInvestmentLabel),
        ),
      ],
      FieldPair(
        FilledButton.icon(
          onPressed: enabled
              ? () => open(
                  OperationSheet(
                    investment: investment,
                    kind: OperationKind.buy,
                  ),
                )
              : null,
          icon: const Icon(Symbols.add_rounded),
          label: const Text(buyTitle),
        ),
        FilledButton.tonalIcon(
          style: context.buttonStyles.tonal,
          onPressed: enabled && investment.shares > 0
              ? () => open(
                  OperationSheet(
                    investment: investment,
                    kind: OperationKind.sell,
                  ),
                )
              : null,
          icon: const Icon(Symbols.remove_rounded),
          label: const Text(sellTitle),
        ),
      ),
      if (!enabled && !_saving)
        const Text(investmentNeedsConnection, textAlign: TextAlign.center),
      Semantics(
        header: true,
        child: Text(
          operationsTitle,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      if (operations.isEmpty)
        Text(noOperationsText, style: variant)
      else
        Column(
          children: [
            for (final operation in operations)
              _OperationRow(
                operation: operation,
                today: today,
                onTap: enabled
                    ? () => open(
                        OperationSheet(
                          investment: investment,
                          kind: operation.kind,
                          operation: operation,
                        ),
                      )
                    : null,
              ),
          ],
        ),
      Text(beforeTaxText, style: variant),
    ];
  }

  String? _percent(int? basisPoints) =>
      basisPoints == null ? null : formatBasisPoints(basisPoints, sign: true);
}

/// Loading, a failed read, or an investment that is not there.
class _Missing extends StatelessWidget {
  const new({
    required this.loading,
    required this.failed,
    required this.onRetry,
  });

  final bool loading;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator())
      : Column(
          spacing: AppSpacing.md,
          children: [
            Text(failed ? readInvestmentsFailedText : investmentMissingText),
            if (failed)
              FilledButton(
                onPressed: onRetry,
                child: const Text(retryInvestmentsLabel),
              ),
          ],
        );
}

/// A row of the groups of H7: a title, a line under it, and on the right
/// one or two values, or an action.
class _Row extends StatelessWidget {
  const new({
    required this.title,
    this.subtitle,
    this.value,
    this.second,
    this.warning = false,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final String? second;

  /// The subtitle in `avviso`, with the clock: an old price.
  final bool warning;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = warning ? context.appColors.avviso : scheme.onSurfaceVariant;
    final strong = theme.textTheme.bodyLarge?.listAmount;
    return ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 6,
          ),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.bodyLarge?.amount),
                    if (subtitle case final subtitle?)
                      Row(
                        spacing: AppSpacing.xxs,
                        children: [
                          if (warning)
                            Icon(
                              Symbols.schedule_rounded,
                              size: 14,
                              color: color,
                            ),
                          Flexible(
                            child: Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.amount.copyWith(
                                color: color,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              if (actionLabel case final label?)
                TextButton(onPressed: onAction, child: Text(label))
              else
                Flexible(
                  flex: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (value case final value?) Text(value, style: strong),
                      if (second case final second?)
                        Text(second, style: strong),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OperationRow extends StatelessWidget {
  const new({
    required this.operation,
    required this.today,
    required this.onTap,
  });

  final InvestmentOperation operation;
  final DateTime today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = operation.date;
    final variant = theme.colorScheme.onSurfaceVariant;
    final icon = switch (operation.kind) {
      OperationKind.opening => Symbols.flag_rounded,
      OperationKind.buy => Symbols.add_rounded,
      OperationKind.sell => Symbols.remove_rounded,
      OperationKind.income => Symbols.payments_rounded,
    };
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final amount = Text(
      Money(operation.amountCents).format(),
      style: theme.textTheme.bodyLarge?.listAmount,
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.textField),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSizes.listRowMinHeight,
          ),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              RoundIcon(icon),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      operationTitle(operation.kind),
                      style: theme.textTheme.bodyLarge,
                    ),
                    Text(
                      [
                        if (date.year == today.year)
                          dayMonth(date)
                        else
                          dayMonthYear(date),
                        if (operation.shares case final shares?)
                          '${shares.asShares} quote',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.amount.copyWith(
                        color: variant,
                      ),
                    ),
                    if (operation.missingShares)
                      AccountLabel(
                        icon: Symbols.schedule_rounded,
                        text: missingSharesText,
                        color: context.appColors.avviso,
                      ),
                    if (large) amount,
                  ],
                ),
              ),
              if (!large) amount,
              if (operation.missingShares && !large)
                TextButton(onPressed: onTap, child: const Text(completeLabel)),
            ],
          ),
        ),
      ),
    );
  }
}
