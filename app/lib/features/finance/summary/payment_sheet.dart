import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart'
    show needsConnectionText;
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/accounts/amount_sheet.dart'
    show saveLabel;
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/summary/settlement_expense.dart';
import 'package:homemade/features/finance/summary/summary_controller.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/summary/typed_amount.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of C5 (`docs/spec/riepilogo-saldi.md`, C5).
const payWithPaypalLabel = 'Paga con PayPal.Me';
const markReceivedLabel = 'Segna come ricevuto';
const noPaypalMeText = 'Nessun PayPal.Me';
const paypalReturnQuestion = 'Hai completato il pagamento?';
const paypalReturnYes = 'Sì, segna come pagato';
const paypalReturnNo = 'Non ancora';
const lockedPaymentNote =
    'Importo e data non si modificano: il pagamento è collegato al movimento '
    'della banca.';
const changedByOtherText = 'Modificato da un altro membro';
const paymentGoneText = 'Il pagamento non c’è più.';
const paymentDateLabel = 'Data';
const expenseEntryLabel = 'Spesa di riferimento';
const noExpenseText = 'Nessuna';
const expenseSheetNote =
    'Facoltativa: ricorda a quale spesa si riferisce il pagamento. Il saldo '
    'non cambia.';
const noExpenseCandidates = 'Nessuna spesa divisa tra voi due.';
const linkExpenseLabel = 'Collega';
const chooseExpenseLabel = 'Scegli';
const sameAmountText = 'Stesso importo';

/// "Per la spesa 5 dic · Negozio di prova · 30,00 €?": the proposal of
/// C5 with one expense (it6-9a).
String expenseProposalText(String label) => 'Per la spesa $label?';

/// "2 spese con questo importo": the proposal with more expenses (it6-9c).
String expenseProposalsText(int count) => '$count spese con questo importo';
const deletePaymentLabel = 'Elimina';
const deletePaymentTitle = 'Eliminare il pagamento?';
const deletePaymentText =
    'Il saldo torna come prima. I movimenti collegati tornano da '
    'classificare.';

/// The snackbars after C5.
const paidSnack = 'Segnato come pagato';
const receivedSnack = 'Segnato come ricevuto';
const savedPaymentSnack = 'Pagamento salvato';
const deletedPaymentSnack = 'Pagamento eliminato';

/// "Proposto 47,30 €: puoi pagare meno (pagamento parziale)."
String proposedText(int cents) =>
    'Proposto ${Money(cents).format()}: puoi pagare meno (pagamento '
    'parziale).';

/// The link PayPal.Me of [name] with [cents] in euros:
/// `https://paypal.me/bruno/47.30EUR` (amount and currency after the name,
/// as the help of PayPal.Me says).
Uri paypalMeLink(String name, int cents) => Uri.parse(
  'https://paypal.me/$name/${cents ~/ 100}.'
  '${(cents % 100).toString().padLeft(2, '0')}EUR',
);

/// The text of a refusal of C5.
String paymentRefusalText(String? key) => switch (key) {
  'member_not_eligible' =>
    'Un membro non può avere un pagamento in questa data',
  'settlement_linked' => lockedPaymentNote,
  'not_found' => paymentGoneText,
  'expense_not_valid' => 'La spesa scelta non è più valida',
  _ => 'Non è stato possibile salvare. Riprova.',
};

/// C5 Pagamento: a sheet with a route (`/finance/summary/pay/:memberId`)
/// towards the member [memberId]. To pay (with PayPal.Me when they have
/// one, or "Segna come pagato"); with [received] "Pagamento da Bruno" and
/// "Segna come ricevuto"; with [settlementId] the change of a settlement of
/// the history, with "Elimina". Only with the network.
class PaymentSheet extends ConsumerStatefulWidget {
  const new({
    required this.memberId,
    this.received = false,
    this.settlementId,
    super.key,
  });

