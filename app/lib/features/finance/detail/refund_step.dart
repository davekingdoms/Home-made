import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/detail/settle_sheet.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// The category of the incomes for the refunds, by its name in the initial
/// list (`docs/spec/categorie.md`, section 8); null when the household
/// renamed or archived it.
CachedCategory? refundsCategory(FinanceSnapshot snapshot) => snapshot
    .categories
    .values
    .where(
      (category) =>
          category.kind == 'income' &&
          category.scope == 'shared' &&
          !category.archived &&
          category.name.trim().toLowerCase() == 'rimborsi',
    )
    .firstOrNull;

/// "Rimborso" of E5 (E5.3): which refund it is. In the budget, the return to
/// a shop (an expense with a positive amount) and what somebody gave back (an
/// income, Rimborsi); out of it, the refund of an advance ([_AdvanceStep])
/// and the one of an expense made before the start date.
class RefundStep extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.detail,
    required this.line,
    required this.state,
    required this.onBack,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final TransactionDetail detail;
  final DetailLine line;

  /// The choices of the line now.
  final LineState state;
  final VoidCallback onBack;

  @override
  ConsumerState<RefundStep> createState() => _RefundStepState();
}

class _RefundStepState extends ConsumerState<RefundStep> {
  bool _advance = false;

  @override
  Widget build(BuildContext context) {
    if (_advance) {
      return _AdvanceStep(
        snapshot: widget.snapshot,
        detail: widget.detail,
        line: widget.line,
        onBack: () => setState(() => _advance = false),
      );
    }
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final owner = widget.detail.owner;
    final currency = widget.detail.transaction?.currency ?? Money.euro;
    final euro = currency == Money.euro;
    final amount = Money(widget.line.line.amountCents, currency: currency);
    final advanceReason = !owner
        ? payerOnlyText
        : !euro
        ? euroOnlyText
        : !reachable
        ? needsConnection
        : openAdvances(snapshot).isEmpty
        ? 'Nessun anticipo aperto'
        : null;
    final refunds = refundsCategory(snapshot);
    final state = widget.state;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          StepTitle(
            'Che rimborso è?',
            subtitle: 'Rimborso · ${amount.format()}',
            onBack: widget.onBack,
          ),
          const GroupLabel('Conta nel bilancio'),
          EntryGroup(
            children: [
              ChoiceRow(
                icon: Symbols.assignment_return_rounded,
                title: 'Reso di un negozio',
                description: 'Abbassa la spesa nella sua categoria',
                selected: state.kind == 'expense' && !state.excludedFromBudget,
                onTap: () =>
                    Navigator.of(context)
                        .pop(const BudgetRefundPicked('expense')),
              ),
              ChoiceRow(
                icon: Symbols.currency_exchange_rounded,
                title: 'Mi hanno rimborsato',
                description: refunds == null
                    ? 'Soldi che ti restituiscono: è un’entrata'
                    : 'Soldi che ti restituiscono: entrata, categoria '
                          '${refunds.name}',
                selected:
                    state.kind == 'income' &&
                    !state.excludedFromBudget &&
                    refunds != null &&
                    state.categoryId == refunds.id,
                onTap: () => Navigator.of(context)
                    .pop(BudgetRefundPicked('income', categoryId: refunds?.id)),
              ),
            ],
          ),
          const GroupLabel('Fuori dal bilancio'),
          EntryGroup(
            children: [
              ChoiceRow(
                icon: Symbols.person_add_rounded,
                title: 'Per un anticipo',
                description:
                    advanceReason ??
                    'Da una persona esterna per cui avevi pagato',
                selected: false,
                enabled: advanceReason == null,
                onTap: () => setState(() => _advance = true),
              ),
              ChoiceRow(
                icon: Symbols.event_busy_rounded,
                title: "Spesa prima dell'inizio",
                description: owner
                    ? 'Per una spesa fatta prima della data di inizio'
                    : payerOnlyText,
                selected: state.kind == 'refund',
                enabled: owner,
                onTap: () =>
                    Navigator.of(context).pop(const KindPicked('refund')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The title of a step of the sheet, with the arrow to the one before.
class StepTitle extends StatelessWidget {
  const new(
    this.title, {
    required this.subtitle,
    required this.onBack,
    super.key,
  });

  final String title;
  final String subtitle;

  /// Null: the arrow is off.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Indietro',
        onPressed: onBack,
        icon: const Icon(Symbols.arrow_back_rounded),
      ),
      Expanded(child: SheetTitle(title, subtitle: subtitle)),
    ],
  );
}

/// The name of a group of choices of a step.
class GroupLabel extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// "Per un anticipo": the open advances the own member has a share of or
/// paid (only with the network, `link_refund`). A line larger than what is
/// left of the advance is split: the rest is an income with its category, or
/// stays as it was.
class _AdvanceStep extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.detail,
    required this.line,
    required this.onBack,
  });

  final FinanceSnapshot snapshot;
  final TransactionDetail detail;
  final DetailLine line;
  final VoidCallback onBack;

