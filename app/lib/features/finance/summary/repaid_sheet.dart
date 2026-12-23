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
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart' show RadioRow;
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

/// "Segna come rimborsato" (C3): how much came back, all that is left by
/// default, and where from: an own inflow (`link_refund`) or cash
/// (`save_cash_refund`). It pops the text of the snackbar.
class RepaidSheet extends ConsumerStatefulWidget {
  const new({required this.snapshot, required this.owed, super.key});

  final FinanceSnapshot snapshot;
  final OwedAdvance owed;

  @override
  ConsumerState<RepaidSheet> createState() => _RepaidSheetState();
}

class _RepaidSheetState extends ConsumerState<RepaidSheet> {
  /// Inflows listed at first; "Mostra altri" adds as many.
  static const _page = 5;

  late int _cents = widget.owed.residual;
  String? _lineId;
  bool _cash = false;
  late DateTime _date = _today;
  int _shown = _page;

  /// The movement in cash, or the new line of the refund: the same id when
  /// the call goes again with the same choices.
  String _newId = const Uuid().v4();
  bool _saving = false;
  String? _error;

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

  Future<void> _confirm(OwedAdvance owed, CachedLine? line) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller = ref.read(financeControllerProvider.notifier);
    final id = _newId;
    final cents = _cents;
    final Direct<Object> outcome;
    if (line == null) {
      outcome = await controller.advanceAction(
        owed.advance,
        (remote, _) => remote.saveCashRefund(
          id: id,
          advanceId: owed.advance.id,
          amountCents: cents,
          date: isoDate(_date),
        ),
      );
    } else {
      outcome = await controller.lineAction(
        line.id,
        (remote, version) => remote.linkRefund(
          lineId: line.id,
          version: version,
          advanceId: owed.advance.id,
          amountCents: cents,
          refundLineId: cents < line.amountCents ? id : null,
        ),
      );
    }
    if (!mounted) return;
    if (outcome.status == DirectStatus.done) {
      Navigator.of(context).pop(repaidSnack);
      return;
    }
    setState(() {
      _saving = false;
      _error = directMessage(outcome, done: '', refusal: advanceRefusal);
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
    final owed = owedAdvances(snapshot).firstWhere(
      (one) => one.advance.id == widget.owed.advance.id,
      orElse: () => widget.owed,
    );
    final candidates = refundCandidates(snapshot, owed);
    final line = candidates.where((one) => one.id == _lineId).firstOrNull;
    final max = line == null
        ? owed.residual
        : math.min(owed.residual, line.amountCents);
    final left = owed.residual - _cents;
    final over = line == null ? 0 : line.amountCents - _cents;
    final ready =
        reachable && !_saving && _cents <= max && (_cash || line != null);
    final title = lineTitle(snapshot, owed.line);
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
              repaidTitle,
              subtitle:
                  '${personName(snapshot, owed.advance)} · $title · residuo '
                  '${Money(owed.residual).format()}',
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
            if (owed.others.isNotEmpty)
              Text(
                'Tutto il residuo, non solo la tua parte: il rimborso si '
                'divide con ${joinNames(owed.others)} come la spesa.',
                style: variant,
              ),
            Text(
              linkArrivedTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (candidates.isEmpty)
              Text(noArrivedText, style: variant)
            else
              EntryGroup(
                children: [
                  for (final one in candidates.take(_shown))
                    RadioRow(
                      key: ValueKey('arrived-${one.id}'),
                      title:
                          '${lineTitle(snapshot, one)} · '
                          '${Money(one.amountCents).format()}',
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
                        _cents = math.min(owed.residual, one.amountCents);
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
                'La riga si divide: ${Money(_cents).format()} sono il '
                'rimborso, ${Money(over).format()} '
                'restano ${_kind(line)}.',
                style: variant,
              ),
            EntryGroup(
              children: [
                RadioRow(
                  title: cashReceivedTitle,
                  subtitle: cashReceivedText,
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
              onPressed: ready ? () => unawaited(_confirm(owed, line)) : null,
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
