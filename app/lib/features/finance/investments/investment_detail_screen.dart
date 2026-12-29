import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/investments/investment_form_screen.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/movement_link.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart';
import 'package:homemade/features/finance/investments/plan_sheet.dart';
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
const planOperationTitle = 'Versamento PAC';
const automaticText = 'Automatico';
const linkedText = 'Collegato';
const editPlanLabel = 'Modifica';
const enterPaymentLabel = 'Inserisci a mano';
const skipPaymentLabel = 'Salta';
const skippedPaymentSnack = 'Versamento saltato';
const undoLabel = 'Annulla';
const accountByHandText = 'Il conto non è collegato alla banca';

const autoPriceTitle = 'Prezzo automatico';
const autoPriceOffText = 'Dal sito della società, una volta al giorno';
const autoPriceSearchingText = 'Cerco il fondo sul sito…';
const autoPriceStartedSnack = 'Prezzo automatico attivo';
const autoPriceStoppedSnack = 'Prezzo automatico spento';
const autoPriceReadSnack = 'Prezzo letto';
const retryAutoPriceLabel = 'Riprova';
const priceNotUsedText = "Lontano più del 10% dall'ultimo: non lo uso ancora.";
const refusePriceLabel = 'Scarta';
const confirmPriceLabel = 'Conferma';
const confirmedPriceSnack = 'Prezzo confermato';
const refusedPriceSnack = 'Prezzo scartato';

/// "Letto il 12 feb".
String autoPriceReadText(DateTime day) => 'Letto il ${dayMonth(day)}';

/// "Nuovo prezzo 9,40 € del 12 feb".
String waitingPriceTitle(MicroNumber price, DateTime date) =>
    'Nuovo prezzo ${price.asPrice} ${ofDay(date)}';