  @override
  ConsumerState<_AdvanceStep> createState() => _AdvanceStepState();
}

class _AdvanceStepState extends ConsumerState<_AdvanceStep> {
  String? _advance;

  /// The category of the income the rest becomes; null: it stays as it was.
  String? _restCategory;

  /// The new line of the refund when the line is split: the same id when
  /// the call goes again.
  String _refundLineId = const Uuid().v4();
  bool _saving = false;
  String? _error;

  CachedLine get _line => widget.line.line;

  Future<void> _chooseRestCategory(
    FinanceSnapshot snapshot,
    int restCents,
  ) async {
    final id = await showCategorySheet(
      context,
      snapshot: snapshot,
      kind: 'income',
      shared: false,
      subtitle:
          '${lineTitle(snapshot, _line)} · riga Entrata · '
          '${Money(restCents).format()}',
      selected: _restCategory,
    );
    if (id != null && mounted) setState(() => _restCategory = id);
  }

  Future<void> _link(OpenAdvance chosen) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final split = _line.amountCents > chosen.residual;
    final category = _restCategory;
    final outcome = await ref
        .read(financeControllerProvider.notifier)
        .lineAction(
          _line.id,
          (remote, version) => remote.linkRefund(
            lineId: _line.id,
            version: version,
            advanceId: chosen.advance.id,
            amountCents: split ? chosen.residual : _line.amountCents,
            refundLineId: split ? _refundLineId : null,
            rest: split && category != null
                ? {
                    'category_id': category,
                    'shares': const PayerOnlyShares().toJson(),
                    'tag_ids': const <String>[],
                  }
                : null,
          ),
        );
    if (!mounted) return;
    if (outcome.status == DirectStatus.done) {
      Navigator.of(context).pop(const RefundLinked());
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
    final scheme = theme.colorScheme;
    // A refused link brings the advances as they are now.
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final euro =
        (widget.detail.transaction?.currency ?? Money.euro) == Money.euro;
    final open = openAdvances(snapshot);
    final chosen = open.where((one) => one.advance.id == _advance).firstOrNull;
    final rest = chosen == null ? 0 : _line.amountCents - chosen.residual;
    final variant = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final canLink = reachable && euro && !_saving;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          StepTitle(
            'Per un anticipo',
            subtitle:
                'Da una persona esterna · '
                '${Money(_line.amountCents).format()}',
            onBack: _saving ? null : widget.onBack,
          ),
          const GroupLabel('Abbina a un anticipo'),
          if (!euro)
            Text('Solo in euro per ora', style: variant)
          else if (!reachable)
            Text(needsConnection, style: variant)
          else if (open.isEmpty)
            Text('Nessun anticipo aperto', style: variant),
          if (open.isNotEmpty)
            EntryGroup(
              children: [
                for (final one in open)
                  RadioRow(
                    title:
                        '${one.advance.contactName} · '
                        '${lineTitle(snapshot, one.line)}',
                    subtitle:
                        '${shortDayText(one.line.movementDate)} · restano '
                        '${Money(one.residual).format()} di '
                        '${Money(one.advance.expectedCents).format()}',
                    selected: one.advance.id == _advance,
                    enabled: canLink,
                    onTap: () => setState(() {
                      _advance = one.advance.id;
                      _refundLineId = const Uuid().v4();
                      _error = null;
                    }),
                  ),
              ],
            ),
          if (chosen != null &&
              SettleOffer.fits(snapshot, chosen.advance.contactId))
            SettleOffer(
              snapshot: snapshot,
              contactId: chosen.advance.contactId,
              line: _line,
              enabled: canLink,
            ),
          if (chosen != null && rest < 0)
            Text('Resta aperto per ${Money(-rest).format()}.', style: variant),
          if (chosen != null && rest > 0) ...[
            Text(
              'La riga si divide: ${Money(chosen.residual).format()} sono il '
              'rimborso, ${Money(rest).format()} ${_restText()}.',
              style: variant,
            ),
            if (_line.kind == null)
              EntryGroup(
                children: [
                  DetailEntry(
                    icon: Symbols.category_rounded,
                    title: 'Categoria del resto',
                    value:
                        categoryLabel(snapshot, _restCategory) ?? 'Facoltativa',
                    strongValue: _restCategory != null,
                    onTap: _saving
                        ? null
                        : () => unawaited(_chooseRestCategory(snapshot, rest)),
                  ),
                ],
              ),
          ],
          if (_error case final error?) SheetError(error),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.fab),
            ),
            onPressed: chosen != null && canLink
                ? () => unawaited(_link(chosen))
                : null,
            child: const Text('Abbina'),
          ),
        ],
      ),
    );
  }

  /// What the rest of a split line is after the link.
  String _restText() => switch (_line.kind) {
    null when _restCategory == null => 'restano da classificare',
    null => 'diventano Entrata',
    final kind => 'restano ${kindLabel(kind, _line.amountCents)}',
  };
}
