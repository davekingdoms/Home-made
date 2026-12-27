import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the links between the operations and the movements
/// (`docs/spec/investimenti.md`, section 4).
const linkLabel = 'Collega';
const chooseLabel = 'Scegli';
const changeLabel = 'Cambia';
const unlinkLabel = 'Scollega';
const refuseLabel = 'No';
const noMovementText = 'Nessun movimento collegato';
const noMovementChoice = 'Nessuno';
const noMovementNote = "L'app non te ne propone altri per questa operazione";
const pickMovementTitle = 'Scegli il movimento';
const linkedSnack = 'Movimento collegato';
const unlinkedSnack = 'Movimento scollegato';
const unlinkAutomaticQuestion = 'Scollegare il versamento?';
const unlinkAutomaticText =
    "L'acquisto si elimina e il movimento torna da classificare. L'app non "
    'lo collega più da sola.';

/// "Addebito del 10 feb", "Accredito dell'11 feb".
String movementTitle(OperationKind kind, DateTime date) =>
    '${kind == OperationKind.buy ? 'Addebito' : 'Accredito'} ${ofDay(date)}';

/// "−100,00 € · Banca d'esempio": the amount of the movement of an
/// operation of [cents], and its account when the device knows it.
String movementText(
  FinanceSnapshot? snapshot,
  OperationKind kind,
  int cents,
  String? transactionId,
) => [
  signedAmount(kind == OperationKind.buy ? -cents : cents),
  if (snapshot != null)
    ?accountName(
      snapshot.accounts,
      snapshot.transactions[transactionId]?.accountId,
    ),
].join(' · ');

/// "2 movimenti possibili".
String candidatesText(int count) => '$count movimenti possibili';

/// The movement of the line [lineId], when the device has it.
MovementCandidate? movementOfLine(FinanceSnapshot? snapshot, String lineId) {
  final line = snapshot?.lines.where((line) => line.id == lineId).firstOrNull;
  return line == null
      ? null
      : MovementCandidate(
          lineId: line.id,
          transactionId: line.transactionId,
          date: DateTime.parse(line.movementDate),
        );
}

/// The movement of an operation, in a box of its own: what it is and what
/// to do with it.
class MovementField extends StatelessWidget {
  const new({
    required this.title,
    required this.actionLabel,
    required this.onAction,
    this.text,
    this.linked = true,
    super.key,
  });

  final String title;
  final String? text;
  final String actionLabel;

  /// Null while saving.
  final VoidCallback? onAction;

  /// Off for "Nessun movimento collegato".
  final bool linked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = linked
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: linked ? scheme.secondaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xs,
        ),
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            Icon(
              linked ? Symbols.link_rounded : Symbols.link_off_rounded,
              size: 22,
              color: color,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(color: color),
                  ),
                  if (text case final text?)
                    Text(
                      text,
                      style: theme.textTheme.bodySmall?.amount.copyWith(
                        color: color,
                      ),
                    ),
                ],
              ),
            ),
            TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

/// What the choice of a movement gives back: null for "Nessuno".
typedef MovementChoice = ({MovementCandidate? movement});

/// Lets choose the movement of an operation of [kind] and [cents] among
/// [candidates]; "Nessuno" only with [withNone]. Null when it is closed.
Future<MovementChoice?> showMovementPicker(
  BuildContext context, {
  required OperationKind kind,
  required int cents,
  required List<MovementCandidate> candidates,
  MovementCandidate? selected,
  bool withNone = false,
}) => showDetailSheet<MovementChoice>(
  context,
  (_) => _MovementPicker(
    kind: kind,
    cents: cents,
    candidates: candidates,
    selected: selected,
    withNone: withNone,
  ),
);

class _MovementPicker extends ConsumerWidget {
  const new({
    required this.kind,
    required this.cents,
    required this.candidates,
    required this.selected,
    required this.withNone,
  });

  final OperationKind kind;
  final int cents;
  final List<MovementCandidate> candidates;
  final MovementCandidate? selected;
  final bool withNone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    String? who(MovementCandidate candidate) => snapshot?.lines
        .where((line) => line.id == candidate.lineId)
        .firstOrNull
        ?.shownName;
    return InvestmentSheet(
      children: [
        const SheetTitle(pickMovementTitle),
        EntryGroup(
          children: [
            for (final candidate in candidates)
              RadioRow(
                title: movementTitle(kind, candidate.date),
                subtitle: [
                  movementText(snapshot, kind, cents, candidate.transactionId),
                  ?who(candidate),
                ].join(' · '),
                selected: candidate.lineId == selected?.lineId,
                onTap: () => Navigator.of(context).pop((movement: candidate)),
              ),
            if (withNone)
              RadioRow(
                title: noMovementChoice,
                subtitle: noMovementNote,
                selected: selected == null,
                onTap: () => Navigator.of(context).pop((movement: null)),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Scollega" of [operation]. One linked by the server asks first: its
/// purchase goes. Null when it was given up.
Future<SaveOutcome?> unlinkOperation(
  BuildContext context,
  WidgetRef ref,
  InvestmentOperation operation,
) async {
  final controller = ref.read(investmentsControllerProvider.notifier);
  if (operation.automatic) {
    final sure = await confirmDanger(
      context,
      title: unlinkAutomaticQuestion,
      text: unlinkAutomaticText,
      action: unlinkLabel,
    );
    if (!sure) return null;
  }
  return await controller.save(
    movements: operation.lineId != null,
    (repository) => repository.unlinkOperation(
      id: operation.id,
      version: operation.version,
    ),
  );
}

/// "Collega": [movement] becomes the one of [operation].
Future<SaveOutcome> linkOperation(
  WidgetRef ref,
  InvestmentOperation operation,
  MovementCandidate movement,
) => ref
    .read(investmentsControllerProvider.notifier)
    .save(
      movements: true,
      (repository) => repository.linkOperation(
        id: operation.id,
        version: operation.version,
        lineId: movement.lineId,
      ),
    );
