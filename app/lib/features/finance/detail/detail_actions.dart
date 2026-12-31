import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/amount_input.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/amount_field.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart'
    show markRecurringLabel, notRecurringLabel;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart';
import 'package:homemade/features/finance/detail/refused_notices.dart'
    show appMessengerProvider;
import 'package:homemade/features/finance/detail/settle_sheet.dart'
    show settleUndoLabel;
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart'
    show
        deleteDebtText,
        deleteLabel,
        deleteRefundText,
        deleteRepaymentText,
        deleteText,
        deleteTitle,
        deleteTransferText,
        deletedSnack,
        moveToCashLabel,
        movedToCashSnack,
        separateAction,
        separateLabel,
        separateText,
        separateTitle,
        separatedSnack;
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// "Serve la connessione": the actions of the menu offline (E1.12).
const needsConnection = 'Serve la connessione';

/// Texts of the name and of the note (E1.2, E1.4).
const renameTitle = 'Nome del movimento';
const renamedSnack = 'Nome cambiato';
const nameRestoredSnack = 'Nome originale';
const noteTitle = 'Nota';
const noteHelp = 'La legge e la cambia chi partecipa a questa spesa';

/// Changes of the movement still on the device stop a direct action.
const blockedByChanges =
    'Prima invia o scarta le modifiche di questo movimento';

/// A conflict again after one more try.
const changedElsewhere = 'Modificato altrove: riprova';

/// The actions of the menu ⋮ of E1 (PR 5.5): only for the owner.
enum DetailAction {
  /// "Dividi in righe" (E1.8).
  split,

  /// "Cambia la data" (E1.7).
  date,

  /// "Aggiungi l'ora" or "Cambia l'ora" (E1.7).
  time,

  /// "Non è un giroconto" or "Annulla il giroconto" (E1.11).
  cancelTransfer,

  /// "Non è un conguaglio" (E1.11).
  cancelSettlement,

  /// "Annulla il rimborso" (E1.11).
  cancelRefund,

  /// "Annulla la restituzione" (`docs/spec/debiti.md`, section 3).
  cancelRepayment,

  /// "Annulla il pareggio" with a person (`docs/spec/debiti.md`, section 4).
  cancelPersonSettlement,

  /// "Scollega dall'investimento" (E1.11).
  unlinkInvestment,

  /// "Non è la stessa spesa": a movement of the bank merged with a manual
  /// one (`docs/spec/inserimento.md`).
  separate,

  /// "Sposta sui miei Contanti": an expense without account paid by the own
  /// member (`docs/spec/inserimento.md`, "Pagato da").
  moveToCash,

  /// "Segna come ricorrente" or "Non è ricorrente" of the shop
  /// (`docs/spec/analisi.md`, G1.8).
  recurring,

  /// "Elimina" of a manual movement (E1.10, `docs/spec/inserimento.md`).
  delete,
}

/// An item of the menu ⋮: off with [note] when it cannot run.
@immutable
class DetailMenuItem {
  const new(this.action, this.label, {this.note});

  final DetailAction action;
  final String label;

  /// Why the item is off: "Serve la connessione", "Le rate non si
  /// dividono".
  final String? note;

  bool get enabled => note == null;
}

/// The transfer of a line of [detail], if the cache has it.
CachedTransfer? detailTransfer(
  TransactionDetail detail,
  FinanceSnapshot snapshot,
) {
  for (final line in detail.lines) {
    if (snapshot.transfers[line.line.transferId] case final transfer?) {
      return transfer;
    }
  }
  return null;
}

/// The settlement of a line of [detail], if the cache has it.
CachedSettlement? detailSettlement(
  TransactionDetail detail,
  FinanceSnapshot snapshot,
) {
  for (final line in detail.lines) {
    if (snapshot.settlements[line.line.settlementId] case final settlement?) {
      return settlement;
    }
  }
  return null;
}

/// Texts of "Non è un conguaglio" (E1.11).
const settlementCancelLabel = 'Non è un conguaglio';
const settlementCancelText =
    'Il movimento torna da classificare, come quello dell’altro membro se '
    'è collegato, e il saldo cambia.';
const settlementCancelAction = 'Annulla conguaglio';
const settlementCancelledSnack = 'Conguaglio annullato';
const settlementGone = "il conguaglio non c'è più";

/// Texts of "Annulla il rimborso" (E1.11).
const refundCancelLabel = 'Annulla il rimborso';
const refundCancelText =
    'Il movimento torna da classificare e l’anticipo si riapre per questo '
    'importo.';
const refundCancelAction = 'Annulla rimborso';
const refundCancelledSnack = 'Rimborso annullato';

/// Texts of "Annulla la restituzione".
const repaymentCancelLabel = 'Annulla la restituzione';
const repaymentCancelText =
    'Il movimento torna da classificare e devi di nuovo questi soldi.';
const repaymentCancelAction = 'Annulla restituzione';
const repaymentCancelledSnack = 'Restituzione annullata';

/// The item that undoes the link with an investment (E1.11).
const unlinkInvestmentLabel = "Scollega dall'investimento";

