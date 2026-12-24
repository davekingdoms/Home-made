import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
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
const sellNote = "Il rientro del capitale non è un'entrata.";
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
class OperationSheet extends ConsumerStatefulWidget {
  const new({
    required this.investment,
    required this.kind,
    this.operation,
    super.key,
  });

  final Investment investment;
  final OperationKind kind;

  /// Null for a new one.
  final InvestmentOperation? operation;

  @override
  ConsumerState<OperationSheet> createState() => _OperationSheetState();
}

class _OperationSheetState extends ConsumerState<OperationSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late DateTime _date = widget.operation?.date ?? _today;

  /// The same id when the save goes again: never two operations.
  late final String _id = widget.operation?.id ?? const Uuid().v4();

  late final _amount = TextEditingController(
    text: switch (widget.operation) {
      final operation? => typedCents(operation.amountCents),
      null => '',
    },
  );
  late final _fees = TextEditingController(
    text: switch (widget.operation?.feesCents) {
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
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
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
      version: widget.operation?.version ?? 1,
    );
    await _send(
      () => ref
          .read(investmentsControllerProvider.notifier)
          .saveOperation(
            operation,
            isNew: widget.operation == null,
            price: MicroNumber.tryParse(_price.text),
          ),
    );
  }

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
            (repository) => repository.deleteOperation(
              id: operation.id,
              version: operation.version,
            ),
          ),
    );
  }

  Future<void> _send(Future<SaveOutcome> Function() change) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await change();
    if (!mounted) return;
    if (outcome.saved) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = investmentRefusal(outcome);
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
              _error = null;
            }),
    );
    return InvestmentSheet(
      children: [
        SheetTitle(operationTitle(kind), subtitle: widget.investment.name),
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
              onChanged: _changed,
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
          onChanged: _changed,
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
          onChanged: _changed,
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
        onChanged: _changed,
      ),
      if (cost != null) ...[
        ValueLine(soldCostLabel, Money(cost).format()),
        if (cents != null) ValueLine(realizedLabel, signedAmount(cents - cost)),
        ValueLine(
          sharesAfterLabel,
          MicroNumber(held - shares!.micros).asShares,
        ),
      ],
      const InvestmentNote(sellNote),
    ];
  }
}
