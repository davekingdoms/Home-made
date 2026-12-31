import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/advance_sheet.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart' show RadioRow;
import 'package:homemade/features/finance/detail/repayment_step.dart'
    show debtRefusal;
import 'package:homemade/features/finance/detail/split_sheet.dart'
    show AmountDialog;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of "Segna come rimborsato" (`docs/spec/riepilogo-saldi.md`, C3).
const repaidTitle = 'Segna come rimborsato';
const linkArrivedTitle = 'Abbina un movimento arrivato';
const cashReceivedTitle = 'Ricevuto in contanti';
const cashReceivedText = 'Crea un rimborso sul conto Contanti, con la data';
const noArrivedText = 'Nessuna entrata da abbinare dalla data della spesa.';
const repaidSnack = 'Rimborso segnato';

/// Texts of "Segna come restituito" (`docs/spec/debiti.md`, section 3).
const givenBackTitle = 'Segna come restituito';
const linkOutflowTitle = 'Abbina un’uscita';
const cashPaidTitle = 'Pagato in contanti';
const cashPaidText = 'Crea una restituzione dal conto Contanti, con la data';
const noOutflowText = 'Nessuna uscita da abbinare dalla data della spesa.';
const givenBackSnack = 'Restituzione segnata';

/// What the sheet closes: an advance that a person gives back, or a debt
/// that the own member gives back to them.
@immutable
sealed class RepaidItem {
  const new();
}

class RepaidAdvance extends RepaidItem {
  const new(this.owed);

  final OwedAdvance owed;
}

class RepaidDebt extends RepaidItem {
  const new(this.owed);

  final OwedDebt owed;
}

/// "Segna come rimborsato" (C3): how much came back, all that is left by
/// default, and where from: an own inflow (`link_refund`) or cash
/// (`save_cash_refund`). For a debt "Segna come restituito": an own outflow
/// (`link_repayment`) or cash (`save_cash_repayment`). It pops the text of
/// the snackbar.
class RepaidSheet extends ConsumerStatefulWidget {
  const new({required this.snapshot, required this.item, super.key});

  final FinanceSnapshot snapshot;
  final RepaidItem item;

  @override
  ConsumerState<RepaidSheet> createState() => _RepaidSheetState();
}

class _RepaidSheetState extends ConsumerState<RepaidSheet> {
  /// Inflows listed at first; "Mostra altri" adds as many.
  static const _page = 5;

  late int _cents = _residual(widget.item);
  String? _lineId;
  bool _cash = false;
  late DateTime _date = _today;
  int _shown = _page;

  /// The movement in cash, or the new line of the refund: the same id when
  /// the call goes again with the same choices.
  String _newId = const Uuid().v4();
  bool _saving = false;
  String? _error;

  bool get _debt => widget.item is RepaidDebt;

  static int _residual(RepaidItem item) => switch (item) {
    RepaidAdvance(:final owed) => owed.residual,
    RepaidDebt(:final owed) => owed.residual,
  };

  /// The item as [snapshot] has it now.
  RepaidItem _current(FinanceSnapshot snapshot) => switch (widget.item) {
    RepaidAdvance(:final owed) => RepaidAdvance(
      owedAdvances(snapshot).firstWhere(
        (one) => one.advance.id == owed.advance.id,
        orElse: () => owed,
      ),
    ),
    RepaidDebt(:final owed) => RepaidDebt(
      owedDebts(snapshot)
          .firstWhere((one) => one.debt.id == owed.debt.id, orElse: () => owed),
    ),
  };

  DateTime get _today => dateOnly(ref.read(wallClockProvider)());

  void _change(VoidCallback change) => setState(() {
    change();
    _newId = const Uuid().v4();
    _error = null;
  });

  Future<void> _writeAmount(int max) async {
    final cents = await showDialog<int>(
      context: context,
      builder: (context) =>
          AmountDialog(title: 'Importo', initial: _cents, max: max),
    );
    if (cents == null || cents <= 0 || cents == _cents || !mounted) return;
    _change(() => _cents = cents);
  }

