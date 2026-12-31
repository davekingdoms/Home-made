import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/design/share_list.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart'
    show setRecurringWithUndo;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/advance_sheet.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_links.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/detail/repayment_step.dart'
    show debtRefusal;
import 'package:homemade/features/finance/detail/settle_sheet.dart';
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/detail/tag_sheet.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/investments/investment_choice_sheet.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart'
    show savedInvestmentSnack;
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/movement_link.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart'
    show deleteLabel, deletedSnack, enteredByText, mergedFromText, mergedLabel;
import 'package:homemade/features/finance/manual_entry/queued_movement_view.dart';
import 'package:homemade/features/finance/savings/link_saving_sheets.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/features/finance/summary/settlement_expense.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart'
    show personPath;
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// How long a snackbar with "Annulla" stays, and holds its operation.
const _noticeTime = Duration(seconds: 10);

/// How long "Aggiornata altrove" stays.
const _updatedTime = Duration(seconds: 4);

/// Height of the bar of "Classifica" on the phone: a snackbar goes above
/// it.
const _classifyBarHeight = 96.0;

/// The rows of "Da classificare" with the filters of its view, as D1 shows
/// them: the counter and the next one of E1 (E1.5).
List<TransactionItem> inboxList(
  FinanceState finance,
  TransactionsViewState views,
) {
  final snapshot = finance.snapshot;
  if (snapshot == null) return const [];
  return filterItems(
    inboxItems(snapshot, marks: lineMarks(finance.ops)),
    views.filters[TransactionsView.inbox]!,
  );
}

/// Transaction detail (E1, `docs/spec/dettaglio.md`): the movement and its
/// lines, to classify or to correct. [fromInbox] when it opened from "Da
/// classificare": the counter, and the next one after "Classifica". On an
/// expanded window it sits in the pane of the double pane, without the bar.
class TransactionDetailScreen extends ConsumerStatefulWidget {
  const new({required this.transactionId, this.fromInbox = false, super.key});

  final String transactionId;
  final bool fromInbox;

