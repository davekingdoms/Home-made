import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/detail/refund_step.dart';
import 'package:homemade/features/finance/detail/repayment_step.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of "Pareggia" (`docs/spec/debiti.md`, section 4).
const settleLabel = 'Pareggia';
const settledSnack = 'Pareggiato';
const settleUndoLabel = 'Annulla il pareggio';
const settleUndoText =
    'Quello che vi dovevate si riapre e il movimento che ha pagato la '
    'differenza torna da classificare.';
const settleUndoAction = 'Annulla pareggio';
const settleUndoneSnack = 'Pareggio annullato';

/// What [contactId] owes to the own member, from the oldest.
List<OpenAdvance> advancesOf(FinanceSnapshot snapshot, String contactId) => [
  for (final one in openAdvances(snapshot).reversed)
    if (one.advance.contactId == contactId) one,
];

/// What the own member owes to [contactId], from the oldest.
List<OwedDebt> debtsOf(FinanceSnapshot snapshot, String contactId) => [
  for (final one in openDebts(snapshot).reversed)
    if (one.debt.contactId == contactId) one,
];

/// Opens "Pareggia" with [contactId], from the movement [line] that paid the
/// difference or without one; true when it is saved.
Future<bool> showSettleSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required String contactId,
  CachedLine? line,
}) async =>
    await showDetailSheet<bool>(
      context,
      (context) =>
          SettleSheet(snapshot: snapshot, contactId: contactId, line: line),
    ) ??
    false;

/// In the steps "Per un anticipo" and "Restituzione" of E5: with more than
/// one open item with the person, "Pareggia" closes them with one movement.
class SettleOffer extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.contactId,
    required this.line,
    required this.enabled,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final String contactId;
  final CachedLine line;
  final bool enabled;

  /// Whether there is more than one item to settle with [contactId]. An
  /// advance that another member marked is with a person of theirs.
  static bool fits(FinanceSnapshot snapshot, String contactId) =>
      snapshot.contacts.containsKey(contactId) &&
      advancesOf(snapshot, contactId).length +
              debtsOf(snapshot, contactId).length >
          1;

  @override
  Widget build(BuildContext context) {
    final advances = advancesOf(snapshot, contactId);
    final debts = debtsOf(snapshot, contactId);
    final name = contactName(snapshot, contactId);
    final gets = advances.fold(0, (sum, one) => sum + one.residual);
    final gives = debts.fold(0, (sum, one) => sum + one.residual);
    return EntryGroup(
      children: [
        ChoiceRow(
          icon: Symbols.balance_rounded,
          title: 'Pareggia con $name',
          description: [
            if (gets > 0) 'Ti deve ${Money(gets).format()}',
            if (gives > 0)
              '${gets > 0 ? 'devi' : 'Devi'} ${Money(gives).format()}',
          ].join(' · '),
          selected: false,
          enabled: enabled,
          onTap: () => unawaited(_open(context)),
        ),
      ],
    );
  }

  Future<void> _open(BuildContext context) async {
    final navigator = Navigator.of(context);
    final saved = await showSettleSheet(
      context,
      snapshot: snapshot,
      contactId: contactId,
      line: line,
    );
    if (saved && navigator.mounted) navigator.pop(const PersonSettled());
  }
}

