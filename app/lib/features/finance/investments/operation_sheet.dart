import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/movement_link.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the sheets of the operations (`docs/spec/investimenti.md`).
const buyTitle = 'Acquisto';
const sellTitle = 'Vendita';
const incomeTitle = 'Cedola';
const openingTitle = 'Posizione iniziale';
const paidLabel = 'Pagato in tutto';
const feesLabel = 'Di cui commissioni';
const dayLabel = 'Data';
const priceLabel = 'Prezzo';
const sharesLabel = 'Quote';
const computedSuffix = 'calcolate';
const soldSharesLabel = 'Quote vendute';
const allSharesLabel = 'Tutte';
const receivedLabel = 'Incassato, al netto di tasse e commissioni';
const incomeLabel = 'Importo netto';
const totalCostLabel = 'Costo totale';
const sharesAfterLabel = 'Quote dopo';
const averageAfterLabel = 'Prezzo medio dopo';
const soldCostLabel = 'Costo delle quote vendute';
const realizedLabel = 'Guadagno realizzato';
const missingSharesNote =
    'Senza le quote il versamento conta per quanto hai pagato. Puoi '
    'aggiungerle dopo.';
const sellNote =
    "Quando arriva l'accredito, l'app ti propone di collegarlo. Il rientro "
    "del capitale non è un'entrata.";
const linkedSellNote =
    "L'accredito diventa Risparmio: il rientro del capitale non è "
    "un'entrata.";
const linkedBuyNote =
    "L'addebito diventa Risparmio: non conta nelle spese. Puoi scollegarlo "
    'quando vuoi.';
const completePaymentTitle = 'Completa il versamento';
const completePurchaseTitle = "Completa l'acquisto";
const confirmSharesLabel = 'Conferma le quote';
const estimatedSuffix = 'stimate';
const estimateNote =
    "Le quote sono calcolate sull'ultimo prezzo vicino al versamento. Quelle "
    'esatte sono nella conferma della banca: correggile se sono diverse.';
const exactSharesNote =
    'Le quote esatte sono nella conferma della banca. Con il prezzo le '
    'calcola l’app.';
const incomeNote = 'Una cedola non entra nel guadagno del fondo.';
const deleteOperationLabel = 'Elimina';
const deleteOperationQuestion = "Eliminare l'operazione?";
const deleteOperationText = 'Quote, costo e guadagno si ricalcolano.';

String operationTitle(OperationKind kind) => switch (kind) {
  OperationKind.opening => openingTitle,
  OperationKind.buy => buyTitle,
  OperationKind.sell => sellTitle,
  OperationKind.income => incomeTitle,
};

/// "Salva l'acquisto".
String saveOperationLabel(OperationKind kind) => switch (kind) {
  OperationKind.opening => 'Salva',
  OperationKind.buy => "Salva l'acquisto",
  OperationKind.sell => 'Salva la vendita',
  OperationKind.income => 'Salva la cedola',
};

/// Acquisto, Vendita, Cedola or the opening position of [investment]: a new
/// one, or [operation] to change or delete. It pops true when something was
/// saved. The numbers under the fields are a preview, the database computes
/// the ones that stay.
///
/// A new one looks for its movement as soon as there is an amount, and
/// shows it on top. It can come with a [movement] and its [cents], from E1,
/// or from a [payment] of a savings plan. With [completing] only the shares
/// of [operation] are asked.
class OperationSheet extends ConsumerStatefulWidget {
  const new({
    required this.investment,
    required this.kind,
    this.operation,
    this.movement,
    this.cents,
    this.payment,
    this.completing = false,
    super.key,
  });

  final Investment investment;
  final OperationKind kind;

  /// Null for a new one.
  final InvestmentOperation? operation;

  /// The movement a new one starts from.
  final MovementCandidate? movement;

  /// The amount of [movement], positive.
  final int? cents;

  /// The payment a new purchase is.
  final PlanPayment? payment;
  final bool completing;

  @override
  ConsumerState<OperationSheet> createState() => _OperationSheetState();
}