  @override
  ConsumerState<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState
    extends ConsumerState<TransactionDetailScreen> {
  /// The choices not saved yet: of the lines to classify, until
  /// "Classifica", and of a refused operation being corrected.
  final _drafts = <String, LineState>{};

  /// The refused operations being corrected: their banner goes.
  final _correcting = <String>{};

  bool _descriptionOpen = false;
  bool _updatedElsewhere = false;
  Timer? _updatedTimer;

  /// The versions of the lines shown, and the ones the own operations
  /// brought: a change of another version is "Aggiornata altrove".
  Map<String, int>? _versions;
  final _ownVersions = <String>{};

  StreamSubscription<QueueEvent>? _events;
  bool _seen = false;

  /// The investments were read for this movement; one of its links, its name
  /// or its time was changed here: its new version is not "Aggiornata
  /// altrove".
  bool _investmentsRead = false;
  bool _piggyBanksRead = false;
  bool _changedHere = false;
  bool _owner = true;
  bool _leaving = false;

  FinanceController get _controller =>
      ref.read(financeControllerProvider.notifier);

  /// Without the network the direct actions are off (E1.12).
  bool get _offline {
    final finance = ref.read(financeControllerProvider);
    return !finance.reachable || finance.freshness == FinanceFreshness.offline;
  }

  /// The menu ⋮ of [detail]; null without items (who is only involved).
  Widget? _menu(
    TransactionDetail? detail,
    FinanceSnapshot? snapshot, {
    required bool offline,
  }) {
    if (detail == null || snapshot == null) return null;
    // A new movement still on the device has its actions in the view.
    if (isQueued(snapshot, widget.transactionId)) return null;
    final items = detailMenuItems(
      detail,
      snapshot,
      offline: offline,
      recurring: _recurring(detail, snapshot),
    );
    if (items.isEmpty) return null;
    return DetailMenu(
      items: items,
      onSelected: (action) => unawaited(_run(action, detail, snapshot)),
    );
  }

  /// Whether the shop of [detail] is recurring, as the Analysis last read it;
  /// null when it was never read.
  bool? _recurring(TransactionDetail detail, FinanceSnapshot snapshot) {
    final shop = recurringCounterparty(detail, snapshot.memberId);
    return shop == null
        ? null
        : ref.read(analysisControllerProvider).overview?.isRecurring(shop);
  }

  Future<void> _run(
    DetailAction action,
    TransactionDetail detail,
    FinanceSnapshot snapshot,
  ) async {
    switch (action) {
      case DetailAction.split:
        await splitFirstLine(context, ref, detail, snapshot, _snack);
      case DetailAction.date:
        await changeDate(
          context,
          ref,
          detail,
          snapshot,
          ref.read(wallClockProvider)(),
          _snack,
        );
      case DetailAction.time:
        await _own(() => changeTime(context, ref, detail, _snack));
      case DetailAction.cancelTransfer:
        final transfer = detailTransfer(detail, snapshot);
        if (transfer == null) return;
        await cancelTransfer(context, ref, detail, transfer, _snack);
      case DetailAction.cancelSettlement:
        final settlement = detailSettlement(detail, snapshot);
        if (settlement == null) return;
        await cancelSettlement(context, ref, detail, settlement, _snack);
      case DetailAction.cancelRefund:
        await cancelRefund(context, ref, detail, _snack);
      case DetailAction.cancelRepayment:
        await cancelRepayment(context, ref, detail, _snack);
      case DetailAction.cancelPersonSettlement:
        final settlement = detail.lines
            .map((line) => line.personSettlement)
            .nonNulls
            .firstOrNull;
        if (settlement == null) return;
        await cancelPersonSettlement(context, ref, settlement.id, _snack);
      case DetailAction.unlinkInvestment:
        await _unlinkInvestment(detail);
      case DetailAction.separate:
        await separateMerged(context, ref, detail, snapshot, _snack);
      case DetailAction.moveToCash:
        await moveToCash(ref, detail, (text, {onUndo}) {
          if (mounted) _snack(text, onUndo: onUndo);
        });
      case DetailAction.recurring:
        final shop = recurringCounterparty(detail, snapshot.memberId);
        if (shop == null) return;
        await setRecurringWithUndo(
          ref.read(analysisControllerProvider.notifier),
          ScaffoldMessenger.of(context),
          shop,
          recurring: !(_recurring(detail, snapshot) ?? false),
        );
      case DetailAction.delete:
        // Once deleted E1 leaves on its own, with "Movimento eliminato".
        await deleteManualMovement(context, ref, detail, (text) {
          if (text != deletedSnack && mounted) _snack(text);
        });
    }
  }

  /// Runs [change] of the name or of the time: the new version of the lines
  /// that it brings is the own one.
  Future<void> _own(Future<bool> Function() change) async {
    _changedHere = true;
    final changed = await change();
    if (!changed) _changedHere = false;
  }

  Future<void> _rename(TransactionDetail detail, FinanceSnapshot snapshot) =>
      _own(
        () => renameMovement(
          context,
          ref,
          detail,
          original: originalTitle(detail.lines.first.line, snapshot),
          snack: _snack,
        ),
      );

  @override
  void initState() {
    super.initState();
    _events = _controller.events.listen(_onEvent);
    // The menu says whether the shop is recurring. Not while the tree
    // builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(analysisControllerProvider.notifier).ensureOverview());
    });
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    _updatedTimer?.cancel();
    super.dispose();
  }

  bool _mine(String lineId) {
    final snapshot = ref.read(financeControllerProvider).snapshot;
    return snapshot?.lines.any(
          (line) =>
              line.id == lineId && line.transactionId == widget.transactionId,
        ) ??
        false;
  }

  void _onEvent(QueueEvent event) {
    if (!mounted) return;
    switch (event) {
      case SavedOverConflict(:final lineId, :final previous) when _mine(lineId):
        _snack(
          'Modificata anche altrove: vale la tua modifica',
          onUndo: previous == null
              ? null
              : () => unawaited(_controller.classify(lineId, previous)),
        );
      case LineGone(:final lineId) when _seen && _isGone(lineId):
        _leave();
      default:
        break;
    }
  }

  bool _isGone(String lineId) {
    final finance = ref.read(financeControllerProvider);
    final snapshot = finance.snapshot;
    return snapshot == null ||
        detailOf(snapshot, finance.ops, widget.transactionId) == null;
  }

  /// The movement is no longer visible: a message, and back to the list.
  void _leave() {
    if (_leaving) return;
    _leaving = true;
    _snack(
      _owner ? 'Movimento eliminato' : 'Non sei più coinvolto in questa spesa',
    );
    ref.read(transactionsViewControllerProvider.notifier).select(null);
    GoRouter.of(context).go(transactionsPath);
  }

  void _onChange(FinanceState finance) {
    final snapshot = finance.snapshot;
    if (snapshot == null) return;
    for (final op in finance.ops) {
      if (op.returnedVersion case final version?) {
        _ownVersions.add('${op.lineId}@$version');
      }
    }
    final detail = detailOf(snapshot, finance.ops, widget.transactionId);
    if (detail == null) {
      if (_seen) _leave();
      return;
    }
    _seen = true;
    _owner = detail.owner;
    final versions = {
      for (final line in detail.lines) line.id: line.line.version,
    };
    final old = _versions;
    _versions = versions;
    if (old == null) return;
    final elsewhere = versions.entries.any(
      (entry) =>
          old[entry.key] != null &&
          old[entry.key] != entry.value &&
          !_ownVersions.contains('${entry.key}@${entry.value}'),
    );
    if (elsewhere && _changedHere) {
      _changedHere = false;
    } else if (elsewhere) {
      _updatedTimer?.cancel();
      setState(() => _updatedElsewhere = true);
      _updatedTimer = Timer(_updatedTime, () {
        if (mounted) setState(() => _updatedElsewhere = false);
      });
    }
  }

  /// A snackbar of E1; [onUndo] adds "Annulla", [onClosed] runs when it
  /// goes without it.
  void _snack(
    String text, {
    VoidCallback? onUndo,
    VoidCallback? onClosed,
    bool aboveClassify = false,
  }) {
    final embedded = WindowClass.of(context) == WindowClass.expanded;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final controller = messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: onUndo == null ? const Duration(seconds: 4) : _noticeTime,
        behavior: SnackBarBehavior.floating,
        // With "Annulla" too it goes after its time: it holds an operation.
        persist: false,
        // In the pane the snackbar sits next to "Classifica".
        margin: embedded
            ? const EdgeInsets.fromLTRB(32, 0, 200, AppSpacing.lg)
            : aboveClassify
            ? const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                _classifyBarHeight,
              )
            : null,
        action: onUndo == null
            ? null
            : SnackBarAction(label: 'Annulla', onPressed: onUndo),
      ),
    );
    if (onClosed != null) {
      unawaited(
        controller.closed.then((reason) {
          if (reason != SnackBarClosedReason.action) onClosed();
        }),
      );
    }
  }

  /// The state a change of [line] starts from.
  LineState _stateFor(DetailLine line, FinanceSnapshot snapshot) =>
      _drafts[line.id] ?? line.state(snapshot) ?? initialState(line.line);

  /// [next] for [line]: kept until "Classifica" for a line to classify,
  /// saved at once for a line classified, unless its category is still
  /// missing ("Correggi" of a change refused without it).
  Future<void> _apply(
    DetailLine line,
    LineState next, {
    bool madePersonal = false,
  }) async {
    if (line.advance case final advance?) {
      await _saveAdvance(line, advance, next);
      return;
    }
    if (line.toClassify || !complete(next)) {
      setState(() => _drafts[line.id] = next);
      return;
    }
    setState(() {
      _drafts.remove(line.id);
      _correcting.remove(line.id);
    });
    final enqueued = await _controller.classify(
      line.id,
      next,
      hold: madePersonal,
    );
    if (madePersonal && enqueued != null && mounted) {
      final controller = _controller;
      _snack(
        'Resa personale',
        onUndo: () => unawaited(controller.undo(enqueued)),
        onClosed: () => unawaited(controller.release(enqueued.op.id)),
      );
    }
  }

  /// The category, the tags, the 730 flag or the shares of an open advance,
  /// at once with `save_advance` (E4): only with the network. Whether it was
  /// saved.
  Future<bool> _saveAdvance(
    DetailLine line,
    CachedAdvance advance,
    LineState next,
  ) async {
    final outcome = await _controller.lineAction(
      line.id,
      (remote, version) => remote.saveAdvance(
        advanceJson(
          line: line.line,
          version: version,
          contactId: advance.contactId,
          expectedCents: advance.expectedCents,
          state: next,
        ),
      ),
    );
    final saved = outcome.status == DirectStatus.done;
    if (mounted && !saved) {
      _snack(directMessage(outcome, done: '', refusal: advanceRefusal));
    }
    return saved;
  }

  /// "Rimborsabile da terzi" (E4), also from "Anticipo" of E5.
  Future<void> _openAdvance(
    TransactionDetail detail,
    DetailLine line,
    FinanceSnapshot snapshot,
  ) async {
    final outcome = await showAdvanceSheet(
      context,
      snapshot: snapshot,
      detail: detail,
      line: line,
      state: _stateFor(line, snapshot),
      title: lineTitle(snapshot, line.line),
    );
    if (outcome == null || !mounted) return;
    // The line that keeps the rest keeps its choices too.
    if (outcome != AdvanceOutcome.split) {
      setState(() => _drafts.remove(line.id));
    }
    _snack(
      outcome == AdvanceOutcome.cleared
          ? 'Non è più un anticipo'
          : 'Anticipo salvato',
    );
  }

  /// "Classifica": the lines to classify with their choices, in one call.
  Future<void> _classify(TransactionDetail detail) async {
    final finance = ref.read(financeControllerProvider);
    final snapshot = finance.snapshot!;
    final before = inboxList(
      finance,
      ref.read(transactionsViewControllerProvider),
    );
    final ready = [
      for (final line in detail.lines)
        if (line.toClassify &&
            !line.linked &&
            complete(_stateFor(line, snapshot)))
          line,
    ];
    final enqueued = <Enqueued>[];
    for (final line in ready) {
      final done = await _controller.classify(
        line.id,
        _stateFor(line, snapshot),
        hold: true,
      );
      if (done != null) enqueued.add(done);
    }
    if (!mounted || enqueued.isEmpty) return;
    setState(() {
      for (final line in ready) {
        _drafts.remove(line.id);
        _correcting.remove(line.id);
      }
    });
    // The snackbar outlives this page when the next one comes.
    final controller = _controller;
    _snack(
      'Classificato',
      aboveClassify: true,
      onUndo: () {
        for (final done in enqueued) {
          unawaited(controller.undo(done));
        }
      },
      onClosed: () {
        for (final done in enqueued) {
          unawaited(controller.release(done.op.id));
        }
      },
    );
    final after = ref.read(financeControllerProvider);
    final left =
        detailOf(
          after.snapshot!,
          after.ops,
          widget.transactionId,
        )?.toClassify ??
        false;
    if (widget.fromInbox && !left) _next(before);
  }

  /// The next one to classify after this one (E1.5): the one after it in
  /// [before], or the first left; without one, back to the list.
  void _next(List<TransactionItem> before) {
    final after = inboxList(
      ref.read(financeControllerProvider),
      ref.read(transactionsViewControllerProvider),
    );
    final left = {for (final item in after) item.key};
    final index = before.indexWhere(
      (item) => item.transactionId == widget.transactionId,
    );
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

  /// "Tipo" (E5). A line already classified is saved at once: when its new
  /// kind needs a category E2 opens too, and closing it changes nothing.
  Future<void> _chooseKind(
    TransactionDetail detail,
    DetailLine line,
    FinanceSnapshot snapshot,
    String title,
  ) async {
    final state = _stateFor(line, snapshot);
    final choice = await showKindSheet(
      context,
      snapshot: snapshot,
      detail: detail,
      line: line,
      state: state,
    );
    if (!mounted) return;
    if (choice is AdvanceAsked) {
      await _openAdvance(detail, line, snapshot);
      return;
    }
    if (choice is RefundLinked) {
      setState(() => _drafts.remove(line.id));
      _snack('Rimborso abbinato');
      return;
    }
    if (choice is RepaymentLinked || choice is PersonSettled) {
      setState(() => _drafts.remove(line.id));
      _snack(choice is PersonSettled ? settledSnack : 'Restituzione abbinata');
      return;
    }
    final String kind;
    String? refunds;
    // "Mi hanno rimborsato" in a household without Rimborsi: E2 asks.
    var ask = false;
    // The two refunds that count in the budget, also when the line was out.
    var inBudget = false;
    switch (choice) {
      case KindPicked():
        kind = choice.kind;
        if (kind == state.kind) return;
      case BudgetRefundPicked():
        kind = choice.kind;
        inBudget = true;
        refunds = choice.categoryId;
        ask = kind == 'income' && refunds == null;
      case _:
        return;
    }
    final category = snapshot.categories[state.categoryId];
    var next = kind == 'saving'
        ? state.copyWith(
            kind: kind,
            categoryId: () => null,
            shares: const PayerOnlyShares(),
            tagIds: const [],
            deductible730: () => null,
            excludedFromBudget: false,
          )
        : kind == 'refund'
        // Without an advance: no category nor tag, always out of the budget.
        ? state.copyWith(
            kind: kind,
            categoryId: () => null,
            tagIds: const [],
            deductible730: () => null,
            excludedFromBudget: true,
          )
        : state.copyWith(
            kind: kind,
            categoryId: () =>
                refunds ?? (category?.kind == kind ? category!.id : null),
            deductible730: () =>
                kind == state.kind ? state.deductible730 : null,
            // From a kind that sets it by itself, back to the initial value.
            excludedFromBudget:
                !inBudget &&
                (state.kind == 'saving' || state.kind == 'refund'
                    ? line.line.kind == null && line.line.excludedFromBudget
                    : state.excludedFromBudget),
          );
    if (ask || !line.toClassify && !complete(next)) {
      final id = await showCategorySheet(
        context,
        snapshot: snapshot,
        kind: kind,
        shared: _shared(next, line, snapshot),
        subtitle: _lineSubtitle(
          title,
          kindLabel(kind, line.line.amountCents),
          line,
        ),
      );
      if (id == null || !mounted) return;
      next = next.copyWith(categoryId: () => id);
    }
    if (next == state) return;
    await _apply(line, next);
  }

  Future<void> _chooseCategory(
    DetailLine line,
    FinanceSnapshot snapshot,
    String subtitle,
  ) async {
    final state = _stateFor(line, snapshot);
    final id = await showCategorySheet(
      context,
      snapshot: snapshot,
      kind: _categoryKind(state.kind),
      shared: _shared(state, line, snapshot),
      subtitle: subtitle,
      selected: state.categoryId,
    );
    if (id == null || !mounted || id == state.categoryId) return;
    await _apply(
      line,
      state.copyWith(categoryId: () => id, deductible730: () => null),
    );
  }

  /// The subtitle of a sheet about [line]: "[title] · riga [what]", with its
  /// amount.
  static String _lineSubtitle(String title, String what, DetailLine line) =>
      '$title · riga $what · ${Money(line.line.amountCents).abs().format()}';

  /// The categories a line of [kind] takes: an advance the ones of the
  /// expenses.
  static String _categoryKind(String kind) =>
      kind == 'advance' ? 'expense' : kind;

  bool _shared(LineState state, DetailLine line, FinanceSnapshot snapshot) =>
      weightsOf(
        state.shares,
        line.line,
        snapshot,
      ).keys.any((member) => member != line.line.paidByMemberId);

  Future<void> _chooseShares(
    TransactionDetail detail,
    DetailLine line,
    FinanceSnapshot snapshot,
    String subtitle,
  ) async {
    final state = _stateFor(line, snapshot);
    final choice = await showSplitSheet(
      context,
      snapshot: snapshot,
      line: line.line,
      shares: line.shares,
      current: state.shares,
      involvedOnly: !detail.owner,
      subtitle: subtitle,
    );
    if (choice == null || !mounted) return;
    final me = snapshot.memberId;
    final holders = weightsOf(choice, line.line, snapshot).keys.toSet();
    final payer = line.line.paidByMemberId;
    var next = state.copyWith(shares: choice);

    // Who is only involved and takes away the own share does not see the
    // expense any more (E1.6).
    if (!detail.owner && !holders.contains(me)) {
      final confirmed = await confirmDanger(
        context,
        title: 'Non vedrai più questa spesa',
        text:
            'Toglierai la tua quota e la spesa sparirà dai tuoi '
            'movimenti.',
        action: 'Togli la mia quota',
      );
      if (!confirmed || !mounted) return;
      if (line.advance case final advance?) {
        // The update after the saving takes the line away before the answer.
        _leaving = true;
        final saved = await _saveAdvance(line, advance, next);
        if (!mounted) return;
        if (!saved) {
          _leaving = false;
          return;
        }
      } else {
        await _controller.classify(line.id, next);
        if (!mounted) return;
        _leaving = true;
      }
      ref.read(transactionsViewControllerProvider.notifier).select(null);
      GoRouter.of(context).go(transactionsPath);
      return;
    }

    final shared = holders.any((member) => member != payer);
    if (shared) {
      // A shared line has only shared tags.
      next = next.copyWith(
        tagIds: [
          for (final tag in next.tagIds)
            if (snapshot.tags[tag]?.scope == 'shared') tag,
        ],
      );
      final category = snapshot.categories[next.categoryId];
      if (category != null && category.scope == 'personal') {
        final resolved = await _personalCategory(
          category,
          next,
          snapshot,
          subtitle,
        );
        if (resolved == null || !mounted) return;
        next = resolved;
      }
    }
    final wasShared = line.shares.any((share) => share.memberId != payer);
    await _apply(
      line,
      next,
      madePersonal: detail.owner && wasShared && !shared && !line.toClassify,
    );
  }

  /// A personal category on a line that becomes shared (E2): another
  /// category, shared, or the same one made shared. Null when given up.
  Future<LineState?> _personalCategory(
    CachedCategory category,
    LineState next,
    FinanceSnapshot snapshot,
    String subtitle,
  ) async {
    final id = await resolvePersonalCategory(
      context,
      ref,
      category: category,
      kind: _categoryKind(next.kind),
      snapshot: snapshot,
      subtitle: subtitle,
      onMessage: (text) {
        if (mounted) _snack(text);
      },
    );
    if (id == null) return null;
    if (id == category.id) return next;
    return next.copyWith(categoryId: () => id, deductible730: () => null);
  }

  Future<void> _chooseTags(
    DetailLine line,
    FinanceSnapshot snapshot,
    String subtitle,
  ) async {
    final state = _stateFor(line, snapshot);
    final tags = await showTagSheet(
      context,
      snapshot: snapshot,
      shared: _shared(state, line, snapshot),
      selected: state.tagIds,
      subtitle: subtitle,
    );
    if (tags == null || !mounted) return;
    await _apply(line, state.copyWith(tagIds: tags));
  }

  /// Reads the investments, once, for a movement that can be linked to one.
  void _readInvestments(TransactionDetail detail, FinanceSnapshot snapshot) {
    if (_investmentsRead || !detail.owner) return;
    final linkable = detail.lines.any(
      (line) =>
          const {'saving', 'income'}.contains(_stateFor(line, snapshot).kind),
    );
    if (!linkable) return;
    _investmentsRead = true;
    unawaited(
      Future.microtask(
        ref.read(investmentsControllerProvider.notifier).refresh,
      ),
    );
  }

  MovementCandidate _movementOf(DetailLine line) => MovementCandidate(
    lineId: line.id,
    transactionId: line.line.transactionId,
    date: DateTime.parse(line.line.movementDate),
  );

  /// "Investimento" of a saving: the purchase or the sale it is, already
  /// there or to enter.
  Future<void> _chooseInvestment(
    DetailLine line,
    InvestmentsData data,
    OperationKind kind,
  ) async {
    if (line.op != null) {
      _snack(blockedByChanges);
      return;
    }
    final cents = line.line.amountCents.abs();
    final movement = _movementOf(line);
    final choice = await showInvestmentChoice(
      context,
      data: data,
      kind: kind,
      cents: cents,
      movement: movement,
    );
    if (choice == null || !mounted) return;
    // A line already saved as a saving stays as it is.
    _changedHere = line.toClassify;
    final String? refusal;
    if (choice.operation case final operation?) {
      final outcome = await linkOperation(ref, operation, movement);
      refusal = outcome.saved ? null : investmentRefusal(outcome);
    } else {
      final saved = await showDetailSheet<bool>(
        context,
        (_) => OperationSheet(
          investment: choice.investment,
          kind: kind,
          movement: movement,
          cents: cents,
        ),
      );
      if (!(saved ?? false)) {
        _changedHere = false;
        return;
      }
      refusal = null;
    }
    if (!mounted) return;
    // Saved without it, with "Nessuno": the line is as it was.
    final linked =
        refusal == null &&
        ref
                .read(investmentsControllerProvider)
                .data
                ?.operationOfLine(line.id) !=
            null;
    if (linked) {
      setState(() => _drafts.remove(line.id));
    } else {
      _changedHere = false;
    }
    _snack(refusal ?? (linked ? linkedSnack : savedInvestmentSnack));
  }

  /// Reads the piggy banks, once, for a movement with a saving.
  void _readPiggyBanks(TransactionDetail detail, FinanceSnapshot snapshot) {
    if (_piggyBanksRead ||
        !detail.owner ||
        !detail.lines.any(
          (line) => _stateFor(line, snapshot).kind == 'saving',
        )) {
      return;
    }
    _piggyBanksRead = true;
    unawaited(
      Future.microtask(ref.read(piggyBanksControllerProvider.notifier).refresh),
    );
  }

  /// "Salvadanaio" of a saving: the one it goes to, or comes from; a
  /// movement still to classify becomes a saving with it.
  Future<void> _choosePiggyBank(
    DetailLine line,
    PiggyBanksData data,
    String title,
  ) async {
    if (line.op != null) return _snack(blockedByChanges);
    final current = data.bankOfLine(line.id);
    final choice = await showPiggyBankChoice(
      context,
      banks: data.active,
      selected: current?.id,
      subtitle: '$title · ${signedAmount(line.line.amountCents)}',
    );
    if (choice == null || !mounted || choice.bankId == current?.id) return;
    // The line saved as a saving elsewhere is this change.
    _changedHere = line.toClassify;
    final outcome = await ref
        .read(piggyBanksControllerProvider.notifier)
        .save(
          movements: line.toClassify,
          (repository) =>
              repository.linkSaving(lineId: line.id, bankId: choice.bankId),
        );
    if (!outcome.saved) _changedHere = false;
    if (!mounted) return;
    if (outcome.saved) setState(() => _drafts.remove(line.id));
    _snack(
      !outcome.saved
          ? piggyBankRefusal(outcome)
          : choice.bankId == null
          ? unlinkedSnack
          : linkedSnack,
    );
  }

  /// The one to unlink, when the lines went to more than one investment.
  Future<InvestmentOperation?> _whichInvestment(
    List<InvestmentOperation> operations,
  ) {
    final data = ref.read(investmentsControllerProvider).data;
    return showDetailSheet<InvestmentOperation>(
      context,
      (context) => InvestmentSheet(
        children: [
          const SheetTitle(unlinkInvestmentLabel),
          EntryGroup(
            children: [
              for (final one in operations)
                RadioRow(
                  title:
                      data?.investment(one.investmentId)?.name ??
                      operationTitle(one.kind),
                  subtitle: Money(one.amountCents).format(),
                  selected: false,
                  onTap: () => Navigator.of(context).pop(one),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// "Scollega dall'investimento" (E1.11).
  Future<void> _unlinkInvestment(TransactionDetail detail) async {
    final operations = [for (final line in detail.lines) ?line.investment];
    final operation = operations.length > 1
        ? await _whichInvestment(operations)
        : operations.firstOrNull;
    if (operation == null || !mounted) return;
    _changedHere = operation.automatic;
    final outcome = await unlinkOperation(context, ref, operation);
    if (outcome == null || !outcome.saved) _changedHere = false;
    if (outcome == null || !mounted) return;
    _snack(outcome.saved ? unlinkedSnack : investmentRefusal(outcome));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(financeControllerProvider, (_, next) => _onChange(next));
    final investments = ref.watch(
      investmentsControllerProvider.select((state) => state.data),
    );
    final finance = ref.watch(financeControllerProvider);
    final views = ref.watch(transactionsViewControllerProvider);
    // For the item of the recurring expenses of the menu.
    ref.watch(analysisControllerProvider.select((state) => state.overview));
    final embedded = WindowClass.of(context) == WindowClass.expanded;
    final snapshot = finance.snapshot;
    final detail = snapshot == null
        ? null
        : detailOf(
            snapshot,
            finance.ops,
            widget.transactionId,
            investments: investments,
          );
    ref.watch(piggyBanksControllerProvider.select((state) => state.data));
    if (detail != null) {
      _readInvestments(detail, snapshot!);
      _readPiggyBanks(detail, snapshot);
    }
    if (detail != null && _versions == null) {
      _versions = {for (final line in detail.lines) line.id: line.line.version};
      _seen = true;
      _owner = detail.owner;
    }
    final offline =
        !finance.reachable || finance.freshness == FinanceFreshness.offline;

    String? counter;
    if (widget.fromInbox && !embedded) {
      final list = inboxList(finance, views);
      final index = list.indexWhere(
        (item) => item.transactionId == widget.transactionId,
      );
      if (index >= 0) counter = '${index + 1} di ${list.length}';
    }

    final Widget content;
    if (snapshot == null || detail == null) {
      content = snapshot == null && finance.freshness != FinanceFreshness.failed
          ? const _Loading()
          : _Unavailable(onRetry: () => unawaited(_controller.refresh()));
    } else if (isQueued(snapshot, widget.transactionId)) {
      content = QueuedMovementView(transactionId: widget.transactionId);
    } else {
      content = _content(detail, snapshot, finance, embedded: embedded);
    }

    final classify =
        detail != null &&
            detail.toClassify &&
            !isQueued(snapshot, widget.transactionId)
        ? _ClassifyButton(
            embedded: embedded,
            onPressed: _canClassify(detail, snapshot!)
                ? () => unawaited(_classify(detail))
                : null,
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
                children: [
                  if (offline) const FinanceStatusChip('Offline'),
                  ?_menu(detail, snapshot, offline: offline),
                  const SizedBox(width: AppSpacing.sm),
                ],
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
                child: Align(alignment: Alignment.centerRight, child: classify),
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
                  if (offline) const FinanceStatusChip('Offline'),
                  if (_menu(detail, snapshot, offline: offline)
                      case final menu?)
                    menu
                  else if (!offline)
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

  void _back(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(transactionsPath);
    }
  }

  /// The suggested transfer to PayPal of this movement, if any (7.5).
  TransferSuggestion? _suggestion(TransactionDetail detail) => ref
      .watch(transferSuggestionsProvider)
      .value
      ?.where(
        (one) => one.hasPayment && one.transactionId == detail.transactionId,
      )
      .firstOrNull;

  Future<void> _confirmSuggestion(TransferSuggestion suggestion) async {
    final text = await confirmSuggestion(context, ref, suggestion);
    if (text != null && mounted) _snack(text);
  }

  Future<void> _dismissSuggestion(TransferSuggestion suggestion) async {
    final text = await dismissSuggestion(ref, suggestion);
    if (mounted) _snack(text);
  }

  bool _canClassify(TransactionDetail detail, FinanceSnapshot snapshot) =>
      detail.lines.any(
        (line) =>
            line.toClassify &&
            !line.linked &&
            complete(_stateFor(line, snapshot)),
      );

  Widget _content(
    TransactionDetail detail,
    FinanceSnapshot snapshot,
    FinanceState finance, {
    required bool embedded,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final transaction = detail.transaction;
    final many = detail.lines.length > 1;
    final refusedLine = detail.lines
        .where((line) => refused(line.op) && !_correcting.contains(line.id))
        .firstOrNull;
    final title = rowTitle(detail.lines.first.line, snapshot);
    final String heading;
    if (detail.owner) {
      heading = many ? '${detail.lines.length} righe' : 'Classificazione';
    } else {
      heading = many ? 'Le tue righe' : 'La tua riga';
    }
    final padding = embedded ? 32.0 : AppSpacing.md;

    return ListView(
      padding: EdgeInsets.only(bottom: AppSpacing.xl + (embedded ? 0 : 60)),
      children: [
        if (refusedLine != null)
          _RefusedBanner(
            text: refusalText(
              refusedLine.op!.errorKey,
              memberName: ineligibleMember(
                snapshot,
                refusedLine.line,
                LineState.decode(refusedLine.op!.state),
              ),
            ),
            onCorrect: () => setState(() {
              _correcting.add(refusedLine.id);
              _drafts[refusedLine.id] = LineState.decode(refusedLine.op!.state);
            }),
            onDiscard: () => unawaited(_controller.discard(refusedLine.op!.id)),
          ),
        if (detail.owner ? _suggestion(detail) : null case final suggestion?)
          TransferSuggestionBanner(
            payment: suggestionPayment(
              suggestion,
              ref.read(wallClockProvider)(),
            ),
            onConfirm: _offline
                ? () => _snack(needsConnection)
                : () => unawaited(_confirmSuggestion(suggestion)),
            onDismiss: _offline
                ? () => _snack(needsConnection)
                : () => unawaited(_dismissSuggestion(suggestion)),
          ),
        _Header(
          detail: detail,
          snapshot: snapshot,
          title: title,
          ops: finance.ops,
          embedded: embedded,
          updatedElsewhere: _updatedElsewhere,
          onRename: !detail.owner
              ? null
              : _offline
              ? () => _snack(needsConnection)
              : () => unawaited(_rename(detail, snapshot)),
        ),
        if (transaction != null &&
            (transaction.description != null ||
                bookingText(transaction) != null ||
                bankName(transaction) != null))
          Padding(
            padding: EdgeInsets.fromLTRB(padding, AppSpacing.sm, padding, 0),
            child: _Description(
              transaction: transaction,
              open: _descriptionOpen,
              onTap: () => setState(() => _descriptionOpen = !_descriptionOpen),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            embedded ? padding : AppSpacing.lg,
            AppSpacing.lg,
            padding,
            AppSpacing.xs,
          ),
          child: Semantics(
            header: true,
            child: Text(
              heading,
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        for (final (index, line) in detail.lines.indexed)
          Padding(
            padding: EdgeInsets.fromLTRB(
              padding,
              0,
              padding,
              many ? AppSpacing.sm : 0,
            ),
            child: many
                ? _LineCard(
                    title: detail.owner ? 'Riga ${index + 1}' : null,
                    onTapAmount: detail.owner && index > 0
                        ? () => _offline
                              ? _snack(needsConnection)
                              : unawaited(
                                  editLine(context, ref, detail, index, _snack),
                                )
                        : null,
                    amount: Money(
                      line.line.amountCents,
                      currency: transaction?.currency ?? Money.euro,
                    ).abs().format(),
                    child: _entries(detail, line, snapshot, finance, title),
                  )
                : _entries(detail, line, snapshot, finance, title),
          ),
        if (detailMenuItems(
              detail,
              snapshot,
              offline: _offline,
            ).where((item) => item.action == DetailAction.delete).firstOrNull
            case final delete?)
          Padding(
            padding: EdgeInsets.fromLTRB(padding, AppSpacing.lg, padding, 0),
            child: _DeleteButton(
              note: delete.note,
              onPressed: () =>
                  unawaited(_run(DetailAction.delete, detail, snapshot)),
            ),
          ),
      ],
    );
  }

  Widget _entries(
    TransactionDetail detail,
    DetailLine line,
    FinanceSnapshot snapshot,
    FinanceState finance,
    String title,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = _stateFor(line, snapshot);
    final pending = line.toClassify || _drafts.containsKey(line.id);
    final advance = line.advance;
    final refund = line.refund;
    final debt = line.id == detail.lines.first.id
        ? debtOf(snapshot, detail.transactionId)
        : null;
    final offline =
        !finance.reachable || finance.freshness == FinanceFreshness.offline;
    final editable = !line.linked;
    // An open advance keeps its kind; category, tags and 730 change, the
    // shares until the first refund (E4), with the network.
    final refunds = advance == null
        ? const <CachedRepayment>[]
        : refundsOf(snapshot, advance.id);
    final editableAdvance = advance != null && !offline;
    final details = editable || editableAdvance;
    // The choices of "Correggi" show with the entries of their kind.
    final kind = editable ? state.kind : line.line.kind ?? state.kind;
    final categoryText = categoryLabel(snapshot, state.categoryId);
    final kindText = kindLabel(state.kind, line.line.amountCents);
    final many = manyMembers(snapshot);
    final category = categoryText ?? kindText;
    final e3Subtitle = _lineSubtitle(title, category, line);
    final e2Subtitle = _lineSubtitle(title, kindText, line);
    final withCategory =
        kind == 'expense' || kind == 'income' || kind == 'advance';
    final reimbursable =
        line.line.amountCents < 0 && (kind == 'expense' || advance != null);
    final euro = (detail.transaction?.currency ?? Money.euro) == Money.euro;

    final weights = weightsOf(state.shares, line.line, snapshot);
    final shares = pending && weights.isNotEmpty
        ? previewShares(line.line, weights, snapshot)
        : line.shares;
    final ordered = [
      ...shares.where((share) => share.memberId == line.line.paidByMemberId),
      ...shares.where((share) => share.memberId != line.line.paidByMemberId),
    ];
    final transfer = snapshot.transfers[line.line.transferId];
    final plan = snapshot.plans[line.line.installmentPlanId];
    final cancelledPlan = snapshot.cancelledPlans[line.line.installmentPlanId];
    final instalment = line.line.installmentPlanId != null;
    final funding = line.id == detail.lines.first.id && detail.owner
        ? paypalFundingOf(snapshot, detail.transactionId)
        : null;
    final merge = line.id == detail.lines.first.id && detail.owner
        ? snapshot.merges[detail.transactionId]
        : null;
    final earlyPayment = switch (detail.transaction) {
      final transaction? when line.id == detail.lines.first.id =>
        earlyPaymentText(transaction),
      _ => null,
    };
    final noteText = snapshot.lineNotes[line.id];
    final note = plan == null
        ? InstalmentNote.none
        : instalmentNote(snapshot, plan, line.line, line.shares);

    final entries = <Widget>[
      DetailEntry(
        icon: Symbols.swap_vert_rounded,
        title: 'Tipo',
        value: line.line.kind == 'transfer'
            ? 'Giroconto'
            : line.line.kind == 'settlement'
            ? 'Conguaglio'
            : kindText,
        strongValue: pending,
        onTap: editable
            ? () => unawaited(_chooseKind(detail, line, snapshot, title))
            : null,
      ),
      if (debt != null)
        DetailEntry(
          icon: Symbols.person_rounded,
          title: 'Pagato da',
          value: debt.name,
          disabledNote: offline
              ? needsConnection
              : debt.open
              ? oweText(debt)
              : 'Restituito: ${Money(debt.totalCents).format()}',
          onTap: offline || debt.repaidCents > 0
              ? null
              : () => unawaited(_chooseCreditor(debt, snapshot)),
        ),
      if (withCategory)
        DetailEntry(
          icon: Symbols.category_rounded,
          title: 'Categoria',
          value:
              categoryText ??
              (kind == 'advance' ? 'Facoltativa' : 'Da scegliere'),
          strongValue: pending && categoryText != null,
          onTap: details
              ? () => unawaited(_chooseCategory(line, snapshot, e2Subtitle))
              : null,
        ),
      ?_piggyBankEntry(detail, line, state, title: title, offline: offline),
      ?_investmentEntry(detail, line, state, offline: offline),
      if (many &&
          kind != 'transfer' &&
          kind != 'settlement' &&
          kind != 'repayment') ...[
        DetailEntry(
          icon: Symbols.group_rounded,
          title: 'Ripartizione',
          value: sharingLabel(snapshot, line.line.paidByMemberId, {
            for (final share in shares) share.memberId,
          }),
          strongValue: pending,
          onTap: details && kind != 'saving' && refunds.isEmpty
              ? () =>
                    unawaited(_chooseShares(detail, line, snapshot, e3Subtitle))
              : null,
        ),
        ColoredBox(
          color: scheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(50, 0, AppSpacing.md, 12),
            child: ShareList(
              entries: [
                for (final share in ordered)
                  (
                    name: memberName(snapshot, share.memberId),
                    avatar: avatarName(snapshot, share.memberId),
                    note: share.memberId == line.line.paidByMemberId
                        ? debtPayerNote(debtOf(snapshot, detail.transactionId))
                        : null,
                    amount: Money(share.amountCents).abs().format(),
                  ),
              ],
            ),
          ),
        ),
      ],
      if (withCategory)
        DetailEntry(
          icon: Symbols.sell_rounded,
          title: 'Tag',
          value: tagsLabel(snapshot, state.tagIds),
          onTap: details
              ? () => unawaited(_chooseTags(line, snapshot, e2Subtitle))
              : null,
        ),
      if (reimbursable)
        DetailEntry(
          icon: Symbols.person_add_rounded,
          title: 'Rimborsabile da terzi',
          value: advance?.contactName ?? 'No',
          disabledNote: !euro
              ? 'Solo in euro per ora'
              : offline
              ? needsConnection
              : advance == null
              ? null
              : _advanceText(snapshot, advance),
          onTap: euro && !offline
              ? () => unawaited(_openAdvance(detail, line, snapshot))
              : null,
        ),
      for (final one in refunds) _refundEntry(snapshot, one),
      if (refund != null) _refundedEntry(snapshot, refund),
      if (debt != null) ...[
        for (final one in debtRepaymentsOf(snapshot, debt.debt.id))
          _movementEntry(
            snapshot,
            lineId: one.lineId,
            label: 'Restituzione',
            cents: one.amountCents,
          ),
        _personEntry('Saldi con ${debt.name}', debt.debt.contactId),
      ],
      if (line.repayment case final repayment?)
        _repaidDebtEntry(snapshot, repayment),
      if (line.personSettlement?.contactId case final person?)
        _personEntry('Pareggio con ${contactName(snapshot, person)}', person),
      if (transfer != null)
        _LinkEntry(
          text: _transferText(snapshot, transfer),
          onTap: _linkedTransaction(snapshot, transfer, detail),
        ),
      if (earlyPayment != null) _LinkEntry(text: earlyPayment),
      if (line.line.settlementId != null)
        const DetailEntry(
          icon: Symbols.link_rounded,
          title: 'Collegamento',
          value: 'Conguaglio',
        ),
      if (expenseLine(
            snapshot,
            snapshot.settlements[line.line.settlementId]?.expenseLineId,
          )
          case final expense?)
        _LinkEntry(
          text: '$settlementExpenseText ${expenseLabel(expense)}',
          onTap: expense.transactionId == widget.transactionId
              ? null
              : () =>
                    GoRouter.of(context).go(detailPath(expense.transactionId)),
        ),
      if (line.line.kind == 'expense' &&
          snapshot.settlements.values.any(
            (settlement) => settlement.expenseLineId == line.line.id,
          ))
        const _LinkEntry(text: expenseSettledText),
      if (merge != null)
        _LinkEntry(
          text: mergedFromText(
            enteredByName(snapshot, merge),
            shortDayText(dayOf(DateTime.parse(merge.enteredAt).toLocal())),
          ),
        ),
      if (funding != null)
        _LinkEntry(
          text: funding.text,
          onTap: funding.chargeId == null
              ? null
              : () => GoRouter.of(context).go(detailPath(funding.chargeId!)),
        ),
      if (plan != null && detail.owner)
        _LinkEntry(
          text: planLinkText(plan),
          onTap: () =>
              unawaited(GoRouter.of(context).push<void>(planPath(plan.id))),
        )
      else if (cancelledPlan != null && detail.owner)
        _LinkEntry(
          text: 'Piano annullato · ${cancelledPlan.merchant}',
          onTap: () => unawaited(
            GoRouter.of(context).push<void>(planPath(cancelledPlan.id)),
          ),
        )
      else if (instalment)
        const _LinkEntry(text: 'Parte di un piano a rate'),
      DetailEntry(
        icon: Symbols.sticky_note_2_rounded,
        title: noteTitle,
        value: noteText == null ? 'Nessuna' : '',
        text: noteText,
        disabledNote: offline ? needsConnection : null,
        onTap: offline
            ? null
            : () => unawaited(
                writeNote(
                  context,
                  ref,
                  line.id,
                  noteText,
                  _snack,
                  shared: shares.any(
                    (share) => share.memberId != snapshot.memberId,
                  ),
                ),
              ),
      ),
      if (kind == 'expense' || kind == 'advance' && categoryText != null)
        DetailSwitch(
          icon: Symbols.receipt_rounded,
          title: 'Detraibile 730',
          value:
              state.deductible730 ??
              snapshot.categories[state.categoryId]?.deductible730Default ??
              false,
          onChanged: details
              ? (value) => unawaited(
                  _apply(line, state.copyWith(deductible730: () => value)),
                )
              : null,
        ),
      if (kind == 'expense' || kind == 'income')
        DetailSwitch(
          icon: Symbols.block_rounded,
          title: 'Fuori dal bilancio',
          value: state.excludedFromBudget,
          onChanged: editable
              ? (value) => unawaited(
                  _apply(line, state.copyWith(excludedFromBudget: value)),
                )
              : null,
        ),
    ];
    final variantSmall = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note == InstalmentNote.notTaken)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.xs,
              children: [
                Icon(
                  Symbols.info_rounded,
                  size: AppSizes.iconSmall,
                  color: scheme.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    'Questa rata non ha potuto prendere la classificazione '
                    'del piano. Classificala qui.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        EntryGroup(children: entries),
        if (note == InstalmentNote.different)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              0,
            ),
            child: Text(
              'Classificata diversamente dal piano',
              style: variantSmall,
            ),
          ),
        if (!editable)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              0,
            ),
            child: Text(
              advance == null
                  ? 'Annulla prima il collegamento'
                  : refunds.isEmpty
                  ? 'Per cambiare il tipo: «Rimborsabile da terzi», poi '
                        '«Non rimborsabile»'
                  : 'Per cambiare il tipo o la ripartizione annulla prima i '
                        'rimborsi',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  /// "Investimento": the one the line is linked to, that a tap opens, or
  /// for a saving the choice of one; null when it does not apply.
  Widget? _investmentEntry(
    TransactionDetail detail,
    DetailLine line,
    LineState state, {
    required bool offline,
  }) {
    final data = ref.read(investmentsControllerProvider).data;
    if (data == null) return null;
    if (line.investment case final operation?) {
      return DetailEntry(
        icon: Symbols.monitoring_rounded,
        title: investmentChoiceTitle,
        value:
            data.investment(operation.investmentId)?.name ??
            operationTitle(operation.kind),
        onTap: () => unawaited(
          GoRouter.of(context)
              .push<void>(investmentPath(operation.investmentId)),
        ),
      );
    }
    final transaction = detail.transaction;
    final kind = line.line.amountCents < 0
        ? OperationKind.buy
        : OperationKind.sell;
    if (state.kind != 'saving' ||
        line.linked ||
        transaction?.accountId == null ||
        transaction?.currency != Money.euro ||
        line.line.installmentPlanId != null ||
        investmentsFor(
          data,
          kind,
          line.line.amountCents.abs(),
          _movementOf(line),
        ).isEmpty) {
      return null;
    }
    return DetailEntry(
      icon: Symbols.monitoring_rounded,
      title: investmentChoiceTitle,
      value: noMovementChoice,
      disabledNote: offline ? needsConnection : null,
      onTap: offline
          ? null
          : () => unawaited(_chooseInvestment(line, data, kind)),
    );
  }

  /// "Salvadanaio" of an own saving in euro: the one it is in, or
  /// "Nessuno"; null without piggy banks to choose.
  Widget? _piggyBankEntry(
    TransactionDetail detail,
    DetailLine line,
    LineState state, {
    required String title,
    required bool offline,
  }) {
    final data = ref.read(piggyBanksControllerProvider).data;
    final transaction = detail.transaction;
    if (data == null ||
        state.kind != 'saving' ||
        !detail.owner ||
        transaction?.currency != Money.euro ||
        line.toClassify && line.line.installmentPlanId != null) {
      return null;
    }
    final current = data.bankOfLine(line.id);
    if (current == null && data.active.isEmpty) return null;
    return DetailEntry(
      icon: Symbols.savings_rounded,
      title: piggyBankChoiceTitle,
      value: current?.name ?? noPiggyBankChoice,
      disabledNote: offline ? needsConnection : null,
      onTap: offline
          ? null
          : () => unawaited(_choosePiggyBank(line, data, title)),
    );
  }

  /// "80,00 €", "Restano 60,00 € di 80,00 €" or "Rimborsato".
  static String _advanceText(FinanceSnapshot snapshot, CachedAdvance advance) {
    final expected = Money(advance.expectedCents).format();
    final residual = residualOf(snapshot, advance);
    if (residual == 0) return 'Rimborsato: $expected';
    return residual == advance.expectedCents
        ? expected
        : 'Restano ${Money(residual).format()} di $expected';
  }

  /// "Pagato da" of an expense of a person outside the household, before
  /// anything is given back: another person.
  Future<void> _chooseCreditor(OwedDebt debt, FinanceSnapshot snapshot) async {
    final person = await showPersonSheet(
      context,
      snapshot: snapshot,
      selected: debt.debt.contactId,
    );
    if (person == null || person.id == debt.debt.contactId || !mounted) return;
    final outcome = await _controller.debtAction(
      debt.debt,
      (remote, version) => remote.setDebtContact(
        debtId: debt.debt.id,
        version: version,
        contactId: person.id,
      ),
    );
    if (!mounted) return;
    _snack(
      directMessage(outcome, done: 'Persona cambiata', refusal: debtRefusal),
    );
  }

  /// [text] to C3 of the person [contactId].
  Widget _personEntry(String text, String contactId) => _LinkEntry(
    text: text,
    onTap: () =>
        unawaited(GoRouter.of(context).push<void>(personPath(contactId))),
  );

  /// The movement of a refund or of a repayment, "[label] · 3 dic ·
  /// 20,00 €"; a tap opens it. An offset is "Pareggio", with nothing to
  /// open.
  Widget _movementEntry(
    FinanceSnapshot snapshot, {
    required String lineId,
    required String label,
    required int cents,
  }) {
    final line = snapshot.lines.where((line) => line.id == lineId).firstOrNull;
    final offset =
        snapshot.transactions[line?.transactionId]?.source == 'offset';
    return _LinkEntry(
      text: [
        if (offset) 'Pareggio' else label,
        if (line != null) shortDayText(line.movementDate),
        Money(cents).format(),
      ].join(' · '),
      onTap: line == null || offset
          ? null
          : () => GoRouter.of(context).go(detailPath(line.transactionId)),
    );
  }

  /// "Per la spesa pagata da Marta · 12 nov · Pizzeria di prova" on a
  /// repayment; a tap opens it.
  Widget _repaidDebtEntry(FinanceSnapshot snapshot, CachedDebtRepayment one) {
    final debt = owedDebts(snapshot)
        .where((owed) => owed.debt.id == one.debtId)
        .firstOrNull;
    return _LinkEntry(
      text: debt == null
          ? 'Per una spesa pagata da una persona esterna'
          : 'Per la spesa pagata da ${debt.name} · '
                '${shortDayText(debt.date)} · ${debtTitle(snapshot, debt)}',
      onTap: debt == null
          ? null
          : () => GoRouter.of(context).go(detailPath(debt.debt.transactionId)),
    );
  }

  /// "Rimborso · 3 dic · 20,00 €" on an advance; a tap opens it.
  Widget _refundEntry(FinanceSnapshot snapshot, CachedRepayment refund) =>
      _movementEntry(
        snapshot,
        lineId: refund.lineId,
        label: 'Rimborso',
        cents: refund.amountCents,
      );

  /// "Per l'anticipo a Marta · 12 nov · Pizzeria di prova" on a refund; a
  /// tap opens it.
  Widget _refundedEntry(FinanceSnapshot snapshot, CachedRepayment refund) {
    final advance = snapshot.advances.values
        .where((advance) => advance.id == refund.advanceId)
        .firstOrNull;
    final line = snapshot.lines
        .where((line) => line.id == advance?.lineId)
        .firstOrNull;
    return _LinkEntry(
      text: [
        if (advance == null)
          'Per un anticipo'
        else
          "Per l'anticipo a ${advance.contactName}",
        if (line != null) ...[
          shortDayText(line.movementDate),
          lineTitle(snapshot, line),
        ],
      ].join(' · '),
      onTap: line == null
          ? null
          : () => GoRouter.of(context).go(detailPath(line.transactionId)),
    );
  }

  /// "Giroconto · Banca Uno → PayPal".
  String _transferText(FinanceSnapshot snapshot, CachedTransfer transfer) {
    final from = accountName(snapshot.accounts, transfer.fromAccountId);
    final to = accountName(snapshot.accounts, transfer.toAccountId);
    return from != null && to != null
        ? 'Giroconto · $from ${TransactionRow.arrow} $to'
        : 'Giroconto';
  }

  /// The other movement of [transfer], when the cache has it.
  VoidCallback? _linkedTransaction(
    FinanceSnapshot snapshot,
    CachedTransfer transfer,
    TransactionDetail detail,
  ) {
    final other = [
      transfer.outTransactionId,
      transfer.inTransactionId,
    ].where((id) => id != null && id != detail.transactionId).firstOrNull;
    if (other == null || !snapshot.transactions.containsKey(other)) {
      return null;
    }
    return () => GoRouter.of(context).go(detailPath(other));
  }
}

/// The circle, the counterparty, the amount, the date with the account or
/// the payer, and the labels.
class _Header extends StatelessWidget {
  const new({
    required this.detail,
    required this.snapshot,
    required this.title,
    required this.ops,
    required this.embedded,
    required this.updatedElsewhere,
    required this.onRename,
  });

  final TransactionDetail detail;
  final FinanceSnapshot snapshot;
  final String title;
  final List<PendingOp> ops;
  final bool embedded;
  final bool updatedElsewhere;

  /// The pencil beside the name; null for who is only involved.
  final VoidCallback? onRename;

  static const circle = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final transaction = detail.transaction;
    final cents = detailAmount(detail);
    final money = Money(cents, currency: transaction?.currency ?? Money.euro);
    final date = DateTime.parse(detail.lines.first.line.movementDate);
    final variant = scheme.onSurfaceVariant;
    final dateStyle = theme.textTheme.bodySmall?.copyWith(color: variant);
    final account = accountName(snapshot.accounts, transaction?.accountId);
    final toClassify = detail.toClassify;

    final first = detail.lines.first;
    final lineItem = allItems(
      snapshot,
      marks: lineMarks(ops),
    ).where((item) => item.key == 'line:${first.id}').firstOrNull;
    final labels = <RowTag>[
      if (toClassify && detail.owner)
        const RowTag(Symbols.inbox_rounded, 'Da classificare'),
      if (detail.owner && snapshot.merges.containsKey(detail.transactionId))
        const RowTag(Symbols.merge_rounded, mergedLabel),
      ...?lineItem?.tags,
      if (lineItem == null) ...markTags([?lineMarks(ops)[first.id]]),
    ];
    final exchange = transaction == null ? null : exchangeText(transaction);

    final icon = Container(
      width: circle,
      height: circle,
      decoration: ShapeDecoration(
        shape: const CircleBorder(),
        color: toClassify ? scheme.surfaceContainerHighest : scheme.primary,
      ),
      child: Icon(
        detailIcon(snapshot, detail),
        size: 28,
        color: toClassify ? variant : scheme.onPrimary,
      ),
    );
    final amount = Text(
      money.format(sign: MoneySign.always),
      style: theme.textTheme.headlineMedium?.listAmount.copyWith(
        color: cents > 0 ? context.appColors.credito : scheme.onSurface,
      ),
    );
    // An expense without account (`docs/spec/inserimento.md`, "Pagato
    // da"): who entered it sees who paid, who paid sees who entered it.
    final withoutAccount =
        detail.owner &&
        transaction?.source == 'manual' &&
        transaction?.accountId == null;
    final otherPayer =
        !detail.owner ||
        (withoutAccount && detail.payerId != snapshot.memberId);
    final enteredBy = withoutAccount && !otherPayer
        ? transaction?.enteredByMemberId
        : null;
    final time = detail.lines.first.line.movementTime;
    final day = [longDate(date), ?time].join(', ');
    final name = Row(
      children: [
        Flexible(
          child: Text(
            title,
            style: theme.textTheme.titleLarge,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (onRename case final onRename?)
          IconButton(
            tooltip: 'Cambia il nome',
            iconSize: AppSizes.iconSmall,
            color: variant,
            icon: const Icon(Symbols.edit_rounded),
            onPressed: onRename,
          ),
      ],
    );
    final when = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        Text(
          otherPayer
              ? '$day ·'
              : [
                  day,
                  ?account,
                  if (debtOf(snapshot, detail.transactionId) case final debt?)
                    'Pagata da ${debt.name}',
                  if (enteredBy != null && enteredBy != snapshot.memberId)
                    enteredByText(memberName(snapshot, enteredBy)),
                ].join(' · '),
          style: dateStyle,
        ),
        if (otherPayer) ...[
          ExcludeSemantics(
            child: _SmallCookie(name: avatarName(snapshot, detail.payerId)),
          ),
          Text(
            'Pagata da ${memberName(snapshot, detail.payerId)}',
            style: dateStyle,
          ),
        ],
      ],
    );
    final extra = [
      if (exchange != null) Text(exchange, style: dateStyle),
      if (updatedElsewhere)
        Semantics(
          liveRegion: true,
          child: Text('Aggiornata altrove', style: dateStyle),
        ),
      if (labels.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xxs),
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final label in labels)
                DetailLabel(
                  icon: label.icon,
                  label: label.label,
                  error: label.error,
                ),
            ],
          ),
        ),
    ];

    if (embedded) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.xxs,
          children: [
            Row(
              spacing: AppSpacing.md,
              children: [
                ExcludeSemantics(child: icon),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, when],
                  ),
                ),
                amount,
              ],
            ),
            ...extra,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xxs,
        AppSpacing.lg,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xxs,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: ExcludeSemantics(child: icon),
          ),
          name,
          amount,
          when,
          ...extra,
        ],
      ),
    );
  }
}