  final String memberId;
  final bool received;
  final String? settlementId;

  @override
  ConsumerState<PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<PaymentSheet> {
  /// The id of the settlement "Segna come pagato" makes: the same on one
  /// more try, so that it is not made twice.
  final String _newId = const Uuid().v4();

  late final AppLifecycleListener _lifecycle;

  TypedAmount? _amount;
  DateTime? _date;
  String? _expense;
  SummarySettlement? _settlement;
  bool _loading = false;
  bool _gone = false;
  bool _saving = false;
  String? _error;
  String? _notice;

  /// PayPal.Me was opened: back in the app the sheet asks whether the
  /// payment was made.
  bool _inPaypal = false;
  bool _askPaid = false;

  bool get _edit => widget.settlementId != null;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_inPaypal && mounted) {
          setState(() {
            _inPaypal = false;
            _askPaid = true;
          });
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(summaryControllerProvider).data == null) {
        unawaited(ref.read(summaryControllerProvider.notifier).refresh());
      }
      if (ref.read(financeControllerProvider).snapshot == null) {
        unawaited(ref.read(financeControllerProvider.notifier).refresh());
      }
      if (_edit) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// The settlement to change, as saved now.
  Future<void> _load({String? notice}) async {
    setState(() => _loading = true);
    try {
      final settlement = await ref
          .read(summaryRepositoryProvider)
          .readSettlement(widget.settlementId!);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _settlement = settlement;
        _gone = settlement == null;
        if (settlement != null) {
          _amount = TypedAmount.cents(settlement.cents);
          _date = settlement.settledOn;
          _expense = settlement.expenseLineId;
        }
        _notice = notice;
      });
    } on Object catch (error) {
      developer.log(
        'read settlement failed: ${remoteErrorCode(error)}',
        name: 'summary',
      );
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _failureText(error);
        });
      }
    }
  }

  static String _failureText(Object error) =>
      RemoteFailure.of(error) == RemoteFailure.connection
      ? needsConnectionText
      : paymentRefusalText(null);

  /// The payment of the plan this sheet is about, if there is one.
  int? _proposed(SummaryData data) {
    final me = data.memberId;
    for (final payment in data.plan) {
      final payer = widget.received ? widget.memberId : me;
      final payee = widget.received ? me : widget.memberId;
      if (payment.payerId == payer && payment.payeeId == payee) {
        return payment.cents;
      }
    }
    return null;
  }

  /// The first day a settlement of the two members can have.
  DateTime _firstDay(SummaryData data) {
    var first = data.householdStartDate;
    for (final id in [data.memberId, widget.memberId]) {
      final start = id == data.memberId
          ? data.memberStartDate
          : data.member(id)?.startDate;
      if (start != null && start.isAfter(first)) first = start;
    }
    return first;
  }

  Future<void> _pickDate(SummaryData data) async {
    final first = _firstDay(data);
    final last = data.today.isBefore(first) ? first : data.today;
    var initial = _date ?? data.today;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null && mounted) setState(() => _date = dateOnly(picked));
  }

  /// "Spesa di riferimento": "Nessuna" and the expenses of the two
  /// members, those of [proposed] first with "Stesso importo" (it6-9d).
  /// With [onChosen] the choice goes there (the proposal of a saved
  /// settlement, saved at once).
  Future<void> _pickExpense(
    String payerId,
    String payeeId, {
    List<CachedLine> proposed = const [],
    void Function(String id)? onChosen,
  }) async {
    final snapshot = ref.read(financeControllerProvider).snapshot;
    final same = {for (final line in proposed) line.id};
    final candidates = [
      ...proposed,
      if (snapshot != null)
        for (final line in expenseCandidates(snapshot, payerId, payeeId))
          if (!same.contains(line.id)) line,
    ];
    final chosen = await showDetailSheet<({String? id})>(
      context,
      (context) => _ExpenseSheet(
        candidates: candidates,
        selected: _expense,
        sameAmount: same,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _expense = chosen.id);
    if (chosen.id case final id? when onChosen != null) onChosen(id);
  }

  Future<void> _openPaypal(String name, int cents) async {
    setState(() {
      _inPaypal = true;
      _askPaid = false;
    });
    await ref.read(linkOpenerProvider)(paypalMeLink(name, cents));
  }

  /// Runs a write, then on success the numbers again, the sheet closes and
  /// [done] shows; a refusal stays in the sheet.
  Future<void> _write(
    Future<OpResult> Function(SummaryRepository repository) call, {
    required String done,
    bool cacheToo = false,
    Future<void> Function()? onConflict,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await call(ref.read(summaryRepositoryProvider));
      if (!mounted) return;
      if (result.saved) {
        unawaited(ref.read(summaryControllerProvider.notifier).refresh());
        if (cacheToo) {
          unawaited(ref.read(financeControllerProvider.notifier).refresh());
        }
        context.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(done), behavior: SnackBarBehavior.floating),
          );
        return;
      }
      setState(() => _saving = false);
      if (result.status == 'conflict' && onConflict != null) {
        await onConflict();
        return;
      }
      if (result.error == 'settlement_linked' && _edit) {
        await _load(notice: lockedPaymentNote);
        return;
      }
      setState(() => _error = paymentRefusalText(result.error));
    } on Object catch (error) {
      developer.log(
        'write settlement failed: ${remoteErrorCode(error)}',
        name: 'summary',
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _failureText(error);
        });
      }
    }
  }

  Future<void> _mark(SummaryData data, int cents, DateTime date) {
    final me = data.memberId;
    return _write(
      (repository) => repository.markSettlement(
        id: _newId,
        payerId: widget.received ? widget.memberId : me,
        payeeId: widget.received ? me : widget.memberId,
        cents: cents,
        settledOn: date,
        expenseLineId: _expense,
      ),
      done: widget.received ? receivedSnack : paidSnack,
    );
  }

  Future<void> _save(SummarySettlement settlement, int cents, DateTime date) =>
      _write(
        (repository) => repository.updateSettlement(
          id: settlement.id,
          version: settlement.version,
          cents: cents,
          settledOn: date,
          expenseLineId: _expense,
        ),
        done: savedPaymentSnack,
        onConflict: () => _load(notice: changedByOtherText),
      );

  Future<void> _delete(SummarySettlement settlement) async {
    final confirmed = await confirmDanger(
      context,
      title: deletePaymentTitle,
      text: deletePaymentText,
      action: deletePaymentLabel,
    );
    if (!confirmed || !mounted) return;
    await _write(
      (repository) => repository.cancelSettlement(
        id: settlement.id,
        version: settlement.version,
      ),
      done: deletedPaymentSnack,
      cacheToo: true,
      onConflict: () => _load(notice: changedByOtherText),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(summaryControllerProvider);
    final finance = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final data = state.data;
    if (data == null || (_edit && _settlement == null && !_gone)) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Center(
            child: _error != null && !_loading
                ? Text(_error!)
                : const CircularProgressIndicator(),
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final member = data.member(widget.memberId);
    final name = memberName(data, widget.memberId);
    final settlement = _settlement;
    final paid = settlement == null
        ? !widget.received
        : settlement.payerId == data.memberId;
    final locked = settlement?.linked ?? false;
    final proposed = _edit ? null : _proposed(data);
    final amount = _amount ??= TypedAmount.cents(proposed ?? 0);
    final date = _date ?? data.today;
    final cents = amount.value;
    final paypalMe = paid && !_edit ? member?.paypalMe : null;
    final online = state.online;
    final ready = online && !_saving && cents > 0 && member != null;
    final payerId = paid ? data.memberId : widget.memberId;
    final payeeId = paid ? widget.memberId : data.memberId;
    final proposals = finance == null || _expense != null || _gone || _askPaid
        ? const <CachedLine>[]
        : proposedExpenses(
            finance,
            payerId: payerId,
            payeeId: payeeId,
            cents: cents,
            settledOn: date,
            settlementId: settlement?.id,
          );

    /// The proposal confirmed: in a new payment it is only chosen, in a
    /// saved one it is saved at once with the rest of the sheet (it6-9a).
    void confirm(String id) {
      setState(() => _expense = id);
      if (settlement != null && ready) {
        unawaited(_save(settlement, cents, date));
      }
    }

    final title = _edit || widget.received
        ? (paid ? 'Pagamento a $name' : 'Pagamento da $name')
        : name;
    final subtitle = switch (settlement) {
      final settlement? =>
        settlement.linked ? linkedSettlementText : manualSettlementText,
      null when widget.received => null,
      null => paypalMe != null ? 'paypal.me/$paypalMe' : noPaypalMeText,
    };

    Widget message(String text, {bool error = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Icon(
          error ? Symbols.error_rounded : Symbols.info_rounded,
          size: AppSizes.iconSmall,
          color: error ? scheme.error : variant,
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: error ? scheme.error : variant,
            ),
          ),
        ),
      ],
    );

    final big = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
    );
    final buttons = <Widget>[
      if (_gone)
        const SizedBox.shrink()
      else if (_askPaid) ...[
        Text(
          paypalReturnQuestion,
          style: theme.textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        FilledButton(
          style: big,
          onPressed: ready ? () => unawaited(_mark(data, cents, date)) : null,
          child: const Text(paypalReturnYes),
        ),
        TextButton(
          onPressed: _saving ? null : () => setState(() => _askPaid = false),
          child: const Text(paypalReturnNo),
        ),
      ] else if (settlement != null) ...[
        FilledButton(
          style: big,
          onPressed: ready
              ? () => unawaited(_save(settlement, cents, date))
              : null,
          child: const Text(saveLabel),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          onPressed: online && !_saving
              ? () => unawaited(_delete(settlement))
              : null,
          child: const Text(deletePaymentLabel),
        ),
      ] else if (paypalMe != null) ...[
        FilledButton(
          style: big,
          onPressed: ready
              ? () => unawaited(_openPaypal(paypalMe, cents))
              : null,
          child: const Text(payWithPaypalLabel),
        ),
        FilledButton.tonal(
          style: big.merge(context.buttonStyles.tonal),
          onPressed: ready ? () => unawaited(_mark(data, cents, date)) : null,
          child: const Text(markPaidLabel),
        ),
      ] else
        FilledButton(
          style: big,
          onPressed: ready ? () => unawaited(_mark(data, cents, date)) : null,
          child: Text(widget.received ? markReceivedLabel : markPaidLabel),
        ),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            Row(
              spacing: AppSpacing.sm,
              children: [
                AccountPhoto(
                  name: name,
                  url: member?.avatarUrl,
                  size: AppSizes.listAvatar,
                ),
                Expanded(child: SheetTitle(title, subtitle: subtitle)),
              ],
            ),
            if (_gone)
              message(paymentGoneText)
            else ...[
              Center(
                child: Semantics(
                  liveRegion: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpacing.xs,
                    children: [
                      if (locked) Icon(Symbols.lock_rounded, color: variant),
                      Text(
                        Money(cents).format(),
                        style: theme.textTheme.headlineMedium?.amount,
                      ),
                    ],
                  ),
                ),
              ),
              if (proposed != null && !widget.received)
                Text(
                  proposedText(proposed),
                  style: theme.textTheme.bodySmall?.copyWith(color: variant),
                  textAlign: TextAlign.center,
                ),
              EntryGroup(
                children: [
                  DetailEntry(
                    icon: locked
                        ? Symbols.lock_rounded
                        : Symbols.calendar_today_rounded,
                    title: paymentDateLabel,
                    value: dayMonthYear(date),
                    onTap: locked || _saving || _askPaid
                        ? null
                        : () => unawaited(_pickDate(data)),
                  ),
                  DetailEntry(
                    icon: Symbols.receipt_long_rounded,
                    title: expenseEntryLabel,
                    value: switch (expenseLine(finance, _expense)) {
                      final line? => expenseLabel(line),
                      null => noExpenseText,
                    },
                    onTap: _saving || _askPaid
                        ? null
                        : () => unawaited(
                            _pickExpense(payerId, payeeId, proposed: proposals),
                          ),
                  ),
                ],
              ),
              if (proposals.isNotEmpty)
                _ExpenseProposal(
                  text: proposals.length == 1
                      ? expenseProposalText(expenseLabel(proposals.single))
                      : expenseProposalsText(proposals.length),
                  action: proposals.length == 1
                      ? linkExpenseLabel
                      : chooseExpenseLabel,
                  onPressed: _saving || (settlement != null && !ready)
                      ? null
                      : proposals.length == 1
                      ? () => confirm(proposals.single.id)
                      : () => unawaited(
                          _pickExpense(
                            payerId,
                            payeeId,
                            proposed: proposals,
                            onChosen: settlement == null ? null : confirm,
                          ),
                        ),
                ),
              if (!locked && !_askPaid)
                Center(
                  child: SizedBox(
                    width: 280,
                    child: NumericKeypad(
                      onDigit: (digit) =>
                          setState(() => _amount = amount.digit(digit)),
                      onDecimalSeparator: amount.hasSeparator
                          ? null
                          : () => setState(() => _amount = amount.separator()),
                      onBackspace: amount.text.isEmpty
                          ? null
                          : () => setState(() => _amount = amount.backspace()),
                    ),
                  ),
                ),
              if (locked) message(lockedPaymentNote),
            ],
            if (_notice case final notice? when notice != lockedPaymentNote)
              message(notice),
            if (_error case final error?) message(error, error: true),
            if (!online) message(needsConnectionText),
            ...buttons,
          ],
        ),
      ),
    );
  }
}