class _OperationSheetState extends ConsumerState<OperationSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late final DateTime _firstDate =
      widget.operation?.date ??
      widget.movement?.date ??
      widget.payment?.dueDate ??
      _today;

  /// The day chosen, or the one of [_movement], or [_firstDate].
  late DateTime _date = _firstDate;

  /// The version to change: another one once the changes are saved.
  late int _version = widget.operation?.version ?? 1;

  /// The same id when the save goes again: never two operations.
  late final String _id = widget.operation?.id ?? const Uuid().v4();

  late final _amount = TextEditingController(
    text: switch (widget.operation?.amountCents ??
        widget.cents ??
        widget.payment?.amountCents) {
      final cents? => typedCents(cents),
      null => '',
    },
  );
  late final _fees = TextEditingController(
    text: switch (widget.operation?.feesCents ?? widget.payment?.feesCents) {
      null || 0 => '',
      final fees => typedCents(fees),
    },
  );
  final _price = TextEditingController();
  late final _shares = TextEditingController(
    text: widget.operation?.shares?.typed(MicroNumber.shareDecimals) ?? '',
  );

  /// Whether the shares come from the price: until they are typed.
  bool _computed = false;

  /// Whether [_price] was typed: an estimate uses the price of another day.
  bool _priceTyped = false;
  bool _saving = false;
  String? _error;

  /// The movements found, and the one to link with the save.
  late List<MovementCandidate> _candidates = [?widget.movement];
  late MovementCandidate? _movement = widget.movement;

  /// "Nessuno": the app does not propose a movement again.
  bool _dismissed = false;
  bool _dateChosen = false;
  Timer? _searchTimer;
  int _searches = 0;

  /// The wait after the last key before looking for the movement.
  static const _searchWait = Duration(milliseconds: 400);

  @override
  void initState() {
    super.initState();
    final operation = widget.operation;
    if (widget.completing && operation != null) {
      _estimate(operation);
    } else if (operation?.lineId == null && widget.movement == null) {
      _search();
    }
  }

  /// The shares of a purchase without them, from the price nearest to its
  /// day.
  void _estimate(InvestmentOperation operation) {
    final data = ref.read(investmentsControllerProvider).data;
    final shares = data?.open[operation.id]?.estimatedShares;
    if (data == null || shares == null) return;
    int distance(InvestmentPrice price) =>
        price.date.difference(operation.date).inHours.abs();
    final prices = data.pricesOf(operation.investmentId)
      ..sort((a, b) => distance(a).compareTo(distance(b)));
    if (prices.isEmpty) return;
    _price.text = prices.first.price.typed(MicroNumber.priceDecimals);
    // To the thousandth, as when the price is typed.
    _shares.text = MicroNumber((shares.micros + 500) ~/ 1000 * 1000)
        .typed(MicroNumber.shareDecimals);
    _computed = true;
  }

  /// Looks for the movement of what is typed, a moment after the last key.
  void _search() {
    _searchTimer?.cancel();
    final search = ++_searches;
    final cents = _cents;
    if (widget.kind == OperationKind.opening || cents == null || cents == 0) {
      _candidates = const [];
      _movement = null;
      return;
    }
    _searchTimer = Timer(_searchWait, () async {
      final found = await ref
          .read(investmentsControllerProvider.notifier)
          .candidates(
            kind: widget.kind,
            amountCents: cents,
            // Not around the day of the movement found before.
            date: _dateChosen ? _date : _firstDate,
          );
      if (!mounted || search != _searches) return;
      setState(() {
        _candidates = found;
        if (widget.operation != null || _dismissed) return;
        _choose(
          found.where((one) => one.lineId == _movement?.lineId).firstOrNull ??
              found.firstOrNull,
        );
      });
    });
  }

  /// [movement] goes with the save, and gives its day when none was chosen.
  void _choose(MovementCandidate? movement) {
    _movement = movement;
    _dismissed = movement == null && _candidates.isNotEmpty;
    if (!_dateChosen) _date = movement?.date ?? _firstDate;
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _amount.dispose();
    _fees.dispose();
    _price.dispose();
    _shares.dispose();
    super.dispose();
  }

  int? get _cents => tryParseCents(_amount.text);

  /// Null when the fees are not an amount.
  int? get _feeCents => _fees.text.isEmpty ? 0 : tryParseCents(_fees.text);
  MicroNumber? get _quantity => MicroNumber.tryParse(_shares.text);

  bool get _valid {
    final cents = _cents;
    final fees = _feeCents;
    if (cents == null || fees == null) return false;
    return switch (widget.kind) {
      OperationKind.opening || OperationKind.sell => _quantity != null,
      OperationKind.buy =>
        cents > 0 &&
            fees <= cents &&
            (_shares.text.isEmpty || _quantity != null),
      OperationKind.income => cents > 0,
    };
  }

  /// The amount changed: another movement can be the one.
  void _amountChanged(String text) {
    if (widget.operation == null) {
      // The movement found had the amount of before.
      _candidates = const [];
      _choose(null);
      _search();
    }
    _changed(text);
  }

  void _priceChanged(String text) {
    _priceTyped = true;
    _changed(text);
  }

  /// A field changed: the shares follow the price unless they were typed.
  void _changed(String _) => setState(() {
    _error = null;
    if (widget.kind != OperationKind.buy) return;
    if (_shares.text.isNotEmpty && !_computed) return;
    final price = MicroNumber.tryParse(_price.text);
    final shares = price == null
        ? null
        : MicroNumber.sharesFor((_cents ?? 0) - (_feeCents ?? 0), price);
    _shares.text = shares?.typed(MicroNumber.shareDecimals) ?? '';
    _computed = shares != null;
  });

  void _sharesTyped(String _) => setState(() {
    _error = null;
    _computed = false;
  });

  Future<void> _save() async {
    final operation = InvestmentOperation(
      id: _id,
      investmentId: widget.investment.id,
      kind: widget.kind,
      date: _date,
      shares: widget.kind == OperationKind.income ? null : _quantity,
      amountCents: _cents!,
      feesCents: _feeCents!,
      lineId: _movement?.lineId,
      planId: widget.payment?.planId,
      planDueDate: widget.payment?.dueDate,
      version: _version,
    );
    await _send(
      () => ref
          .read(investmentsControllerProvider.notifier)
          .saveOperation(
            operation,
            isNew: widget.operation == null,
            price: _priceTyped ? MicroNumber.tryParse(_price.text) : null,
            linkDismissed: _dismissed,
          ),
    );
  }

  /// "Cambia" of the movement of a new one: another one, or none.
  Future<void> _changeMovement() async {
    final choice = await showMovementPicker(
      context,
      kind: widget.kind,
      cents: _cents!,
      candidates: _candidates,
      selected: _movement,
      withNone: true,
    );
    if (choice == null || !mounted) return;
    setState(() => _choose(choice.movement));
  }

  /// "Collega" of one saved: the only movement found, or the one chosen.
  Future<void> _link(InvestmentOperation operation) async {
    final movement = _candidates.length == 1
        ? _candidates.single
        : (await showMovementPicker(
            context,
            kind: widget.kind,
            cents: operation.amountCents,
            candidates: _candidates,
          ))?.movement;
    if (movement == null || !mounted) return;
    await _send(
      () => _afterChanges(
        operation,
        (saved) => linkOperation(ref, saved, movement),
      ),
    );
  }

  /// An automatic one goes away: there is nothing to save before.
  Future<void> _unlink(InvestmentOperation operation) => _send(
    () => operation.automatic
        ? unlinkOperation(context, ref, operation)
        : _afterChanges(
            operation,
            (saved) => unlinkOperation(context, ref, saved),
          ),
  );

  /// Runs [action] after saving what was typed for [operation]: it closes
  /// the sheet.
  Future<SaveOutcome?> _afterChanges(
    InvestmentOperation operation,
    Future<SaveOutcome?> Function(InvestmentOperation saved) action,
  ) async {
    final typed = InvestmentOperation(
      id: operation.id,
      investmentId: operation.investmentId,
      kind: operation.kind,
      date: _date,
      shares: _quantity,
      amountCents: _cents ?? 0,
      feesCents: _feeCents ?? 0,
      version: _version,
    );
    final changed =
        _priceTyped ||
        typed.date != operation.date ||
        typed.shares != operation.shares && !_computed ||
        typed.amountCents != operation.amountCents ||
        typed.feesCents != operation.feesCents;
    if (!changed) return await action(operation.at(_version));
    final outcome = await _controller.saveOperation(
      typed,
      isNew: false,
      price: _priceTyped ? MicroNumber.tryParse(_price.text) : null,
    );
    if (!outcome.saved || !mounted) return outcome;
    final saved = ref
        .read(investmentsControllerProvider)
        .data
        ?.operations
        .where((one) => one.id == operation.id)
        .firstOrNull;
    if (saved == null) return outcome;
    _version = saved.version;
    return await action(saved);
  }

  InvestmentsController get _controller =>
      ref.read(investmentsControllerProvider.notifier);

  Future<void> _delete(InvestmentOperation operation) async {
    final sure = await confirmDanger(
      context,
      title: deleteOperationQuestion,
      text: deleteOperationText,
      action: deleteOperationLabel,
    );
    if (!sure || !mounted) return;
    await _send(
      () => ref
          .read(investmentsControllerProvider.notifier)
          .save(
            movements: operation.lineId != null,
            (repository) => repository.deleteOperation(
              id: operation.id,
              version: operation.version,
            ),
          ),
    );
  }

  /// Runs [change]; null when it was given up.
  Future<void> _send(Future<SaveOutcome?> Function() change) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await change();
    if (!mounted) return;
    if (outcome?.saved ?? false) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = outcome == null ? null : investmentRefusal(outcome);
    });
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final operation = widget.operation;
    final day = DayField(
      label: dayLabel,
      date: _date,
      today: _today,
      onChanged: _saving
          ? null
          : (date) => setState(() {
              _date = date;
              _dateChosen = true;
              _error = null;
              // Another day has other movements around it.
              if (operation == null && widget.movement == null) _search();
            }),
    );
    if (widget.completing && operation != null) return _complete(operation);
    return InvestmentSheet(
      children: [
        SheetTitle(operationTitle(kind), subtitle: widget.investment.name),
        ?_movementField(),
        ...switch (kind) {
          OperationKind.buy => _buy(day),
          OperationKind.sell => _sell(day),
          OperationKind.opening => [
            day,
            NumberField(
              controller: _shares,
              label: sharesLabel,
              decimals: 6,
              onChanged: _sharesTyped,
            ),
            NumberField(
              controller: _amount,
              label: totalCostLabel,
              decimals: 2,
              euros: true,
              onChanged: _changed,
            ),
          ],
          OperationKind.income => [
            day,
            NumberField(
              controller: _amount,
              label: incomeLabel,
              decimals: 2,
              euros: true,
              enabled: !_amountLocked,
              onChanged: _amountChanged,
            ),
            const InvestmentNote(incomeNote),
          ],
        },
        if (_error case final error?) SheetError(error),
        FilledButton(
          onPressed: _valid && !_saving ? () => unawaited(_save()) : null,
          child: Text(saveOperationLabel(kind)),
        ),
        if (operation != null)
          TextButton(
            onPressed: _saving ? null : () => unawaited(_delete(operation)),
            child: const Text(deleteOperationLabel),
          ),
      ],
    );
  }

  /// The movement and the amount are the same: to change one, "Scollega" or
  /// "Nessuno" first.
  bool get _amountLocked =>
      widget.operation?.lineId != null ||
      (widget.movement != null && _movement == widget.movement);

  /// The movement linked, or the one found; null without any.
  Widget? _movementField() {
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final kind = widget.kind;
    final operation = widget.operation;
    if (operation?.lineId case final lineId?) {
      final movement = movementOfLine(snapshot, lineId);
      return MovementField(
        title: movementTitle(kind, movement?.date ?? operation!.date),
        text: movementText(
          snapshot,
          kind,
          operation!.amountCents,
          movement?.transactionId,
        ),
        actionLabel: unlinkLabel,
        onAction: _saving || !_valid
            ? null
            : () => unawaited(_unlink(operation)),
      );
    }
    if (_candidates.isEmpty) return null;
    final shown = _movement ?? (operation == null ? null : _candidates.first);
    final many = operation != null && _candidates.length > 1;
    return MovementField(
      linked: shown != null,
      title: shown == null
          ? noMovementText
          : many
          ? candidatesText(_candidates.length)
          : movementTitle(kind, shown.date),
      text: shown == null
          ? null
          : movementText(
              snapshot,
              kind,
              operation?.amountCents ?? _cents ?? 0,
              many ? null : shown.transactionId,
            ),
      actionLabel: operation == null
          ? changeLabel
          : many
          ? chooseLabel
          : linkLabel,
      onAction: _saving
          ? null
          : operation == null
          ? () => unawaited(_changeMovement())
          // The link saves the fields too.
          : _valid
          ? () => unawaited(_link(operation))
          : null,
    );
  }

  /// "Completa il versamento": the shares of [operation], estimated.
  Widget _complete(InvestmentOperation operation) => InvestmentSheet(
    children: [
      SheetTitle(
        operation.planId == null ? completePurchaseTitle : completePaymentTitle,
        subtitle: widget.investment.name,
      ),
      ?_movementField(),
      FieldPair(
        NumberField(
          controller: _price,
          label: priceLabel,
          decimals: 6,
          euros: true,
          onChanged: _priceChanged,
        ),
        NumberField(
          controller: _shares,
          label: sharesLabel,
          decimals: 6,
          suffix: _computed ? estimatedSuffix : null,
          onChanged: _sharesTyped,
        ),
      ),
      InvestmentNote(_computed ? estimateNote : exactSharesNote),
      if (_error case final error?) SheetError(error),
      FilledButton(
        onPressed: _quantity != null && !_saving
            ? () => unawaited(_save())
            : null,
        child: const Text(confirmSharesLabel),
      ),
    ],
  );

  List<Widget> _buy(Widget day) {
    final shares = _quantity;
    final cents = _cents;
    final investment = widget.investment;
    // Only for a new one: a change would count its own shares twice.
    final preview = widget.operation == null && shares != null && cents != null;
    final after = preview
        ? MicroNumber(investment.shares + shares.micros)
        : null;
    return [
      FieldPair(
        NumberField(
          controller: _amount,
          label: paidLabel,
          decimals: 2,
          euros: true,
          enabled: !_amountLocked,
          onChanged: _amountChanged,
        ),
        NumberField(
          controller: _fees,
          label: feesLabel,
          decimals: 2,
          euros: true,
          onChanged: _changed,
        ),
      ),
      day,
      FieldPair(
        NumberField(
          controller: _price,
          label: priceLabel,
          decimals: 6,
          euros: true,
          onChanged: _priceChanged,
        ),
        NumberField(
          controller: _shares,
          label: sharesLabel,
          decimals: 6,
          suffix: _computed ? computedSuffix : null,
          onChanged: _sharesTyped,
        ),
      ),
      if (after != null) ...[
        ValueLine(sharesAfterLabel, after.asShares),
        if (MicroNumber.priceFor(
              investment.costCents - investment.pendingCents + cents!,
              after,
            )
            case final average?)
          ValueLine(averageAfterLabel, average.asAveragePrice),
      ],
      if (_movement != null) const InvestmentNote(linkedBuyNote),
      if (_shares.text.isEmpty) const InvestmentNote(missingSharesNote),
    ];
  }

  List<Widget> _sell(Widget day) {
    final investment = widget.investment;
    final held = investment.shares;
    final shares = _quantity;
    final cents = _cents;
    final isNew = widget.operation == null;
    final fits = isNew && shares != null && shares.micros <= held;
    final cost = !fits
        ? null
        : ((BigInt.from(investment.costCents - investment.pendingCents) *
                          BigInt.from(shares.micros) *
                          BigInt.two +
                      BigInt.from(held)) ~/
                  (BigInt.from(held) * BigInt.two))
              .toInt();
    return [
      day,
      Row(
        spacing: AppSpacing.sm,
        children: [
          Expanded(
            child: NumberField(
              controller: _shares,
              label: soldSharesLabel,
              decimals: 6,
              onChanged: _sharesTyped,
            ),
          ),
          if (isNew && held > 0)
            TextButton(
              onPressed: () {
                _shares.text = MicroNumber(held)
                    .typed(MicroNumber.shareDecimals);
                _sharesTyped('');
              },
              child: const Text(allSharesLabel),
            ),
        ],
      ),
      NumberField(
        controller: _amount,
        label: receivedLabel,
        decimals: 2,
        euros: true,
        enabled: !_amountLocked,
        onChanged: _amountChanged,
      ),
      if (cost != null) ...[
        ValueLine(soldCostLabel, Money(cost).format()),
        if (cents != null) ValueLine(realizedLabel, signedAmount(cents - cost)),
        ValueLine(
          sharesAfterLabel,
          MicroNumber(held - shares!.micros).asShares,
        ),
      ],
      if (isNew) InvestmentNote(_movement == null ? sellNote : linkedSellNote),
    ];
  }
}