/// The avatar of the payer, 24, in the date line.
class _SmallCookie extends StatelessWidget {
  const new({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => CookieAvatar(
    name: name,
    size: ShareList.avatarSize,
    style: Theme.of(context).textTheme.labelSmall,
  );
}

/// "Descrizione della banca", with the booking date when it is another one:
/// it opens to show the text of the bank, and the name it gave when who paid
/// wrote another one.
class _Description extends StatelessWidget {
  const new({
    required this.transaction,
    required this.open,
    required this.onTap,
  });

  final CachedTransaction transaction;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final booking = bookingText(transaction);
    final texts = [?bankName(transaction), ?transaction.description];
    return Semantics(
      expanded: open,
      button: true,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 32),
                  child: Row(
                    spacing: AppSpacing.sm,
                    children: [
                      Icon(
                        Symbols.notes_rounded,
                        size: AppSizes.iconSmall,
                        color: variant,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Descrizione della banca',
                              style: withWeight(
                                theme.textTheme.labelLarge!,
                                FontWeight.w400,
                              ),
                            ),
                            if (booking != null)
                              Text(
                                booking,
                                style: withWeight(
                                  theme.textTheme.labelMedium!,
                                  FontWeight.w400,
                                ).copyWith(color: variant),
                              ),
                          ],
                        ),
                      ),
                      Icon(
                        open
                            ? Symbols.expand_less_rounded
                            : Symbols.expand_more_rounded,
                        size: 22,
                        color: variant,
                      ),
                    ],
                  ),
                ),
                if (open && texts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(32, AppSpacing.xs, 0, 4),
                    child: Text(
                      texts.join('\n'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A card of a line when the transaction has more than one: "Riga 1" with
/// its amount, and the entries.
class _LineCard extends StatelessWidget {
  const new({
    required this.amount,
    required this.child,
    this.title,
    this.onTapAmount,
  });

  final String? title;
  final String amount;
  final Widget child;

  /// From the second line, for the owner: the sheet of the line (E1.8).
  final VoidCallback? onTapAmount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadii.card),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xxs,
          AppSpacing.md,
          AppSpacing.xxs,
          AppSpacing.xxs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title ?? '',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (onTapAmount case final onTap?)
                    Semantics(
                      button: true,
                      label: 'Importo di ${title ?? 'questa riga'}',
                      excludeSemantics: true,
                      child: InkWell(
                        key: ValueKey('line-amount-$title'),
                        onTap: onTap,
                        borderRadius: BorderRadius.circular(AppSpacing.sm),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                            vertical: AppSpacing.xxs,
                          ),
                          child: Text(
                            amount,
                            style: theme.textTheme.titleMedium?.listAmount
                                .copyWith(
                                  decoration: TextDecoration.underline,
                                  decorationStyle: TextDecorationStyle.dotted,
                                ),
                          ),
                        ),
                      ),
                    )
                  else
                    Text(
                      amount,
                      style: theme.textTheme.titleMedium?.listAmount,
                    ),
                ],
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// The movement linked to the line: "Giroconto · Banca Uno → PayPal", with
/// the arrow as an icon.
/// Texts of the expense of a settlement in Collegamenti (it6-8).
const settlementExpenseText = 'Per la spesa:';
const expenseSettledText = 'Un conguaglio si riferisce a questa spesa';