/// "Versamento del 10 lug non trovato"; without a movement to wait for,
/// only the payment.
String paymentTitle(PlanPayment payment) => [
  'Versamento ${ofDay(payment.dueDate)}',
  if (payment.status == PaymentStatus.missing) 'non trovato',
].join(' ');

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

  /// The server is looking for the fund.
  bool _searching = false;

  /// Why the automatic price was not turned on: it stays on the page.
  String? _autoFailure;

  /// The last reading when it failed: after a newer one it is over.
  DateTime? _failedAfter;

  InvestmentsController get _controller =>
      ref.read(investmentsControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider does not change while building.
    unawaited(Future.microtask(() => _controller.refresh()));
    // The names of the accounts and the movements come from the cache.
    if (ref.read(financeControllerProvider).snapshot == null) {
      unawaited(
        Future.microtask(ref.read(financeControllerProvider.notifier).refresh),
      );
    }
  }

  Future<void> _readHistory() => ref
      .read(historyControllerProvider.notifier)
      .refresh(HistoryKind.investment, widget.investmentId);

  void _snack(String text, {VoidCallback? onUndo}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          persist: false,
          action: onUndo == null
              ? null
              : SnackBarAction(label: undoLabel, onPressed: onUndo),
        ),
      );
  }

  Future<void> _sheet(Widget sheet) async {
    final saved = await showDetailSheet<bool>(context, (_) => sheet);
    if (saved ?? false) _snack(savedInvestmentSnack);
  }

  /// "Collega" or "Scegli" of the movements proposed for [operation].
  Future<void> _link(
    InvestmentOperation operation,
    List<MovementCandidate> candidates,
  ) async {
    final movement = await _oneOf(
      operation.kind,
      operation.amountCents,
      candidates,
    );
    if (movement == null || !mounted) return;
    await _run(() => linkOperation(ref, operation, movement), linkedSnack);
  }

  /// The only one of [candidates], or the one chosen.
  Future<MovementCandidate?> _oneOf(
    OperationKind kind,
    int cents,
    List<MovementCandidate> candidates,
  ) async => candidates.length == 1
      ? candidates.single
      : (await showMovementPicker(
          context,
          kind: kind,
          cents: cents,
          candidates: candidates,
        ))?.movement;

  /// "Collega" of a payment of the plan: the purchase, already filled in.
  Future<void> _linkPayment(Investment investment, PlanPayment payment) async {
    final movement = await _oneOf(
      OperationKind.buy,
      payment.amountCents,
      payment.candidates,
    );
    if (movement == null || !mounted) return;
    await _sheet(
      OperationSheet(
        investment: investment,
        kind: OperationKind.buy,
        payment: payment,
        movement: movement,
      ),
    );
  }

  /// "Salta": its "Annulla" works also after H7 is closed.
  Future<void> _skip(PlanPayment payment) {
    final controller = _controller;
    final messenger = ScaffoldMessenger.of(context);
    Future<SaveOutcome> send({required bool skipped}) => controller.save(
      (repository) => repository.skipPayment(
        planId: payment.planId,
        dueDate: payment.dueDate,
        skipped: skipped,
      ),
    );
    Future<void> undo() async {
      final outcome = await send(skipped: false);
      if (outcome.saved || !messenger.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(investmentRefusal(outcome)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    return _run(
      () => send(skipped: true),
      skippedPaymentSnack,
      onUndo: () => unawaited(undo()),
    );
  }

  /// Runs a [change] of the page, then says [done] or why it was not saved.
  Future<void> _run(
    Future<SaveOutcome?> Function() change,
    String? done, {
    VoidCallback? onUndo,
  }) async {
    setState(() => _saving = true);
    final outcome = await change();
    if (!mounted) return;
    setState(() => _saving = false);
    if (outcome == null) return;
    final text = outcome.saved ? done : investmentRefusal(outcome);
    if (text != null) _snack(text, onUndo: outcome.saved ? onUndo : null);
  }

  /// Turns on the automatic price, or with [again] reads it now.
  Future<void> _startAutoPrice(Investment investment, {bool again = false}) =>
      _run(() async {
        setState(() {
          _searching = true;
          _autoFailure = null;
        });
        final outcome = await _controller.save(
          (repository) => repository.startAutoPrice(investment.id),
        );
        // Without an answer the server may still have done it.
        if (outcome.failure != null) await _controller.refresh();
        if (!mounted) return null;
        setState(() {
          _searching = false;
          if (!outcome.saved) {
            _autoFailure = investmentRefusal(outcome);
            _failedAfter = investment.autoCheckedAt;
          }
        });
        return outcome.saved ? outcome : null;
      }, again ? autoPriceReadSnack : autoPriceStartedSnack);

  Future<void> _stopAutoPrice(Investment investment) {
    _autoFailure = null;
    return _run(
      () => _controller.save(
        (repository) => repository.stopAutoPrice(investment.id),
      ),
      autoPriceStoppedSnack,
    );
  }

  Future<void> _resolvePrice(
    Investment investment,
    DateTime date, {
    required bool accepted,
  }) => _run(
    () => _controller.save(
      (repository) => repository.resolveAutoPrice(
        id: investment.id,
        date: date,
        accepted: accepted,
      ),
    ),
    accepted ? confirmedPriceSnack : refusedPriceSnack,
  );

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
    ref.listen(investmentsControllerProvider.select((state) => state.data), (
      _,
      data,
    ) {
      if (data != null) unawaited(_readHistory());
    });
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
                if (data?.planOf(investment.id) == null && !investment.archived)
                  PopupMenuItem(
                    enabled: enabled,
                    value: () =>
                        unawaited(_sheet(PlanSheet(investment: investment))),
                    child: const Text(addPlanLabel),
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
    final plan = data.planOf(investment.id);
    final payments = data.paymentsOf(investment.id);
    final finance = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final history = ref.watch(
      historyControllerProvider.select(
        (state) => state.chart(HistoryKind.investment, investment.id),
      ),
    );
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
      if (history != null) HistoryChart(history),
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
      if (plan != null || payments.isNotEmpty)
        EntryGroup(
          children: [
            if (plan != null)
              _Row(
                icon: Symbols.event_repeat_rounded,
                title: planText(plan),
                subtitle: nextPaymentText(plan),
                actionLabel: editPlanLabel,
                onAction: enabled
                    ? () => open(PlanSheet(investment: investment, plan: plan))
                    : null,
              ),
            for (final payment in payments)
              _paymentRow(investment, payment, finance, enabled: enabled),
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
          ..._autoPriceRows(investment, enabled: enabled),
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
            for (final operation in operations) ...[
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
                onComplete: enabled
                    ? () => open(
                        OperationSheet(
                          investment: investment,
                          kind: operation.kind,
                          operation: operation,
                          completing: true,
                        ),
                      )
                    : null,
              ),
              if (data.open[operation.id]?.candidates case final candidates?
                  when candidates.isNotEmpty)
                EntryGroup(
                  children: [
                    _ProposalRow(
                      title: _candidatesTitle(operation.kind, candidates),
                      text: movementText(
                        finance,
                        operation.kind,
                        operation.amountCents,
                        _onlyTransaction(candidates),
                      ),
                      refuseLabel: refuseLabel,
                      onRefuse: enabled
                          ? () => unawaited(
                              _run(
                                () => unlinkOperation(context, ref, operation),
                                null,
                              ),
                            )
                          : null,
                      acceptLabel: candidates.length == 1
                          ? linkLabel
                          : chooseLabel,
                      onAccept: enabled
                          ? () => unawaited(_link(operation, candidates))
                          : null,
                    ),
                  ],
                ),
            ],
          ],
        ),
      Text(beforeTaxText, style: variant),
    ];
  }

  /// The automatic price: its switch, why it was not read, and the price
  /// that waits for the owner. Nothing for who cannot use it.
  List<Widget> _autoPriceRows(Investment investment, {required bool enabled}) {
    final on = investment.autoPrice;
    if (investment.archived || !on && !investment.autoAvailable) {
      return const [];
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final checkedAt = investment.autoCheckedAt;
    final failure = _searching
        ? null
        : (checkedAt == _failedAfter ? _autoFailure : null) ??
              investment.autoError?.label;
    return [
      if (investment.waitingPrice case final price?)
        if (investment.waitingDate case final date?)
          _ProposalRow(
            title: waitingPriceTitle(price, date),
            text: priceNotUsedText,
            refuseLabel: refusePriceLabel,
            onRefuse: enabled
                ? () => unawaited(
                    _resolvePrice(investment, date, accepted: false),
                  )
                : null,
            acceptLabel: confirmPriceLabel,
            onAccept: enabled
                ? () =>
                      unawaited(_resolvePrice(investment, date, accepted: true))
                : null,
          ),
      Material(
        color: scheme.surfaceContainerHigh,
        child: SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          title: Text(autoPriceTitle, style: theme.textTheme.bodyLarge),
          subtitle: Text(
            _searching
                ? autoPriceSearchingText
                : on && checkedAt != null
                ? autoPriceReadText(checkedAt)
                : autoPriceOffText,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          value: on || _searching,
          onChanged: enabled
              ? (value) => unawaited(
                  value
                      ? _startAutoPrice(investment)
                      : _stopAutoPrice(investment),
                )
              : null,
        ),
      ),
      if (failure != null)
        _AutoPriceFailure(
          failure,
          onRetry: enabled
              ? () => unawaited(_startAutoPrice(investment, again: on))
              : null,
        ),
    ];
  }

  static String _candidatesTitle(
    OperationKind kind,
    List<MovementCandidate> candidates,
  ) => candidates.length == 1
      ? movementTitle(kind, candidates.single.date)
      : candidatesText(candidates.length);

  static String? _onlyTransaction(List<MovementCandidate> candidates) =>
      candidates.length == 1 ? candidates.single.transactionId : null;

  /// A payment of the plan that waits: link one of its movements, enter it
  /// by hand, or skip it.
  Widget _paymentRow(
    Investment investment,
    PlanPayment payment,
    FinanceSnapshot? finance, {
    required bool enabled,
  }) {
    final candidates = payment.candidates;
    final proposed = payment.status == PaymentStatus.proposed;
    return _ProposalRow(
      title: paymentTitle(payment),
      text: switch (payment.status) {
        PaymentStatus.proposed => [
          _candidatesTitle(OperationKind.buy, candidates),
          movementText(
            finance,
            OperationKind.buy,
            payment.amountCents,
            _onlyTransaction(candidates),
          ),
        ].join(' · '),
        PaymentStatus.manual => accountByHandText,
        PaymentStatus.missing => Money(payment.amountCents).format(),
      },
      refuseLabel: skipPaymentLabel,
      onRefuse: enabled ? () => unawaited(_skip(payment)) : null,
      acceptLabel: !proposed
          ? enterPaymentLabel
          : candidates.length == 1
          ? linkLabel
          : chooseLabel,
      onAccept: !enabled
          ? null
          : proposed
          ? () => unawaited(_linkPayment(investment, payment))
          : () => unawaited(
              _sheet(
                OperationSheet(
                  investment: investment,
                  kind: OperationKind.buy,
                  payment: payment,
                ),
              ),
            ),
    );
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

/// Something the app found and the owner decides: what it is, and two
/// answers under it.
class _ProposalRow extends StatelessWidget {
  const new({
    required this.title,
    required this.text,
    required this.refuseLabel,
    required this.onRefuse,
    required this.acceptLabel,
    required this.onAccept,
  });

  final String title;
  final String text;
  final String refuseLabel;
  final VoidCallback? onRefuse;
  final String acceptLabel;
  final VoidCallback? onAccept;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.xxs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.bodyLarge),
            Text(
              text,
              style: theme.textTheme.bodySmall?.amount.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                children: [
                  TextButton(onPressed: onRefuse, child: Text(refuseLabel)),
                  TextButton(onPressed: onAccept, child: Text(acceptLabel)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why the automatic price was not read, with "Riprova".
class _AutoPriceFailure extends StatelessWidget {
  const new(this.text, {required this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = context.appColors.avviso;
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xxs,
        ),
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            Icon(Symbols.error_rounded, size: AppSizes.iconSmall, color: color),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              child: const Text(retryAutoPriceLabel),
            ),
          ],
        ),
      ),
    );
  }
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
    this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final String? second;

  /// The subtitle in `avviso`, with the clock: an old price.
  final bool warning;
  final IconData? icon;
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
              if (icon case final icon?)
                Icon(icon, size: 22, color: scheme.primary),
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
    required this.onComplete,
  });

  final InvestmentOperation operation;
  final DateTime today;
  final VoidCallback? onTap;

  /// "Completa" of a purchase without its shares.
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = operation.date;
    final variant = theme.colorScheme.onSurfaceVariant;
    final icon = switch (operation.kind) {
      OperationKind.opening => Symbols.flag_rounded,
      OperationKind.buy when operation.planId != null =>
        Symbols.event_repeat_rounded,
      OperationKind.buy => Symbols.add_rounded,
      OperationKind.sell => Symbols.remove_rounded,
      OperationKind.income => Symbols.payments_rounded,
    };
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final complete = TextButton(
      onPressed: onComplete,
      child: const Text(completeLabel),
    );
    final title = operation.planId == null
        ? operationTitle(operation.kind)
        : planOperationTitle;
    final amountText = Money(operation.amountCents).format();
    final amount = Text(
      amountText,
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
                      operation.missingShares && !large
                          ? '$title · $amountText'
                          : title,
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
                        if (operation.automatic)
                          automaticText
                        else if (operation.lineId != null)
                          linkedText,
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
                    if (large && operation.missingShares) complete,
                  ],
                ),
              ),
              // With "Completa" the amount is in the title.
              if (!large)
                if (operation.missingShares) complete else amount,
            ],
          ),
        ),
      ),
    );
  }
}