/// The choice of the expense of a settlement: the expenses of the two
/// members, the most recent first, and "Nessuna".
class _ExpenseSheet extends StatelessWidget {
  const new({
    required this.candidates,
    required this.selected,
    this.sameAmount = const {},
  });

  final List<CachedLine> candidates;
  final String? selected;

  /// The expenses with the share equal to the payment: "Stesso importo".
  final Set<String> sameAmount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget option(String? id, String text, {String? note}) {
      final on = id == selected;
      return Semantics(
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: ListTile(
          leading: Icon(
            on
                ? Symbols.radio_button_checked_rounded
                : Symbols.radio_button_unchecked_rounded,
          ),
          title: Text(text),
          subtitle: note == null ? null : Text(note),
          onTap: () => Navigator.of(context).pop<({String? id})>((id: id)),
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
              child: SheetTitle(expenseEntryLabel, subtitle: expenseSheetNote),
            ),
            const SizedBox(height: AppSpacing.sm),
            option(null, noExpenseText),
            for (final line in candidates)
              option(
                line.id,
                expenseLabel(line),
                note: sameAmount.contains(line.id) ? sameAmountText : null,
              ),
            if (candidates.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  noExpenseCandidates,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The proposal of the expense under "Spesa di riferimento" (it6-9a,
/// it6-9c): the text and one action, "Collega" or "Scegli".
class _ExpenseProposal extends StatelessWidget {
  const new({required this.text, required this.action, this.onPressed});

  final String text;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    return Row(
      spacing: AppSpacing.xs,
      children: [
        Icon(
          Symbols.lightbulb_rounded,
          size: AppSizes.iconSmall,
          color: variant,
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: variant),
          ),
        ),
        TextButton(onPressed: onPressed, child: Text(action)),
      ],
    );
  }
}