class _LinkEntry extends StatelessWidget {
  const new({required this.text, this.onTap});

  final String text;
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
                Icon(Symbols.link_rounded, size: 22, color: variant),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        for (final (index, part)
                            in text.split(TransactionRow.arrow).indexed) ...[
                          if (index > 0)
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Icon(
                                Symbols.arrow_forward_rounded,
                                size: 16,
                                color: scheme.onSurface,
                              ),
                            ),
                          TextSpan(text: part),
                        ],
                      ],
                    ),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                if (onTap != null)
                  Icon(Symbols.chevron_right_rounded, size: 22, color: variant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Non salvato: «motivo»" with "Correggi" and "Scarta", at the top of E1.
class _RefusedBanner extends StatelessWidget {
  const new({
    required this.text,
    required this.onCorrect,
    required this.onDiscard,
  });

  final String text;
  final VoidCallback onCorrect;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.xs,
            AppSpacing.xxs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.xs,
                  children: [
                    Icon(
                      Symbols.error_rounded,
                      size: AppSizes.iconSmall,
                      color: scheme.error,
                    ),
                    Expanded(
                      child: Text(
                        'Non salvato: «$text»',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: onDiscard, child: const Text('Scarta')),
                  TextButton(
                    onPressed: onCorrect,
                    child: const Text('Correggi'),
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

/// "Elimina" of a manual movement, under its lines: also in the menu ⋮.
/// Off with the reason in [note].
class _DeleteButton extends StatelessWidget {
  const new({required this.note, required this.onPressed});

  final String? note;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('delete-movement'),
          style: context.buttonStyles.destructive,
          onPressed: note == null ? onPressed : null,
          icon: const Icon(Symbols.delete_rounded),
          label: const Text(deleteLabel),
        ),
        if (note case final note?)
          Text(
            note,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// "Classifica", fixed at the bottom.
class _ClassifyButton extends StatelessWidget {
  const new({required this.embedded, required this.onPressed});

  final bool embedded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: embedded
          ? const Size(0, AppSizes.buttonHeight)
          : const Size.fromHeight(AppSizes.fab),
      padding: const EdgeInsets.symmetric(horizontal: 28),
    ),
    onPressed: onPressed,
    child: const Text('Classifica'),
  );
}

/// The header and the entries as still shapes, while the first update
/// runs.
class _Loading extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final shape = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: shape,
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
    );
    return Semantics(
      label: 'Caricamento del movimento',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.sm,
            children: [
              Container(
                width: _Header.circle,
                height: _Header.circle,
                decoration: ShapeDecoration(
                  shape: const CircleBorder(),
                  color: shape,
                ),
              ),
              bar(180, 22),
              bar(120, 28),
              bar(200, 14),
              const SizedBox(height: AppSpacing.md),
              for (var i = 0; i < 4; i++) bar(double.infinity, 48),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Movimento non disponibile", with "Riprova".
class _Unavailable extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.sm,
          children: [
            Icon(
              Symbols.cloud_off_rounded,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            Text(
              'Movimento non disponibile',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            FilledButton.tonal(
              style: context.buttonStyles.tonal,
              onPressed: onRetry,
              child: const Text('Riprova'),
            ),
          ],
        ),
      ),
    );
  }
}