/// "Pareggia" with a person: the open items in the two directions, all
/// chosen at first, and what happens (`settlePlan`); "Pareggia" saves them
/// together with `settle_person`, only with the network. It pops true.
class SettleSheet extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.contactId,
    this.line,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final String contactId;

  /// The movement that paid the difference; null without one.
  final CachedLine? line;

  @override
  ConsumerState<SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends ConsumerState<SettleSheet> {
  /// The items left out.
  final _without = <String>{};
  String? _restCategory;

  /// The settlement: the same id when the call goes again with the same
  /// choices.
  String _id = const Uuid().v4();
  bool _saving = false;
  String? _error;

  void _toggle(String id) => setState(() {
    if (!_without.remove(id)) _without.add(id);
    _id = const Uuid().v4();
    _error = null;
  });

  Future<void> _save(SettlePlan plan) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final category = _restCategory;
    final outcome = await ref
        .read(financeControllerProvider.notifier)
        .settlePerson({
          'id': _id,
          'contact_id': widget.contactId,
          'movement_date':
              widget.line?.movementDate ??
              isoDate(dateOnly(ref.read(wallClockProvider)())),
          ...plan.toJson(),
          if (plan.restCents > 0 && category != null)
            'rest': restJson(category),
        }, lineId: widget.line?.id);
    if (!mounted) return;
    if (outcome.status == DirectStatus.done) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = directMessage(outcome, done: '', refusal: debtRefusal);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // A refusal brings the items as they are now.
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final line = widget.line;
    final name = contactName(snapshot, widget.contactId);
    final advances = advancesOf(snapshot, widget.contactId);
    final debts = debtsOf(snapshot, widget.contactId);
    final plan = settlePlan(
      advances: [
        for (final one in advances)
          if (!_without.contains(one.advance.id))
            (id: one.advance.id, residual: one.residual),
      ],
      debts: [
        for (final one in debts)
          if (!_without.contains(one.debt.id))
            (id: one.debt.id, residual: one.residual),
      ],
      movementCents: line?.amountCents ?? 0,
    );
    final enabled = reachable && !_saving;
    // The other members who share the advances chosen.
    final others = {
      for (final one in advances)
        if (!_without.contains(one.advance.id))
          for (final share
              in snapshot.shares[one.line.id] ?? const <CachedShare>[])
            if (share.memberId != snapshot.memberId)
              memberName(snapshot, share.memberId),
    }.toList();

    Widget row({
      required String id,
      required String title,
      required String date,
      required int residual,
      required int? closed,
    }) => RadioRow(
      key: ValueKey('settle-$id'),
      multiple: true,
      title: '$title · ${Money(residual).format()}',
      subtitle: [
        shortDayText(date),
        if (!_without.contains(id) && plan != null && (closed ?? 0) < residual)
          'resta aperto per ${Money(residual - (closed ?? 0)).format()}',
      ].join(' · '),
      selected: !_without.contains(id),
      enabled: enabled,
      onTap: () => _toggle(id),
    );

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
            SheetTitle(
              'Pareggia con $name',
              subtitle: line == null
                  ? 'Senza un movimento'
                  : [
                      lineTitle(snapshot, line),
                      Money(line.amountCents).format(sign: MoneySign.always),
                    ].join(' · '),
            ),
            if (advances.isNotEmpty) ...[
              GroupLabel('$name deve a te'),
              EntryGroup(
                children: [
                  for (final one in advances)
                    row(
                      id: one.advance.id,
                      title: lineTitle(snapshot, one.line),
                      date: one.line.movementDate,
                      residual: one.residual,
                      closed: plan?.advances[one.advance.id],
                    ),
                ],
              ),
            ],
            if (debts.isNotEmpty) ...[
              GroupLabel('Tu devi a $name'),
              EntryGroup(
                children: [
                  for (final one in debts)
                    row(
                      id: one.debt.id,
                      title: debtTitle(snapshot, one),
                      date: one.date,
                      residual: one.residual,
                      closed: plan?.debts[one.debt.id],
                    ),
                ],
              ),
            ],
            if (others.isNotEmpty)
              Text(
                'Un anticipo condiviso conta tutto, non solo la tua parte: il '
                'rimborso si divide con ${joinNames(others)} come la spesa.',
                style: variant,
              ),
            if (plan == null)
              Text(_impossible(name), style: variant)
            else ...[
              if (plan.offsetCents > 0)
                Text(
                  '${Money(plan.offsetCents).format()} si compensano tra '
                  'voi.',
                  style: variant,
                ),
              if (plan.paidCents > 0)
                Text(
                  line!.amountCents > 0
                      ? '${Money(plan.paidCents).format()} li ha pagati $name '
                            'con questo movimento.'
                      : '${Money(plan.paidCents).format()} li hai pagati tu '
                            'con questo movimento.',
                  style: variant,
                ),
              if (plan.restCents > 0)
                RestChoice(
                  snapshot: snapshot,
                  line: line!,
                  linkedCents: plan.paidCents,
                  linkedText: 'il pareggio',
                  restCents: plan.restCents,
                  category: _restCategory,
                  onCategory: _saving
                      ? null
                      : (id) => setState(() => _restCategory = id),
                ),
            ],
            if (_error case final error?) SheetError(error),
            if (!reachable) Text(needsConnection, style: variant),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.fab),
              ),
              onPressed: plan != null && enabled
                  ? () => unawaited(_save(plan))
                  : null,
              child: const Text(settleLabel),
            ),
          ],
        ),
      ),
    );
  }

  /// Why the items chosen cannot be settled.
  String _impossible(String name) => switch (widget.line?.amountCents) {
    null =>
      'Senza un movimento serve almeno una voce per parte: scegli cosa si '
          'compensa.',
    > 0 =>
      'Con queste voci $name non deve darti niente: togline qualcuna che '
          'devi tu.',
    _ =>
      'Con queste voci non devi dare niente a $name: togline qualcuna che '
          'deve a te.',
  };
}

/// "Annulla il pareggio" of the movement of [detail]: with more than one,
/// the person chooses which.
Future<void> cancelSettlementOf(
  BuildContext context,
  WidgetRef ref,
  FinanceSnapshot snapshot,
  TransactionDetail detail,
  void Function(String text) snack,
) async {
  final paid = <String, int>{};
  final people = <String, String>{};
  for (final line in detail.lines) {
    final settlement = line.personSettlement;
    if (settlement == null) continue;
    people[settlement.id] = contactName(snapshot, settlement.contactId);
    paid[settlement.id] =
        (paid[settlement.id] ?? 0) + line.line.amountCents.abs();
  }
  if (people.isEmpty) return;
  final id = people.length == 1
      ? people.keys.single
      : await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text(settleUndoLabel),
            children: [
              for (final MapEntry(:key, :value) in people.entries)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(key),
                  child: Text('$value · ${Money(paid[key]!).format()}'),
                ),
            ],
          ),
        );
  if (id == null || !context.mounted) return;
  await cancelPersonSettlement(context, ref, id, snack);
}

/// "Annulla il pareggio" of the settlement [id], after the confirmation with
/// the red button.
Future<void> cancelPersonSettlement(
  BuildContext context,
  WidgetRef ref,
  String id,
  void Function(String text) snack,
) async {
  final confirmed = await confirmDanger(
    context,
    title: settleUndoLabel,
    text: settleUndoText,
    action: settleUndoAction,
  );
  if (!confirmed || !context.mounted) return;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .cancelPersonSettlement(id);
  snack(directMessage(outcome, done: settleUndoneSnack, refusal: debtRefusal));
}
