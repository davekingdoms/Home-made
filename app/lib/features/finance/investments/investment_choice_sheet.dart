import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/movement_link.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the choice of the investment from E1
/// (`docs/spec/investimenti.md`, section 4).
const investmentChoiceTitle = 'Investimento';
const noInvestmentNote = 'Resta un Risparmio senza investimento';
const continueWithBuyLabel = "Continua con l'acquisto";
const continueWithSellLabel = 'Continua con la vendita';
const closeChoiceLabel = 'Fatto';

/// "Collega l'acquisto del 10 feb".
String linkExistingLabel(InvestmentOperation operation) =>
    "Collega ${operation.kind == OperationKind.buy ? "l'acquisto" : 'la '
              'vendita'} "
    '${ofDay(operation.date)}';

/// The investment chosen, and its operation already there that the
/// movement can be: null to enter a new one.
typedef InvestmentChoice = ({
  Investment investment,
  InvestmentOperation? operation,
});

/// The operation of [investmentId] without a movement that [movement] can
/// be, the nearest: same amount, and a day from 10 before to 5 after. So a
/// purchase already entered is not entered twice.
InvestmentOperation? operationWaiting(
  InvestmentsData data,
  String investmentId,
  OperationKind kind,
  int cents,
  MovementCandidate movement,
) {
  // In UTC every day has 24 hours, also when the clocks change.
  DateTime day(DateTime date) => DateTime.utc(date.year, date.month, date.day);
  int after(InvestmentOperation one) =>
      day(movement.date).difference(day(one.date)).inDays;
  final waiting = [
    for (final one in data.operationsOf(investmentId))
      if (one.kind == kind &&
          one.lineId == null &&
          one.amountCents == cents &&
          after(one) >= -5 &&
          after(one) <= 10)
        one,
  ]..sort((a, b) => after(a).abs().compareTo(after(b).abs()));
  return waiting.firstOrNull;
}

/// "Investimento" of E1: the one the saving [movement] of [cents] goes to,
/// or comes from with [kind] `sell`. Null for "Nessuno" or when closed.
Future<InvestmentChoice?> showInvestmentChoice(
  BuildContext context, {
  required InvestmentsData data,
  required OperationKind kind,
  required int cents,
  required MovementCandidate movement,
}) => showDetailSheet<InvestmentChoice>(
  context,
  (_) => _InvestmentChoiceSheet(
    data: data,
    kind: kind,
    cents: cents,
    movement: movement,
  ),
);

/// The investments [movement] of [cents] can be an operation of [kind] of:
/// one sold entirely only with the sale already entered.
List<Investment> investmentsFor(
  InvestmentsData data,
  OperationKind kind,
  int cents,
  MovementCandidate movement,
) => [
  for (final one in data.active)
    if (kind == OperationKind.buy ||
        one.shares > 0 ||
        operationWaiting(data, one.id, kind, cents, movement) != null)
      one,
];

class _InvestmentChoiceSheet extends StatefulWidget {
  const new({
    required this.data,
    required this.kind,
    required this.cents,
    required this.movement,
  });

  final InvestmentsData data;
  final OperationKind kind;
  final int cents;
  final MovementCandidate movement;

  @override
  State<_InvestmentChoiceSheet> createState() => _InvestmentChoiceSheetState();
}

class _InvestmentChoiceSheetState extends State<_InvestmentChoiceSheet> {
  late final List<Investment> _investments = investmentsFor(
    widget.data,
    widget.kind,
    widget.cents,
    widget.movement,
  );

  /// Null for "Nessuno".
  late Investment? _selected = _investments.first;

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final selected = _selected;
    final operation = selected == null
        ? null
        : operationWaiting(
            widget.data,
            selected.id,
            kind,
            widget.cents,
            widget.movement,
          );
    return InvestmentSheet(
      children: [
        SheetTitle(
          investmentChoiceTitle,
          subtitle:
              '${movementTitle(kind, widget.movement.date)} · '
              '${movementText(null, kind, widget.cents, null)}',
        ),
        EntryGroup(
          children: [
            for (final one in _investments)
              RadioRow(
                title: one.name,
                subtitle: '${MicroNumber(one.shares).asShares} quote',
                selected: one.id == selected?.id,
                onTap: () => setState(() => _selected = one),
              ),
            RadioRow(
              title: noMovementChoice,
              subtitle: noInvestmentNote,
              selected: selected == null,
              onTap: () => setState(() => _selected = null),
            ),
          ],
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            selected == null
                ? null
                : (investment: selected, operation: operation),
          ),
          child: Text(
            selected == null
                ? closeChoiceLabel
                : operation != null
                ? linkExistingLabel(operation)
                : kind == OperationKind.buy
                ? continueWithBuyLabel
                : continueWithSellLabel,
          ),
        ),
      ],
    );
  }
}
