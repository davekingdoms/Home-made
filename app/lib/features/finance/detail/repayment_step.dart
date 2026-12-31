import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/detail/refund_step.dart';
import 'package:homemade/features/finance/detail/settle_sheet.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// "Restituzione" of E5 (`docs/spec/debiti.md`, section 3): the open debts
/// to the people outside the household, and the one this outflow gives back,
/// in part or whole (only with the network, `link_repayment`). A line larger
/// than what is left is split: the rest is an expense with its category, or
/// stays as it was.
class RepaymentStep extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.line,
    required this.onBack,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final DetailLine line;
  final VoidCallback onBack;

  @override
  ConsumerState<RepaymentStep> createState() => _RepaymentStepState();
}

class _RepaymentStepState extends ConsumerState<RepaymentStep> {
  String? _debt;

  /// The category of the expense the rest becomes; null: it stays as it
  /// was.
  String? _restCategory;

  /// The new line of the repayment when the line is split: the same id when
  /// the call goes again.
  String _repaymentLineId = const Uuid().v4();
  bool _saving = false;
  String? _error;

  CachedLine get _line => widget.line.line;

  int get _cents => _line.amountCents.abs();

  Future<void> _link(OwedDebt chosen) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final split = _cents > chosen.residual;
    final category = _restCategory;
    final outcome = await ref
        .read(financeControllerProvider.notifier)
        .lineAction(
          _line.id,
          (remote, version) => remote.linkRepayment(
            lineId: _line.id,
            version: version,
            debtId: chosen.debt.id,
            amountCents: split ? chosen.residual : _cents,
            repaymentLineId: split ? _repaymentLineId : null,
            rest: split && category != null ? restJson(category) : null,
          ),
        );
    if (!mounted) return;
    if (outcome.status == DirectStatus.done) {
      Navigator.of(context).pop(const RepaymentLinked());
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
    // A refused link brings the debts as they are now.
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final open = openDebts(snapshot);
    final chosen = open.where((one) => one.debt.id == _debt).firstOrNull;
    final rest = chosen == null ? 0 : _cents - chosen.residual;
    final canLink = reachable && !_saving;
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
            'Restituzione',
            subtitle: 'A una persona esterna · ${Money(_cents).format()}',
            onBack: _saving ? null : widget.onBack,
          ),
          const GroupLabel('Cosa stai restituendo?'),
          if (!reachable)
            Text(needsConnection, style: variant)
          else if (open.isEmpty)
            Text(noOpenDebtsText, style: variant),
          if (open.isNotEmpty)
            EntryGroup(
              children: [
                for (final one in open)
                  RadioRow(
                    key: ValueKey('debt-${one.debt.id}'),
                    title: '${one.name} · ${debtTitle(snapshot, one)}',
                    subtitle:
                        '${shortDayText(one.date)} · restano '
                        '${Money(one.residual).format()} di '
                        '${Money(one.totalCents).format()}',
                    selected: one.debt.id == _debt,
                    enabled: canLink,
                    onTap: () => setState(() {
                      _debt = one.debt.id;
                      _repaymentLineId = const Uuid().v4();
                      _error = null;
                    }),
                  ),
              ],
            ),
          if (chosen != null &&
              SettleOffer.fits(snapshot, chosen.debt.contactId))
            SettleOffer(
              snapshot: snapshot,
              contactId: chosen.debt.contactId,
              line: _line,
              enabled: canLink,
            ),
          if (chosen != null && rest < 0)
            Text(
              'Resta da restituire ${Money(-rest).format()}.',
              style: variant,
            ),
          if (chosen != null && rest > 0)
            RestChoice(
              snapshot: snapshot,
              line: _line,
              linkedCents: chosen.residual,
              linkedText: 'la restituzione',
              restCents: rest,
              category: _restCategory,
              onCategory: _saving
                  ? null
                  : (id) => setState(() => _restCategory = id),
            ),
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
}

/// Without an open debt.
const noOpenDebtsText = 'Non devi soldi a nessuno.';

/// The argument `rest` of `link_repayment` and `settle_person`: what a
/// movement has over takes [category], only of the own member.
Map<String, Object?> restJson(String category) => {
  'category_id': category,
  'shares': const PayerOnlyShares().toJson(),
  'tag_ids': const <String>[],
};

/// The text of a refusal of the functions of the debts.
String debtRefusal(String? key) => switch (key) {
  'invalid_amount' => "l'importo non va più bene per questa riga",
  'not_found' => "il movimento non c'è più",
  _ => refusalText(key),
};

/// What a line has over after a link: how it is split and, for a line to
/// classify, the category of the rest, an income or an expense by its sign.
class RestChoice extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.line,
    required this.linkedCents,
    required this.linkedText,
    required this.restCents,
    required this.category,
    required this.onCategory,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final CachedLine line;
  final int linkedCents;

  /// "la restituzione", "il pareggio".
  final String linkedText;
  final int restCents;
  final String? category;

  /// Null while it saves.
  final ValueChanged<String>? onCategory;

  String get _kind => line.amountCents > 0 ? 'income' : 'expense';

  String get _restText => switch (line.kind) {
    null when category == null => 'restano da classificare',
    null => 'diventano ${kindLabel(_kind, line.amountCents)}',
    final kind => 'restano ${kindLabel(kind, line.amountCents)}',
  };

  Future<void> _choose(BuildContext context) async {
    final id = await showCategorySheet(
      context,
      snapshot: snapshot,
      kind: _kind,
      shared: false,
      subtitle:
          '${lineTitle(snapshot, line)} · riga '
          '${kindLabel(_kind, line.amountCents)} · '
          '${Money(restCents).format()}',
      selected: category,
    );
    if (id != null) onCategory?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        Text(
          'La riga si divide: ${Money(linkedCents).format()} sono '
          '$linkedText, ${Money(restCents).format()} $_restText.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (line.kind == null)
          EntryGroup(
            children: [
              DetailEntry(
                icon: Symbols.category_rounded,
                title: 'Categoria del resto',
                value: categoryLabel(snapshot, category) ?? 'Facoltativa',
                strongValue: category != null,
                onTap: onCategory == null
                    ? null
                    : () => unawaited(_choose(context)),
              ),
            ],
          ),
      ],
    );
  }
}
