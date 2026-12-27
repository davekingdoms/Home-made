import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

const noPriceText = 'senza prezzo';
const waitingPriceText = 'prezzo da confermare';
const priceNotReadText = 'prezzo non letto';

/// The card "Investimenti" of H1 (`docs/spec/investimenti.md`, section 3):
/// the total with its gain, a row for each investment not archived,
/// "Aggiorna i prezzi" and "Aggiungi".
class InvestmentsCard extends StatelessWidget {
  const new({
    required this.investments,
    required this.total,
    required this.today,
    required this.onOpen,
    required this.onUpdatePrices,
    required this.onAdd,
    super.key,
  });

  final List<Investment> investments;
  final InvestmentsTotal total;
  final DateTime today;
  final ValueChanged<String> onOpen;

  /// Null offline.
  final VoidCallback? onUpdatePrices;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xxs,
      children: [
        Text(investmentsTitle, style: theme.textTheme.titleMedium),
        Text(
          "${gainText(total.gainCents, total.gainBp)} dall'acquisto",
          style: theme.textTheme.bodySmall?.amount.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final value = Text(
      Money(total.valueCents).format(),
      style: theme.textTheme.bodyLarge?.listAmount,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.cardPadding,
          bottom: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.cardPadding,
              ),
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [head, value],
                    )
                  : Row(
                      spacing: AppSpacing.md,
                      children: [
                        Expanded(child: head),
                        value,
                      ],
                    ),
            ),
            for (final investment in investments)
              InvestmentRow(
                investment: investment,
                today: today,
                onTap: () => onOpen(investment.id),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Wrap(
                children: [
                  TextButton(
                    onPressed: onUpdatePrices,
                    child: const Text(updatePricesLabel),
                  ),
                  TextButton(
                    onPressed: onAdd,
                    child: const Text(addInvestmentLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row of an investment: name, weight and day of the price on the left,
/// value and gain on the right (under the name with large text).
class InvestmentRow extends StatelessWidget {
  const new({
    required this.investment,
    required this.today,
    required this.onTap,
    super.key,
  });

  final Investment investment;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final date = investment.priceDate;
    final stale =
        date != null && investment.shares > 0 && isStalePrice(date, today);
    // What the owner has to look at comes before the day of the price.
    final notice = investment.archived
        ? null
        : investment.waitingPrice != null
        ? waitingPriceText
        : investment.autoError != null
        ? priceNotReadText
        : null;
    final warning = stale || notice != null;
    final color = warning ? context.appColors.avviso : variant;
    final small = theme.textTheme.bodySmall;
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          investment.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyLarge,
        ),
        Text.rich(
          TextSpan(
            style: small?.copyWith(color: variant),
            children: [
              if (investment.weightBp case final weight?)
                TextSpan(text: '${formatBasisPoints(weight)} · '),
              if (warning)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: Icon(
                      notice == null
                          ? Symbols.schedule_rounded
                          : Symbols.error_rounded,
                      size: 14,
                      color: color,
                    ),
                  ),
                ),
              TextSpan(
                text:
                    notice ??
                    (date == null ? noPriceText : 'prezzo ${ofDay(date)}'),
                style: TextStyle(color: color),
              ),
            ],
          ),
        ),
      ],
    );
    final value = Text(
      Money(investment.valueCents).format(),
      style: theme.textTheme.bodyLarge?.listAmount,
    );
    final gain = GainLabel(investment.gainCents);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.cardPadding,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              const RoundIcon(Symbols.monitoring_rounded),
              Expanded(
                child: large
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [texts, value, gain],
                      )
                    : texts,
              ),
              if (!large)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [value, gain],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