/// The shop of [detail] that can be marked as recurring: the one of the first
/// line that the rule looks at, an expense in euro and in the budget with a
/// share of [memberId], not a return nor an instalment.
String? recurringCounterparty(TransactionDetail detail, String memberId) {
  if (detail.transaction?.currency != Money.euro) return null;
  for (final DetailLine(:line, :shares) in detail.lines) {
    if (line.kind == 'expense' &&
        line.amountCents < 0 &&
        !line.excludedFromBudget &&
        line.installmentPlanId == null &&
        shares.any((share) => share.memberId == memberId)) {
      return line.counterparty;
    }
  }
  return null;
}

/// The items of the menu ⋮ of [detail]; empty for who is only involved, and
/// then the menu is not there. [recurring] when its shop is among the
/// recurring expenses; null when it is not known, without the item.
List<DetailMenuItem> detailMenuItems(
  TransactionDetail detail,
  FinanceSnapshot snapshot, {
  required bool offline,
  bool? recurring,
}) {
  final transaction = detail.transaction;
  if (transaction == null) return const [];
  final first = detail.lines.first.line;
  final String? splitNote;
  if (first.installmentPlanId != null ||
      transaction.installmentPlanId != null) {
    splitNote = 'Le rate non si dividono';
  } else if (detail.lines.first.linked) {
    splitNote = 'Annulla prima il collegamento';
  } else {
    splitNote = offline ? needsConnection : null;
  }
  final manual = transaction.source == 'manual';
  final transfer = detailTransfer(detail, snapshot);
  final online = offline ? needsConnection : null;
  return [
    DetailMenuItem(DetailAction.split, 'Dividi in righe', note: splitNote),
    // A manual movement is seen only by its owner: for one without account,
    // who entered it and who paid it (`docs/spec/inserimento.md`).
    // One side of a manual transfer does not move alone.
    DetailMenuItem(
      DetailAction.date,
      'Cambia la data',
      note: manual && transfer != null ? 'Annulla prima il giroconto' : online,
    ),
    DetailMenuItem(
      DetailAction.time,
      transaction.movementTime == null ? "Aggiungi l'ora" : "Cambia l'ora",
      note: online,
    ),
    if (transfer != null)
      DetailMenuItem(
        DetailAction.cancelTransfer,
        transferCancelLabel(transfer),
        note: online,
      ),
    if (detailSettlement(detail, snapshot) != null)
      DetailMenuItem(
        DetailAction.cancelSettlement,
        settlementCancelLabel,
        note: online,
      ),
    if (detail.lines.any((line) => line.personSettlement != null))
      DetailMenuItem(
        DetailAction.cancelPersonSettlement,
        settleUndoLabel,
        note: online,
      ),
    if (detail.lines.any(_freeRepayment))
      DetailMenuItem(
        DetailAction.cancelRepayment,
        repaymentCancelLabel,
        note: online,
      ),
    if (detail.lines.any(_freeRefund))
      DetailMenuItem(
        DetailAction.cancelRefund,
        refundCancelLabel,
        note: online,
      ),
    if (detail.lines.any((line) => line.investment != null))
      DetailMenuItem(
        DetailAction.unlinkInvestment,
        unlinkInvestmentLabel,
        note: online,
      ),
    if (transaction.source == 'bank' &&
        snapshot.merges.containsKey(transaction.id))
      DetailMenuItem(DetailAction.separate, separateLabel, note: online),
    if (manual &&
        transaction.accountId == null &&
        transaction.paidByMemberId == snapshot.memberId &&
        !snapshot.debts.containsKey(transaction.id))
      DetailMenuItem(DetailAction.moveToCash, moveToCashLabel, note: online),
    if (recurring != null &&
        recurringCounterparty(detail, snapshot.memberId) != null)
      DetailMenuItem(
        DetailAction.recurring,
        recurring ? notRecurringLabel : markRecurringLabel,
        note: online,
      ),
    if (manual &&
        (transaction.paidByMemberId == snapshot.memberId ||
            transaction.enteredByMemberId == snapshot.memberId))
      DetailMenuItem(
        DetailAction.delete,
        deleteLabel,
        note: detail.lines.any((line) => line.advance != null)
            ? "Togli prima l'anticipo"
            : (debtOf(snapshot, transaction.id)?.repaidCents ?? 0) > 0
            ? 'Annulla prima le restituzioni'
            : online,
      ),
  ];
}

/// Whether [line] is a refund, or a repayment, linked by itself: the ones of
/// a settlement with a person are undone with it.
bool _freeRefund(DetailLine line) =>
    line.refund != null && line.personSettlement == null;
bool _freeRepayment(DetailLine line) =>
    line.repayment != null && line.personSettlement == null;

/// "Non è un giroconto" for a transfer found by the server, "Annulla il
/// giroconto" for one made by hand.
String transferCancelLabel(CachedTransfer transfer) =>
    transfer.origin == 'manual' ? 'Annulla il giroconto' : 'Non è un giroconto';

