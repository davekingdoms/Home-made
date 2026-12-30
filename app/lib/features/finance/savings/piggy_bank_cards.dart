import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/mini_month_columns.dart';
import 'package:homemade/design/month_columns.dart';
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the cards of C1 and G1.
const allPiggyBanksLabel = 'Vedi tutti';
const emptyPiggyBanksText = 'Metti da parte per un obiettivo';
const ownPiggyBanksTitle = 'I tuoi salvadanai';
const sharedPiggyBanksTitle = 'Salvadanai condivisi';
const monthEndLabel = 'Accantonato a fine mese';

/// The card "Salvadanai" of C1 (`docs/spec/riepilogo-saldi.md`, C1.7): the
/// three with the most recent activity, or how to start.
class PiggyBanksCard extends StatelessWidget {
  const new({
    required this.data,
    required this.onAll,
    required this.onOpen,
    required this.onCreate,
    super.key,
  });

  final PiggyBanksData data;
  final VoidCallback onAll;
  final ValueChanged<String> onOpen;

  /// Null offline.
  final VoidCallback? onCreate;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = data.active;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.xs,
          bottom: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.cardPadding,
                right: AppSpacing.xs,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSizes.minTouchTarget,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          piggyBanksTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
                    if (data.banks.isNotEmpty)
                      TextButton(
                        onPressed: onAll,
                        child: const Text(allPiggyBanksLabel),
                      ),
                  ],
                ),
              ),
            ),
            if (active.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.cardPadding,
                  0,
                  AppSpacing.cardPadding,
                  AppSpacing.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.sm,
                  children: [
                    Text(
                      emptyPiggyBanksText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    FilledButton.tonal(
                      style: context.buttonStyles.tonal,
                      onPressed: onCreate,
                      child: const Text(createPiggyBankLabel),
                    ),
                  ],
                ),
              ),
            for (final bank in active.take(_shown))
              MergeSemantics(
                child: Semantics(
                  button: true,
                  child: InkWell(
                    onTap: () => onOpen(bank.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.cardPadding,
                        vertical: AppSpacing.xs,
                      ),
                      child: PiggyBankSummary(bank: bank, large: false),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "lug", "ago": the month of [date] in three letters.
String shortMonth(DateTime date) => italianMonth(date).substring(0, 3);

/// The history of G1 (`docs/spec/analisi.md`, G1.9): what each of [banks]
/// had at the end of the last months up to the one of [end].
class PiggyBanksHistoryCard extends StatelessWidget {
  const new({
    required this.title,
    required this.banks,
    required this.end,
    required this.onOpen,
    super.key,
  });

  final String title;
  final List<PiggyBank> banks;
  final DateTime end;
  final ValueChanged<String> onOpen;

  static const _minHeight = 72.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Side by side, with a large text, the words would break.
    final large =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    return AnalysisCard(
      title: title,
      children: [
        for (final (index, bank) in banks.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
              border: index == 0
                  ? null
                  : Border(
                      top: BorderSide(color: theme.colorScheme.outlineVariant),
                    ),
            ),
            child: MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: () => onOpen(bank.id),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _minHeight),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      child: _row(context, bank, large: large),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, PiggyBank bank, {required bool large}) {
    final text = Theme.of(context).textTheme;
    final months = bank.quarterOf(end);
    final last = months.lastIndexWhere((one) => !one.month.isAfter(end));
    final what = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 2,
      children: [
        Text(
          bank.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.bodyLarge,
        ),
        Text(
          Money(months[last].cents).format(),
          style: text.titleMedium?.listAmount,
        ),
      ],
    );
    final columns = MiniMonthColumns(
      [
        for (final (:month, :cents) in months)
          MonthColumn(
            value: cents,
            amount: Money(cents).format(),
            label: shortMonth(month),
          ),
      ],
      semanticLabel: monthEndLabel,
      selected: last,
    );
    return large
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xs,
            children: [what, columns],
          )
        : Row(
            spacing: AppSpacing.sm,
            children: [
              Expanded(child: what),
              columns,
            ],
          );
  }
}
