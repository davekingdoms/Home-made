import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show InvestmentSheet;
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show rowTitle;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the links between the savings and the piggy banks
/// (`docs/spec/riepilogo-saldi.md`, C4; `docs/spec/dettaglio.md`, E1.2).
const linkMovementLabel = 'Collega un movimento';
const linkMovementNote =
    'I tuoi movimenti di tipo Risparmio non ancora in un salvadanaio. '
    "Un'uscita entra, un'entrata esce.";
const noSavingsText =
    'Nessun movimento da collegare: classifica un movimento come Risparmio e '
    'lo trovi qui.';
const moreSavingsLabel = 'Mostra altri';
const piggyBankChoiceTitle = 'Salvadanaio';
const noPiggyBankChoice = 'Nessuno';
const _page = 10;

/// The own savings in euro that are in no piggy bank of [data], the newest
/// first.
List<CachedLine> savingsToLink(FinanceSnapshot snapshot, PiggyBanksData data) {
  final linked = {
    for (final bank in data.banks)
      for (final entry in bank.entries) ?entry.lineId,
  };
  return [
    for (final line in snapshot.lines)
      if (line.kind == 'saving' &&
          line.paidByMemberId == snapshot.memberId &&
          !linked.contains(line.id) &&
          !snapshot.queued.contains(line.transactionId) &&
          snapshot.transactions[line.transactionId]?.currency == Money.euro)
        line,
  ]..sort((a, b) => b.movementDate.compareTo(a.movementDate));
}

/// "Collega un movimento": a tap puts the saving in [bank]. It pops true
/// when saved.
class LinkSavingSheet extends ConsumerStatefulWidget {
  const new({required this.bank, super.key});

  final PiggyBank bank;

  @override
  ConsumerState<LinkSavingSheet> createState() => _LinkSavingSheetState();
}

class _LinkSavingSheetState extends ConsumerState<LinkSavingSheet> {
  int _shown = _page;
  bool _saving = false;
  String? _error;

  Future<void> _link(CachedLine line) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await ref
        .read(piggyBanksControllerProvider.notifier)
        .save(
          (repository) =>
              repository.linkSaving(lineId: line.id, bankId: widget.bank.id),
        );
    if (!mounted) return;
    if (outcome.saved) return Navigator.of(context).pop(true);
    setState(() {
      _saving = false;
      _error = piggyBankRefusal(outcome);
    });
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final data = ref.watch(
      piggyBanksControllerProvider.select((state) => state.data),
    );
    final today = ref.read(wallClockProvider)();
    final savings = snapshot == null || data == null
        ? const <CachedLine>[]
        : savingsToLink(snapshot, data);
    return InvestmentSheet(
      children: [
        SheetTitle(linkMovementLabel, subtitle: widget.bank.name),
        Text(savings.isEmpty ? noSavingsText : linkMovementNote, style: small),
        if (savings.isNotEmpty)
          EntryGroup(
            children: [
              for (final line in savings.take(_shown))
                _SavingRow(
                  title: rowTitle(line, snapshot!),
                  subtitle: [
                    _day(DateTime.parse(line.movementDate), today),
                    ?accountName(
                      snapshot.accounts,
                      snapshot.transactions[line.transactionId]?.accountId,
                    ),
                  ].join(' · '),
                  // As it changes the piggy bank.
                  cents: -line.amountCents,
                  onTap: _saving ? null : () => unawaited(_link(line)),
                ),
            ],
          ),
        if (savings.length > _shown)
          TextButton(
            onPressed: () => setState(() => _shown += _page),
            child: const Text(moreSavingsLabel),
          ),
        if (_error case final error?) SheetError(error),
      ],
    );
  }
}

String _day(DateTime date, DateTime today) =>
    date.year == today.year ? dayMonth(date) : dayMonthYear(date);

class _SavingRow extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.cents,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final int cents;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => PiggyBankRow(
    title: title,
    subtitle: subtitle,
    cents: cents,
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    onTap: onTap,
  );
}

/// A row with who or what, a line under it and what it changes: the
/// history of C4.1, the savings to link.
class PiggyBankRow extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.cents,
    this.color,
    this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final int cents;
  final Color? color;
  final VoidCallback? onTap;

  static const _minHeight = 60.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = Text(
      Money(cents).format(sign: MoneySign.always),
      style: theme.textTheme.bodyLarge?.listAmount,
    );
    // Beside a large text the amount would break its words: under it.
    final large =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    return Material(
      color: color ?? theme.colorScheme.surfaceContainerLow,
      child: MergeSemantics(
        child: Semantics(
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  spacing: AppSpacing.sm,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.bodyLarge),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.amount.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (large) amount,
                        ],
                      ),
                    ),
                    if (!large) amount,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the choice of a piggy bank gives back: null for "Nessuno".
typedef PiggyBankChoice = ({String? bankId});

/// "Salvadanaio" of E1: one of [banks], or none. Null when it is closed.
Future<PiggyBankChoice?> showPiggyBankChoice(
  BuildContext context, {
  required List<PiggyBank> banks,
  required String? selected,
  required String subtitle,
}) => showDetailSheet<PiggyBankChoice>(
  context,
  (context) => InvestmentSheet(
    children: [
      SheetTitle(piggyBankChoiceTitle, subtitle: subtitle),
      EntryGroup(
        children: [
          for (final bank in banks)
            RadioRow(
              title: bank.name,
              subtitle: progressText(bank),
              selected: bank.id == selected,
              onTap: () => Navigator.of(context).pop((bankId: bank.id)),
            ),
          RadioRow(
            title: noPiggyBankChoice,
            selected: selected == null,
            onTap: () => Navigator.of(context).pop((bankId: null)),
          ),
        ],
      ),
    ],
  ),
);