/// The menu ⋮ of E1: the items possible, the ones off with their note.
class DetailMenu extends StatelessWidget {
  const new({required this.items, required this.onSelected, super.key});

  final List<DetailMenuItem> items;
  final ValueChanged<DetailAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopupMenuButton<DetailAction>(
      tooltip: 'Altre azioni',
      icon: const Icon(Symbols.more_vert_rounded),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final item in items)
          PopupMenuItem(
            value: item.action,
            enabled: item.enabled,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item.label),
                if (item.note case final note?)
                  Text(
                    note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The text of a refusal at the start of a snackbar: "La data è prima
/// dell'inizio".
String capitalized(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// What the snackbar says after a direct action: [done] when saved, else
/// why it did not go. [refusal] reads the key of a refusal.
String directMessage<T>(
  Direct<T> outcome, {
  required String done,
  String Function(String? key)? refusal,
}) => switch (outcome.status) {
  DirectStatus.done => done,
  DirectStatus.blocked => blockedByChanges,
  DirectStatus.offline => needsConnection,
  DirectStatus.conflict => changedElsewhere,
  DirectStatus.refused => capitalized(
    refusal?.call(outcome.error) ?? refusalText(outcome.error),
  ),
  DirectStatus.failed => capitalized(unexpectedRefusal),
};

/// The ids of the lines of [detail]: their operations stop a direct
/// action.
Set<String> lineIdsOf(TransactionDetail detail) => {
  for (final line in detail.lines) line.id,
};

// Dividi in righe (E1.8)

/// "Dividi in righe" of the first line of [detail]: one call of
/// `split_line` with the ids made on the device.
Future<void> splitFirstLine(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  FinanceSnapshot snapshot,
  void Function(String text) snack,
) async {
  final first = detail.lines.first.line;
  final title =
      first.shownName ?? detail.transaction?.description ?? 'Movimento';
  final total = Money(
    detailAmount(detail),
    currency: detail.transaction?.currency ?? Money.euro,
  ).abs().format();
  final parts = await showDetailSheet<List<int>>(
    context,
    (context) => SplitLinesSheet(
      subtitle: '$title · $total',
      firstCents: first.amountCents,
    ),
  );
  if (parts == null || parts.isEmpty || !context.mounted) return;
  final sign = first.amountCents.sign;
  final ids = [for (final _ in parts) const Uuid().v4()];
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .direct<OpResult>(
        lineIds: lineIdsOf(detail),
        call: (_) => ref
            .read(classificationRemoteProvider)
            .splitLine(
              lineId: first.id,
              parts: [
                for (final (index, cents) in parts.indexed)
                  (id: ids[index], cents: cents * sign),
              ],
            ),
        outcome: (result) => result,
      );
  snack(
    directMessage(
      outcome,
      done: 'Diviso in ${detail.lines.length + parts.length} righe',
    ),
  );
}

/// The sheet "Dividi in righe": a line for each new part with its amount
/// (keyboard) and the "×", "+ Aggiungi riga", what stays on the first line,
/// "Dividi". It pops the cents of the parts, positive.
class SplitLinesSheet extends StatefulWidget {
  const new({required this.subtitle, required this.firstCents, super.key});

  /// Counterparty and amount.
  final String subtitle;

  /// The amount of the first line, signed.
  final int firstCents;

  @override
  State<SplitLinesSheet> createState() => _SplitLinesSheetState();
}

class _SplitLinesSheetState extends State<SplitLinesSheet> {
  final _parts = <int>[0];

  int get _rest =>
      widget.firstCents.abs() - _parts.fold(0, (sum, cents) => sum + cents);

  bool get _valid => _parts.any((cents) => cents > 0) && _rest > 0;

  Future<void> _write(int index) async {
    final cents = await showDialog<int>(
      context: context,
      builder: (context) =>
          AmountDialog(title: 'Riga ${index + 2}', initial: _parts[index]),
    );
    if (cents == null || !mounted) return;
    setState(() => _parts[index] = cents);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
            SheetTitle('Dividi in righe', subtitle: widget.subtitle),
            EntryGroup(
              children: [
                for (final (index, cents) in _parts.indexed)
                  _PartRow(
                    label: 'Riga ${index + 2}',
                    amount: cents == 0 ? 'Importo' : Money(cents).format(),
                    onTap: () => unawaited(_write(index)),
                    onRemove: _parts.length == 1
                        ? null
                        : () => setState(() => _parts.removeAt(index)),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _parts.add(0)),
                icon: const Icon(Symbols.add_rounded),
                label: const Text('Aggiungi riga'),
              ),
            ),
            Semantics(
              liveRegion: true,
              child: _rest > 0
                  ? Text(
                      'Resta sulla prima riga: ${Money(_rest).format()}',
                      style: theme.textTheme.bodyMedium?.amount,
                    )
                  : Row(
                      spacing: AppSpacing.xs,
                      children: [
                        Icon(
                          Symbols.error_rounded,
                          size: AppSizes.iconSmall,
                          color: scheme.error,
                        ),
                        Expanded(
                          child: Text(
                            'La prima riga non può restare a zero',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            FilledButton(
              onPressed: _valid
                  ? () => Navigator.of(context).pop([
                      for (final cents in _parts)
                        if (cents > 0) cents,
                    ])
                  : null,
              child: const Text('Dividi'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A new part: its label, the amount to tap and the "×".
class _PartRow extends StatelessWidget {
  const new({
    required this.label,
    required this.amount,
    required this.onTap,
    required this.onRemove,
  });

  final String label;
  final String amount;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
        child: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.md),
          child: Row(
            spacing: AppSpacing.xs,
            children: [
              Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
              TextButton(
                onPressed: onTap,
                child: Text(amount, style: theme.textTheme.titleMedium?.amount),
              ),
              IconButton(
                tooltip: 'Togli $label',
                onPressed: onRemove,
                icon: const Icon(Symbols.close_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Una riga dalla seconda in poi (E1.8)

/// What the sheet of a line pops.
sealed class LineEdit {
  const new();
}

/// "Salva" with the new amount, positive.
class SaveLineAmount extends LineEdit {
  const new(this.cents);

  final int cents;
}

/// "Elimina riga".
class DeleteLine extends LineEdit {
  const new();
}

/// The sheet of the line [index] (from the second): its amount with the
/// keyboard, the difference to the first line, "Elimina riga" and "Salva";
/// a line with a link only reads.
Future<void> editLine(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  int index,
  void Function(String text) snack,
) async {
  final line = detail.lines[index];
  final first = detail.lines.first.line;
  final edit = await showDetailSheet<LineEdit>(
    context,
    (context) => LineAmountSheet(
      number: index + 1,
      lineCents: line.line.amountCents,
      firstCents: first.amountCents,
      linked: line.linked || detail.lines.first.linked,
    ),
  );
  if (edit == null || !context.mounted) return;
  final remote = ref.read(classificationRemoteProvider);
  int? versionOf(FinanceSnapshot saved) =>
      saved.lines.where((other) => other.id == line.id).firstOrNull?.version;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .direct<OpResult>(
        lineIds: lineIdsOf(detail),
        stillValid: (saved) => versionOf(saved) != null,
        call: (saved) => switch (edit) {
          SaveLineAmount(:final cents) => remote.setLineAmount(
            lineId: line.id,
            version: versionOf(saved) ?? line.line.version,
            amountCents: cents * line.line.amountCents.sign,
          ),
          DeleteLine() => remote.deleteLine(
            lineId: line.id,
            version: versionOf(saved) ?? line.line.version,
          ),
        },
        outcome: (result) => result,
      );
  snack(
    directMessage(
      outcome,
      done: switch (edit) {
        SaveLineAmount() => 'Importo salvato',
        DeleteLine() => 'Riga eliminata',
      },
    ),
  );
}

/// The sheet "Riga 2": the amount with the keyboard, under it "La differenza
/// va alla riga 1 (resta 52,40 €)", "Elimina riga" ("L'importo torna alla
/// riga 1") and "Salva". A line with a link: the amount only reads.
class LineAmountSheet extends StatefulWidget {
  const new({
    required this.number,
    required this.lineCents,
    required this.firstCents,
    required this.linked,
    super.key,
  });

  /// 2, 3…
  final int number;

  /// The amounts of this line and of the first one, signed.
  final int lineCents;
  final int firstCents;
  final bool linked;

  @override
  State<LineAmountSheet> createState() => _LineAmountSheetState();
}

class _LineAmountSheetState extends State<LineAmountSheet> {
  late final _amount = AmountController(widget.lineCents);

  int get _cents => _amount.cents;

  /// What the first line keeps, positive when it keeps its sign.
  int get _rest => widget.firstCents.abs() + widget.lineCents.abs() - _cents;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final valid = _cents > 0 && _rest > 0;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          // Above the keyboard.
          AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            SheetTitle('Riga ${widget.number}'),
            if (widget.linked)
              Center(
                child: Text(
                  Money(_cents).format(),
                  style: theme.textTheme.headlineMedium?.amount,
                ),
              )
            else
              AmountField(
                controller: _amount,
                label: 'Importo della riga ${widget.number}',
                autofocus: true,
                onChanged: () => setState(() {}),
              ),
            if (widget.linked)
              Text('Annulla prima il collegamento', style: variant)
            else ...[
              if (_cents > 0 && _rest > 0)
                Text(
                  'La differenza va alla riga 1 '
                  '(resta ${Money(_rest).format()})',
                  style: variant,
                )
              else
                Text(
                  'La prima riga non può restare a zero',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.error,
                  ),
                ),

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextButton(
                          onPressed: () =>
                              Navigator.of(context).pop(const DeleteLine()),
                          child: const Text('Elimina riga'),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: AppSpacing.sm),
                          child: Text(
                            "L'importo torna alla riga 1",
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: valid
                        ? () =>
                              Navigator.of(context).pop(SaveLineAmount(_cents))
                        : null,
                    child: const Text('Salva'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// Cambio di data (E1.7)

/// [weights] in proportions: each weight over their sum.
Map<String, double> _proportions(Map<String, String> weights) {
  final values = {
    for (final MapEntry(:key, :value) in weights.entries)
      key: double.parse(value),
  };
  final sum = values.values.fold<double>(0, (total, value) => total + value);
  return {
    for (final MapEntry(:key, :value) in values.entries) key: value / sum,
  };
}

/// Whether the weights [a] and [b] have the same members in the same
/// proportions; never when either is empty.
bool sameProportions(Map<String, String> a, Map<String, String> b) {
  if (a.isEmpty || b.isEmpty) return false;
  final pa = _proportions(a);
  final pb = _proportions(b);
  if (!setEquals(pa.keys.toSet(), pb.keys.toSet())) return false;
  return pa.entries.every(
    (entry) => (entry.value - pb[entry.key]!).abs() < 1e-6,
  );
}

/// What the confirmation of a new date says (A55-6, A55-7, A55-8).
@immutable
class DateChange {
  const new({
    required this.current,
    required this.next,
    this.defaultLines = const [],
    this.defaultsText,
    this.blockedReason,
  });

  /// The date now and the one chosen, `YYYY-MM-DD`.
  final String current;
  final String next;

  /// The lines whose shares are the default ones at [current], and the
  /// default ones at [next] are different: "Usa le quote predefinite…".
  final List<DetailLine> defaultLines;

  /// "Usa le quote predefinite del 3 gen (50/50)".
  final String? defaultsText;

  /// A member with a share who starts after [next].
  final String? blockedReason;
}

/// The confirmation of [next] for [detail].
DateChange dateChangeOf(
  TransactionDetail detail,
  FinanceSnapshot snapshot,
  String next,
) {
  final current = detail.transaction!.movementDate;
  // A member with a share who starts after the new date.
  for (final line in detail.lines) {
    for (final share in line.shares) {
      final member = snapshot.members[share.memberId];
      if (member == null || member.startDate.compareTo(next) <= 0) continue;
      final name = memberNameInText(snapshot, member.id);
      return DateChange(
        current: current,
        next: next,
        blockedReason:
            '$name entra nella casa il ${shortDayText(member.startDate)}: '
            'a questa data non può avere una quota. Togli la sua quota o '
            "scegli un'altra data.",
      );
    }
  }
  final before = defaultWeightsAt(snapshot, current);
  final after = defaultWeightsAt(snapshot, next);
  if (after.isEmpty || sameProportions(before, after)) {
    return DateChange(current: current, next: next);
  }
  final lines = [
    for (final line in detail.lines)
      if ((line.line.kind == 'expense' || line.line.kind == 'income') &&
          !line.linked &&
          sameProportions({
            for (final share in line.shares) share.memberId: share.weight,
          }, before))
        line,
  ];
  if (lines.isEmpty) return DateChange(current: current, next: next);
  final ordered = after.keys.toList()
    ..sort(
      (a, b) => joinedAtOf(snapshot, a).compareTo(joinedAtOf(snapshot, b)),
    );
  final proportions = _proportions(after);
  final percents = [for (final id in ordered) (proportions[id]! * 100).floor()]
      .join('/');
  return DateChange(
    current: current,
    next: next,
    defaultLines: lines,
    defaultsText:
        'Usa le quote predefinite del ${shortDayText(next)} ($percents)',
  );
}

/// "Cambia la data": the calendar, the confirmation with the red button,
/// the update of the date and, with the box, an operation of the queue for
/// each line with the default shares.
Future<void> changeDate(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  FinanceSnapshot snapshot,
  DateTime today,
  void Function(String text) snack,
) async {
  final transaction = detail.transaction!;
  final start =
      snapshot.members[transaction.paidByMemberId]?.startDate ??
      snapshot.memberStartDate;
  final picked = await showDialog<DateTime>(
    context: context,
    builder: (context) => MovementDateDialog(
      initial: DateTime.parse(transaction.movementDate),
      first: DateTime.parse(start),
      last: DateTime(today.year, today.month, today.day),
    ),
  );
  if (picked == null || !context.mounted) return;
  final next = dayOf(picked);
  if (next == transaction.movementDate) return;
  final change = dateChangeOf(detail, snapshot, next);
  var useDefaults = change.defaultsText != null;
  // A manual movement changes date without a confirmation, unless the
  // default shares or the members differ at the new date: then the same
  // dialog, not destructive (`docs/spec/inserimento.md`, "Data dei
  // movimenti manuali").
  final manual = transaction.source == 'manual';
  final quiet =
      manual && change.blockedReason == null && change.defaultsText == null;
  final confirmed =
      quiet ||
      (await showDialog<bool>(
            context: context,
            builder: (context) => DangerDialog(
              title: manual
                  ? 'Cambiare la data?'
                  : 'Cambiare la data della spesa?',
              text: manual
                  ? change.blockedReason == null
                        ? 'Alla nuova data le quote predefinite erano '
                              'diverse.'
                        : 'La data attuale è il '
                              '${shortDayText(change.current)}.'
                  : 'La data attuale è il ${shortDayText(change.current)}. '
                        'La data cambia il mese in cui conta la spesa e le '
                        'quote predefinite usate da «Con tutti».',
              action: 'Cambia data',
              checkboxLabel: change.blockedReason == null
                  ? change.defaultsText
                  : null,
              initiallyChecked: true,
              onChecked: (value) => useDefaults = value,
              blockedReason: change.blockedReason,
              destructive: !manual,
            ),
          ) ??
          false);
  if (!confirmed || !context.mounted) return;
  final controller = ref.read(financeControllerProvider.notifier);
  final outcome = await controller.direct<OpResult>(
    lineIds: lineIdsOf(detail),
    stillValid: (saved) => saved.transactions.containsKey(transaction.id),
    call: (saved) => ref
        .read(classificationRemoteProvider)
        .setMovementDate(
          transactionId: transaction.id,
          version:
              saved.transactions[transaction.id]?.version ??
              transaction.version,
          date: next,
        ),
    outcome: (result) => result,
  );
  if (outcome.status == DirectStatus.done &&
      useDefaults &&
      change.defaultsText != null) {
    final saved = ref.read(financeControllerProvider).snapshot;
    for (final line in change.defaultLines) {
      final state = saved == null
          ? null
          : detailOf(saved, const [], detail.transactionId)?.lines
                .where((other) => other.id == line.id)
                .firstOrNull
                ?.state(saved);
      final from = state ?? line.state(snapshot);
      if (from == null) continue;
      await controller.classify(
        line.id,
        from.copyWith(shares: const DefaultShares()),
      );
    }
  }
  snack(
    directMessage(
      outcome,
      done: 'Data cambiata',
      refusal: (key) => key == memberNotEligible
          ? refusalText(key)
          : refusalTexts[key] ?? unexpectedRefusal,
    ),
  );
}

/// Writes one detail of the transaction of [detail] with [write], at its
/// version as Supabase saved it: why it was not saved, or null.
Future<String?> _writeDetail(
  WidgetRef ref,
  TransactionDetail detail,
  Future<OpResult> Function(ClassificationRemote remote, int version) write,
) async {
  final transaction = detail.transaction!;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .direct<OpResult>(
        lineIds: lineIdsOf(detail),
        stillValid: (saved) => saved.transactions.containsKey(transaction.id),
        call: (saved) => write(
          ref.read(classificationRemoteProvider),
          saved.transactions[transaction.id]?.version ?? transaction.version,
        ),
        outcome: (result) => result,
      );
  return outcome.status == DirectStatus.done
      ? null
      : directMessage(outcome, done: '');
}

/// The name of the movement (E1.2): a dialog with the one shown; empty, or
/// the same as [original], it goes back to [original]. True when it
/// changed.
Future<bool> renameMovement(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail, {
  required String original,
  required void Function(String text) snack,
}) async {
  final transaction = detail.transaction!;
  final current = transaction.customName;
  String? nameOf(String text) => text.isEmpty || text == original ? null : text;
  final text = await showDialog<String>(
    context: context,
    builder: (context) => DetailTextDialog(
      title: renameTitle,
      initial: current ?? original,
      help: 'Lascia vuoto per tornare a «$original»',
      maxLength: maxNameLength,
      onSave: (text) async => nameOf(text) == current
          ? null
          : await _writeDetail(
              ref,
              detail,
              (remote, version) => remote.setCustomName(
                transactionId: transaction.id,
                version: version,
                name: nameOf(text),
              ),
            ),
    ),
  );
  if (text == null || nameOf(text) == current) return false;
  snack(nameOf(text) == null ? nameRestoredSnack : renamedSnack);
  return true;
}

/// "Aggiungi l'ora", "Cambia l'ora" (E1.7): empty, the time goes. True when
/// it changed.
Future<bool> changeTime(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  void Function(String text) snack,
) async {
  final transaction = detail.transaction!;
  final current = transaction.movementTime;
  final text = await askTime(
    context,
    current,
    onSave: (text) => _writeDetail(
      ref,
      detail,
      (remote, version) => remote.setMovementTime(
        transactionId: transaction.id,
        version: version,
        time: text.isEmpty ? null : text,
      ),
    ),
  );
  if (text == null || text == (current ?? '')) return false;
  snack(
    text.isEmpty
        ? 'Ora tolta'
        : current == null
        ? 'Ora aggiunta'
        : 'Ora cambiata',
  );
  return true;
}

/// "Nota" of the line [lineId] (E1.4), now [current]: whoever is involved in
/// the line writes and reads it. Empty, it goes.
Future<void> writeNote(
  BuildContext context,
  WidgetRef ref,
  String lineId,
  String? current,
  void Function(String text) snack, {
  required bool shared,
}) async {
  final text = await showDialog<String>(
    context: context,
    builder: (context) => DetailTextDialog(
      title: noteTitle,
      initial: current ?? '',
      help: shared ? noteHelp : null,
      maxLength: maxNoteLength,
      multiline: true,
      keyboard: TextInputType.multiline,
      onSave: (text) async {
        final result = await ref
            .read(financeControllerProvider.notifier)
            .setLineNote(lineId, text.isEmpty ? null : text);
        return switch (result) {
          OnlineResult.done => null,
          OnlineResult.offline => needsConnection,
          _ => capitalized(unexpectedRefusal),
        };
      },
    ),
  );
  if (text == null || text == (current ?? '')) return;
  snack(text.isEmpty ? 'Nota tolta' : 'Nota salvata');
}

/// `YYYY-MM-DD` of [date].
String dayOf(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// The M3 calendar of the change of date: the days before [first] (the
/// start date of who paid) and after [last] (today) off, and the note on
/// the start date under it.
class MovementDateDialog extends StatefulWidget {
  const new({
    required this.initial,
    required this.first,
    required this.last,
    super.key,
  });

  final DateTime initial;
  final DateTime first;
  final DateTime last;

  @override
  State<MovementDateDialog> createState() => _MovementDateDialogState();
}

class _MovementDateDialogState extends State<MovementDateDialog> {
  late DateTime _date = widget.initial.isAfter(widget.last)
      ? widget.last
      : widget.initial.isBefore(widget.first)
      ? widget.first
      : widget.initial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CalendarDatePicker(
                initialDate: _date,
                firstDate: widget.first,
                lastDate: widget.last,
                onDateChanged: (date) => setState(() => _date = date),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Text(
                  'Prima del ${shortDayText(dayOf(widget.first))} la casa '
                  'non tiene traccia dei movimenti.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Annulla'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(_date),
                      child: const Text('OK'),
                    ),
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

// Annullare un giroconto (E1.11)

/// "Non è un giroconto" / "Annulla il giroconto": the confirmation with
/// the red button, then `cancel_transfer` with the version of the
/// transfer. The lines go back to classify; E1 stays.
/// "Elimina" of a manual movement (E1.10): the confirmation with the red
/// button, then `delete_manual_movement`; true when it is deleted.
Future<bool> deleteManualMovement(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  void Function(String text) snack,
) async {
  final transfer = detail.lines.any((line) => line.line.transferId != null);
  final isDebt =
      ref
          .read(financeControllerProvider)
          .snapshot
          ?.debts
          .containsKey(detail.transactionId) ??
      false;
  final confirmed = await confirmDanger(
    context,
    title: deleteTitle,
    text: transfer
        ? deleteTransferText
        : detail.lines.any((line) => line.refund != null)
        ? deleteRefundText
        : detail.lines.any((line) => line.repayment != null)
        ? deleteRepaymentText
        : isDebt
        ? deleteDebtText
        : deleteText,
    action: deleteLabel,
  );
  if (!confirmed || !context.mounted) return false;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .deleteManualMovement(detail.transactionId);
  snack(directMessage(outcome, done: deletedSnack));
  return outcome.status == DirectStatus.done;
}

/// "Non è un conguaglio" (E1.11): `cancel_settlement` with the version of
/// the settlement, after the confirmation with the red button; the lines of
/// both sides go back to classify.
Future<void> cancelSettlement(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  CachedSettlement settlement,
  void Function(String text) snack,
) async {
  final confirmed = await confirmDanger(
    context,
    title: settlementCancelLabel,
    text: settlementCancelText,
    action: settlementCancelAction,
  );
  if (!confirmed || !context.mounted) return;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .direct<OpResult>(
        lineIds: lineIdsOf(detail),
        stillValid: (saved) => saved.settlements.containsKey(settlement.id),
        call: (saved) => ref
            .read(classificationRemoteProvider)
            .cancelSettlement(
              settlementId: settlement.id,
              version:
                  saved.settlements[settlement.id]?.version ??
                  settlement.version,
            ),
        outcome: (result) => result,
      );
  snack(
    directMessage(
      outcome,
      done: settlementCancelledSnack,
      refusal: (key) => key == 'not_found' ? settlementGone : refusalText(key),
    ),
  );
}

/// "Annulla il rimborso" (E1.11): `cancel_refund` of the line of [detail]
/// that is a refund.
Future<void> cancelRefund(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  void Function(String text) snack,
) => _cancelLink(
  context,
  ref,
  detail,
  snack,
  linked: _freeRefund,
  label: refundCancelLabel,
  text: refundCancelText,
  action: refundCancelAction,
  done: refundCancelledSnack,
  cancel: (remote, lineId, version) =>
      remote.cancelRefund(lineId: lineId, version: version),
);

/// "Annulla la restituzione": `cancel_repayment` of the line of [detail]
/// that is a repayment.
Future<void> cancelRepayment(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  void Function(String text) snack,
) => _cancelLink(
  context,
  ref,
  detail,
  snack,
  linked: _freeRepayment,
  label: repaymentCancelLabel,
  text: repaymentCancelText,
  action: repaymentCancelAction,
  done: repaymentCancelledSnack,
  cancel: (remote, lineId, version) =>
      remote.cancelRepayment(lineId: lineId, version: version),
);

/// Undoes the link of the line of [detail] that is [linked], after the
/// confirmation with the red button; with more than one, the person chooses
/// which.
Future<void> _cancelLink(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  void Function(String text) snack, {
  required bool Function(DetailLine line) linked,
  required String label,
  required String text,
  required String action,
  required String done,
  required Future<OpResult> Function(
    ClassificationRemote remote,
    String lineId,
    int version,
  )
  cancel,
}) async {
  final lines = detail.lines.where(linked).toList();
  final line = lines.length == 1
      ? lines.single
      : await showDialog<DetailLine>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(label),
            children: [
              for (final (index, line) in detail.lines.indexed)
                if (linked(line))
                  SimpleDialogOption(
                    onPressed: () => Navigator.of(context).pop(line),
                    child: Text(
                      'Riga ${index + 1} · '
                      '${Money(line.line.amountCents).format()}',
                    ),
                  ),
            ],
          ),
        );
  if (line == null || !context.mounted) return;
  final confirmed = await confirmDanger(
    context,
    title: label,
    text: text,
    action: action,
  );
  if (!confirmed || !context.mounted) return;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .lineAction(
        line.id,
        (remote, version) => cancel(remote, line.id, version),
      );
  snack(directMessage(outcome, done: done, refusal: advanceRefusal));
}

Future<void> cancelTransfer(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  CachedTransfer transfer,
  void Function(String text) snack,
) async {
  final label = transferCancelLabel(transfer);
  final confirmed = await confirmDanger(
    context,
    title: label,
    text:
        'I due movimenti tornano da classificare e non verranno più '
        'abbinati in automatico.',
    action: 'Annulla giroconto',
  );
  if (!confirmed || !context.mounted) return;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .direct<OpResult>(
        lineIds: {
          ...lineIdsOf(detail),
          for (final line
              in ref.read(financeControllerProvider).snapshot?.lines ??
                  const <CachedLine>[])
            if (line.transferId == transfer.id) line.id,
        },
        stillValid: (saved) => saved.transfers.containsKey(transfer.id),
        call: (saved) => ref
            .read(classificationRemoteProvider)
            .cancelTransfer(
              transferId: transfer.id,
              version:
                  saved.transfers[transfer.id]?.version ?? transfer.version,
            ),
        outcome: (result) => result,
      );
  snack(
    directMessage(
      outcome,
      done: 'Giroconto annullato',
      refusal: (key) => key == 'not_found' ? transferGone : refusalText(key),
    ),
  );
}

// Unione e "Pagato da" (docs/spec/inserimento.md)

/// "Non è la stessa spesa": the confirmation with the red button, then
/// `separate_manual_movement` with the version of the movement of the bank.
/// The manual movement comes back, this one goes back to classify.
Future<void> separateMerged(
  BuildContext context,
  WidgetRef ref,
  TransactionDetail detail,
  FinanceSnapshot snapshot,
  void Function(String text) snack,
) async {
  final merge = snapshot.merges[detail.transactionId];
  if (merge == null) return;
  final confirmed = await confirmDanger(
    context,
    title: separateTitle,
    text: separateText(enteredByName(snapshot, merge)),
    action: separateAction,
  );
  if (!confirmed || !context.mounted) return;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .transactionAction(
        detail.transactionId,
        (remote, id, version) =>
            remote.separateManualMovement(transactionId: id, version: version),
      );
  snack(directMessage(outcome, done: separatedSnack));
}

/// "Sposta sui miei Contanti": `move_manual_to_cash`, then a snackbar with
/// "Annulla", which puts the movement back without account.
Future<void> moveToCash(
  WidgetRef ref,
  TransactionDetail detail,
  void Function(String text, {VoidCallback? onUndo}) snack,
) async {
  final controller = ref.read(financeControllerProvider.notifier);
  final outcome = await controller.transactionAction(
    detail.transactionId,
    (remote, id, version) =>
        remote.moveManualToCash(transactionId: id, version: version),
  );
  if (outcome.status != DirectStatus.done) {
    snack(
      directMessage(
        outcome,
        done: movedToCashSnack,
        refusal: (key) => key == 'account_not_allowed'
            ? 'non hai un conto Contanti attivo'
            : refusalText(key),
      ),
    );
    return;
  }
  snack(
    movedToCashSnack,
    onUndo: () => unawaited(() async {
      final undone = await controller.transactionAction(
        detail.transactionId,
        (remote, id, version) => remote.clearManualAccount(
          transactionId: id,
          version: version,
          payerId: detail.payerId,
        ),
      );
      // E1 may be gone: the snackbar of the app says it.
      if (undone.status != DirectStatus.done) {
        ref.read(appMessengerProvider).currentState
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(directMessage(undone, done: '')),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    }()),
  );
}

/// The name of who entered the manual movement of [merge], inside a
/// sentence.
String enteredByName(FinanceSnapshot snapshot, CachedMerge merge) {
  final id = merge.enteredByMemberId;
  return id == null ? 'un membro' : memberNameInText(snapshot, id);
}