  Future<void> _pickDate() async {
    final start = widget.snapshot.members[widget.snapshot.memberId]?.startDate;
    final first = start == null ? DateTime(2000) : DateTime.parse(start);
    final last = _today.isBefore(first) ? first : _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(first) ? first : _date,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null && mounted) _change(() => _date = dateOnly(picked));
  }

  Future<void> _confirm(CachedLine? line) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller = ref.read(financeControllerProvider.notifier);
    final id = _newId;
    final cents = _cents;
    final date = isoDate(_date);
    final newLine = line != null && cents < line.amountCents.abs() ? id : null;
    final outcome = await switch ((widget.item, line)) {
      (RepaidAdvance(:final owed), null) => controller.advanceAction(
        owed.advance,
        (remote, _) => remote.saveCashRefund(
          id: id,
          advanceId: owed.advance.id,
          amountCents: cents,
          date: date,
        ),
      ),
      (RepaidAdvance(:final owed), final line?) => controller.lineAction(
        line.id,
        (remote, version) => remote.linkRefund(
          lineId: line.id,
          version: version,
          advanceId: owed.advance.id,
          amountCents: cents,
          refundLineId: newLine,
        ),
      ),
      (RepaidDebt(:final owed), null) => controller.debtAction(
        owed.debt,
        (remote, _) => remote.saveCashRepayment(
          id: id,
          debtId: owed.debt.id,
          amountCents: cents,
          date: date,
        ),
      ),
      (RepaidDebt(:final owed), final line?) => controller.lineAction(
        line.id,
        (remote, version) => remote.linkRepayment(
          lineId: line.id,
          version: version,
          debtId: owed.debt.id,
          amountCents: cents,
          repaymentLineId: newLine,
        ),
      ),
    };
    if (!mounted) return;
    if (outcome.status == DirectStatus.done) {
      Navigator.of(context).pop(_debt ? givenBackSnack : repaidSnack);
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
    // A refusal brings the advance as it is now.
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final item = _current(snapshot);
    final residual = _residual(item);
    final (:person, :title, :others, :candidates) = switch (item) {
      RepaidAdvance(:final owed) => (
        person: personName(snapshot, owed.advance),
        title: lineTitle(snapshot, owed.line),
        others: owed.others,
        candidates: refundCandidates(snapshot, owed),
      ),
      RepaidDebt(:final owed) => (
        person: owed.name,
        title: debtTitle(snapshot, owed),
        others: const <String>[],
        candidates: repaymentCandidates(snapshot, owed),
      ),
    };
    final line = candidates.where((one) => one.id == _lineId).firstOrNull;
    final max = line == null
        ? residual
        : math.min(residual, line.amountCents.abs());
    final left = residual - _cents;
    final over = line == null ? 0 : line.amountCents.abs() - _cents;
    final ready =
        reachable && !_saving && _cents <= max && (_cash || line != null);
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
              _debt ? givenBackTitle : repaidTitle,
              subtitle:
                  '$person · $title · residuo ${Money(residual).format()}',
            ),
            SheetField(
              icon: Symbols.payments_rounded,
              label: 'Importo',
              value: Money(_cents).format(),
              helper: left > 0
                  ? 'Resta aperto per ${Money(left).format()}.'
                  : null,
              onTap: _saving ? null : () => unawaited(_writeAmount(max)),
            ),
            if (others.isNotEmpty)
              Text(
                'Tutto il residuo, non solo la tua parte: il rimborso si '
                'divide con ${joinNames(others)} come la spesa.',
                style: variant,
              ),
            Text(
              _debt ? linkOutflowTitle : linkArrivedTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (candidates.isEmpty)
              Text(_debt ? noOutflowText : noArrivedText, style: variant)
            else
              EntryGroup(
                children: [
                  for (final one in candidates.take(_shown))
                    RadioRow(
                      key: ValueKey('arrived-${one.id}'),
                      title:
                          '${lineTitle(snapshot, one)} · '
                          '${Money(one.amountCents).abs().format()}',
                      subtitle: [
                        shortDayText(one.movementDate),
                        ?_account(snapshot, one),
                        _kind(one),
                      ].join(' · '),
                      selected: one.id == _lineId,
                      enabled: reachable && !_saving,
                      onTap: () => _change(() {
                        _lineId = one.id;
                        _cash = false;
                        _cents = math.min(residual, one.amountCents.abs());
                      }),
                    ),
                ],
              ),
            if (candidates.length > _shown)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _shown += _page),
                  child: const Text('Mostra altri'),
                ),
              ),
            if (line != null && over > 0)
              Text(
                'La riga si divide: ${Money(_cents).format()} sono '
                '${_debt ? 'la restituzione' : 'il rimborso'}, '
                '${Money(over).format()} '
                'restano ${_kind(line)}.',
                style: variant,
              ),
            EntryGroup(
              children: [
                RadioRow(
                  title: _debt ? cashPaidTitle : cashReceivedTitle,
                  subtitle: _debt ? cashPaidText : cashReceivedText,
                  selected: _cash,
                  enabled: reachable && !_saving,
                  onTap: () => _change(() {
                    _cash = true;
                    _lineId = null;
                  }),
                ),
                if (_cash)
                  DetailEntry(
                    icon: Symbols.calendar_today_rounded,
                    title: 'Data',
                    value: shortDayText(isoDate(_date)),
                    onTap: _saving ? null : () => unawaited(_pickDate()),
                  ),
              ],
            ),
            if (_error case final error?) SheetError(error),
            if (!reachable) Text(needsConnection, style: variant),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.fab),
              ),
              onPressed: ready ? () => unawaited(_confirm(line)) : null,
              child: const Text('Conferma'),
            ),
          ],
        ),
      ),
    );
  }

  String _kind(CachedLine line) => switch (line.kind) {
    null => 'da classificare',
    final kind => kindLabel(kind, line.amountCents),
  };

  String? _account(FinanceSnapshot snapshot, CachedLine line) {
    final accounts = snapshot.accounts;
    final account =
        accounts[snapshot.transactions[line.transactionId]?.accountId];
    return account == null ? null : accountLabel(accounts.values, account);
  }
}
