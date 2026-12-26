import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// What to do with a recurring expense.
enum RecurringAction { notRecurring, movements }

/// The sheet of a recurring expense (`docs/spec/analisi.md`, G1.8): how
/// often it comes, the last charges, "Non è ricorrente" and "Vedi i
/// movimenti". It pops the action chosen.
class RecurringSheet extends StatelessWidget {
  const new({
    required this.expense,
    required this.ownPart,
    required this.today,
    super.key,
  });

  final RecurringExpense expense;
  final bool ownPart;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget button(String label, RecurringAction action) => FilledButton.tonal(
      style: context.buttonStyles.tonal,
      onPressed: () => Navigator.of(context).pop(action),
      child: Text(label, textAlign: TextAlign.center),
    );
    final buttons = [
      button(notRecurringLabel, RecurringAction.notRecurring),
      button(seeMovementsLabel, RecurringAction.movements),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            SheetTitle(
              expense.counterparty,
              subtitle:
                  '${everyText(expense.everyMonths)} · la prossima '
                  '${aroundText(expense.nextDate, today)}',
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xxs,
                ),
                child: Column(
                  children: [
                    for (final charge in expense.charges)
                      MergeSemantics(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Row(
                            spacing: AppSpacing.sm,
                            children: [
                              Expanded(
                                child: Text(
                                  formatItalianDayInYear(charge.date, today),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Text(
                                Money(ownPart ? charge.ownCents : charge.cents)
                                    .format(),
                                style: withWeight(
                                  theme.textTheme.bodyMedium!.amount,
                                  FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.xs,
                children: buttons,
              )
            else
              Row(
                spacing: 10,
                children: [
                  for (final button in buttons) Expanded(child: button),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
