import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/category_chart.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/highlight_segments.dart';
import 'package:homemade/design/month_columns.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A card of the Analysis: the title and the rows under it.
class AnalysisCard extends StatelessWidget {
  const new({
    required this.children,
    this.title,
    this.bottom = AppSpacing.xs,
    super.key,
  });

  final String? title;
  final List<Widget> children;

  /// Space under the last row: less than on the other sides, because a row
  /// has room of its own.
  final double bottom;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.cardPadding,
        AppSpacing.cardPadding,
        AppSpacing.cardPadding,
        bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?) AnalysisCardTitle(title),
          ...children,
        ],
      ),
    ),
  );
}

/// The title of an [AnalysisCard].
class AnalysisCardTitle extends StatelessWidget {
  const new(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// A row of a card: what it is with a line under it, the amount on the
/// right with one under it.
class AnalysisRow extends StatelessWidget {
  const new({
    required this.title,
    required this.amount,
    this.subtitle,
    this.amountNote,
    this.divider = true,
    this.onTap,
    super.key,
  });

  final String title;
  final String? subtitle;
  final String amount;
  final String? amountNote;

  /// The line over the row.
  final bool divider;
  final VoidCallback? onTap;

  static const _minHeight = 60.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.amount.copyWith(
      color: scheme.onSurfaceVariant,
    );
    // Side by side, with a large text, the words would break.
    final large =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    final what = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyLarge,
        ),
        if (subtitle case final subtitle?) Text(subtitle, style: small),
      ],
    );
    final howMuch = Column(
      crossAxisAlignment: large
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      spacing: 2,
      children: [
        Text(amount, style: theme.textTheme.bodyLarge?.listAmount),
        if (amountNote case final note?) Text(note, style: small),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divider
            ? Border(top: BorderSide(color: scheme.outlineVariant))
            : null,
      ),
      child: MergeSemantics(
        child: Semantics(
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: large
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [what, howMuch],
                      )
                    : Row(
                        spacing: AppSpacing.sm,
                        children: [
                          Expanded(child: what),
                          howMuch,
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

/// The number at the top (G1.2) with the comparison, and the choice between
/// the whole amounts and the own part or "Ti resta".
class SpendingHero extends StatelessWidget {
  const new({
    required this.state,
    required this.overview,
    required this.numbers,
    required this.spending,
    required this.onPart,
    super.key,
  });

  final AnalysisState state;
  final AnalysisOverview overview;
  final AnalysisNumbers numbers;
  final AnalysisSpending spending;
  final ValueChanged<AnalysisPart> onPart;

  /// The band of the card, as in the board of G1.
  static const _band = HighlightBand(
    offset: Offset(236, -110),
    size: Size(92, 360),
  );

  @override
  Widget build(BuildContext context) => HighlightCard(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      18,
      AppSpacing.lg,
      AppSpacing.lg,
    ),
    band: _band,
    // Inside the card the text styles of the theme are white.
    child: Builder(builder: _content),
  );

  Widget _content(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final faint = context.appColors.suPrimarioTenue;
    final small = text.bodySmall?.amount.copyWith(color: faint);
    final shared = state.shownView == AnalysisView.shared;
    final difference = spending.differenceCents;
    final left = numbers.leftCents;
    final title = shared ? 'Spese condivise' : 'Le tue spese';
    final total = Money(spending.cents).format();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: '$title: $total',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: small),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(total, style: text.displaySmall?.amount),
              ),
            ],
          ),
        ),
        if (difference != null)
          Text(
            averageText(difference, state.period, numbers.today),
            style: withWeight(text.bodyMedium!.amount, FontWeight.w500),
          ),
        if (shared && overview.activeMembers > 2)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(involvedNote, style: small),
          ),
        if (shared) ...[
          const SizedBox(height: 14),
          HighlightSegments(
            values: AnalysisPart.values,
            labelOf: (part) => switch (part) {
              AnalysisPart.whole => 'Importo intero',
              AnalysisPart.own => 'La mia parte',
            },
            selected: state.part,
            onSelected: onPart,
          ),
        ] else if (left != null) ...[
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: faint)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: MergeSemantics(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text('Ti resta', style: text.titleMedium),
                        Text(
                          'su ${Money(numbers.income.ownCents).format()} '
                          'di entrate',
                          style: small,
                        ),
                      ],
                    ),
                    Text(
                      Money(left).format(),
                      style: text.headlineSmall?.amount,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Rispetto a un anno fa" (G1.2): only with the same period a year before.
class YearAgoCard extends StatelessWidget {
  const new({
    required this.cents,
    required this.differenceCents,
    required this.period,
    required this.today,
    super.key,
  });

  final int cents;
  final int differenceCents;
  final AnalysisPeriod period;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnalysisCard(
      title: 'Rispetto a un anno fa',
      bottom: AppSpacing.md,
      children: [
        const SizedBox(height: 6),
        Text(
          yearDifferenceText(differenceCents),
          style: theme.textTheme.titleLarge?.amount,
        ),
        Text(
          yearAgoText(cents, period, today),
          style: theme.textTheme.bodySmall?.amount.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// "Per categoria" (G1.4), as the user chose in Aspetto.
class CategoriesCard extends StatelessWidget {
  const new({
    required this.categories,
    required this.kind,
    required this.onCategory,
    super.key,
  });

  final List<AnalysisCategory> categories;
  final CategoryChartKind kind;

  /// Opens Movimenti with the category of an id.
  final void Function(String id) onCategory;

  @override
  Widget build(BuildContext context) {
    // A category whose returns are more than its expenses takes no part of
    // the whole.
    final total = categories.fold(
      0,
      (sum, category) => category.cents > 0 ? sum + category.cents : sum,
    );
    String textOf(int cents) => kind == CategoryChartKind.donutPercent
        ? percentText(cents, total)
        : Money(cents).format();
    final others = categories
        .skip(CategoryChart.collapsed)
        .fold(0, (sum, category) => sum + category.cents);
    return AnalysisCard(
      title: 'Per categoria',
      children: [
        const SizedBox(height: AppSpacing.xxs),
        CategoryChart(
          // A period of its own starts with "Altre" closed.
          key: ValueKey(categories.length),
          donut: kind.isDonut,
          entries: [
            for (final category in categories)
              CategoryChartEntry(
                name: categoryName(category),
                value: category.cents,
                text: textOf(category.cents),
                note: overAverageText(category, short: kind.isDonut),
                semanticLabel: [
                  categoryName(category),
                  Money(category.cents).format(),
                  percentText(category.cents, total),
                  ?overAverageText(category),
                ].join(', '),
                onTap: switch (category.id) {
                  final id? => () => onCategory(id),
                  null => null,
                },
              ),
          ],
          othersText: textOf(others),
        ),
      ],
    );
  }
}

/// "Ultimi 3 mesi" (G1.5) with their total; two at the start of a member.
class MonthsCard extends StatelessWidget {
  const new({required this.months, required this.today, super.key});

  final List<({DateTime month, int cents})> months;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = Money(months.fold(0, (sum, month) => sum + month.cents))
        .format();
    return AnalysisCard(
      bottom: 14,
      children: [
        MergeSemantics(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            children: [
              AnalysisCardTitle('Ultimi ${months.length} mesi'),
              Text(
                total,
                semanticsLabel: 'Totale: $total',
                style: theme.textTheme.titleMedium?.listAmount,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        MonthColumns([
          for (final (:month, :cents) in months)
            MonthColumn(
              value: cents,
              amount: Money(cents).formatRounded(),
              label: monthColumnLabel(month, today),
            ),
        ]),
      ],
    );
  }
}

/// "Le tue entrate" (G1.6), and the total of the household under them.
class IncomeCard extends StatelessWidget {
  const new({required this.income, required this.onTotal, super.key});

  final AnalysisIncome income;
  final VoidCallback onTotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final own = Money(income.ownCents).format();
    return AnalysisCard(
      children: [
        Semantics(
          label: 'Le tue entrate: $own',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text('Le tue entrate', style: theme.textTheme.titleMedium),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(own, style: theme.textTheme.headlineMedium?.amount),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Divider(
          height: 1,
          thickness: 1,
          color: theme.colorScheme.outlineVariant,
        ),
        MergeSemantics(
          child: Semantics(
            button: income.members.isNotEmpty,
            child: InkWell(
              onTap: income.members.isEmpty ? null : onTotal,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Row(
                  spacing: AppSpacing.sm,
                  children: [
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        children: [
                          Text(
                            'Totale della casa',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: variant,
                            ),
                          ),
                          Text(
                            Money(income.cents).format(),
                            style: withWeight(
                              theme.textTheme.bodyLarge!.amount,
                              FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (income.members.isNotEmpty)
                      Icon(Symbols.chevron_right_rounded, color: variant),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (income.partial)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(
              partialIncomeNote,
              style: theme.textTheme.bodySmall?.copyWith(color: variant),
            ),
          ),
      ],
    );
  }
}

/// "Rate in corso" (G1.7): the plans of the view, with what is left to pay.
class InstallmentsCard extends StatelessWidget {
  const new({
    required this.plans,
    required this.ownPart,
    required this.onPlan,
    super.key,
  });

  final List<OpenInstallments> plans;

  /// Whether the amounts are the own part.
  final bool ownPart;

  /// Opens E6, only for the own plans.
  final void Function(String planId) onPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    int leftOf(OpenInstallments plan) =>
        ownPart ? plan.ownLeftCents : plan.leftCents;
    final total = plans.fold(0, (sum, plan) => sum + leftOf(plan));
    return AnalysisCard(
      title: 'Rate in corso',
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.xxs,
            bottom: AppSpacing.xs,
          ),
          child: MergeSemantics(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              children: [
                Text(
                  'Ancora da pagare',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  Money(total).format(),
                  style: theme.textTheme.titleLarge?.amount,
                ),
              ],
            ),
          ),
        ),
        for (final plan in plans)
          AnalysisRow(
            title: plan.merchant ?? 'Piano a rate',
            subtitle: [
              dayMonth(plan.nextDate),
              Money(ownPart ? plan.ownNextCents : plan.nextCents).format(),
            ].join(' · '),
            amount: Money(leftOf(plan)).format(),
            amountNote: '${plan.paid} di ${plan.count} pagate',
            onTap: plan.isOwner ? () => onPlan(plan.planId) : null,
          ),
      ],
    );
  }
}

/// "Spese ricorrenti" (G1.8) of the view.
class RecurringCard extends StatelessWidget {
  const new({
    required this.expenses,
    required this.ownPart,
    required this.today,
    required this.onExpense,
    super.key,
  });

  final List<RecurringExpense> expenses;
  final bool ownPart;
  final DateTime today;
  final void Function(RecurringExpense expense) onExpense;

  @override
  Widget build(BuildContext context) => AnalysisCard(
    title: 'Spese ricorrenti',
    children: [
      const SizedBox(height: AppSpacing.xxs),
      for (final (index, expense) in expenses.indexed)
        AnalysisRow(
          title: expense.counterparty,
          subtitle: aroundText(expense.nextDate, today),
          amount: Money(ownPart ? expense.ownCents : expense.cents).format(),
          divider: index > 0,
          onTap: () => onExpense(expense),
        ),
    ],
  );
}
