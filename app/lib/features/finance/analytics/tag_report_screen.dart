import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/category_chart.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/reports_controller.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/analytics/reports_screen.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show transactionsPath;
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A trip or a tag (G2.1, `docs/spec/analisi.md`): what was spent with it on
/// every day, by category.
class TagReportScreen extends ConsumerWidget {
  const new({required this.tagId, super.key});

  final String tagId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(
      reportsControllerProvider.select((state) => state.tag(tagId)?.name),
    );
    final part = ref.watch(
      analysisControllerProvider.select((state) => state.part),
    );
    return ReportPage(
      title: name ?? tagsTitle,
      year: (today) => today.year,
      builder: (context, state, overview, today) {
        final tag = state.tag(tagId);
        // Its last expense lost the tag in the meantime.
        if (tag == null) {
          return const [
            AnalysisMessage(
              icon: Symbols.sell_rounded,
              title: 'Nessuna spesa con questa etichetta',
            ),
          ];
        }
        final own = overview.alone || part == AnalysisPart.own;
        int centsOf(TagCategory category) =>
            own ? category.ownCents : category.cents;
        final categories = [...tag.categories]
          ..sort((a, b) => centsOf(b).compareTo(centsOf(a)));
        return [
          _TagHero(
            tag: tag,
            cents: own ? tag.ownCents : tag.cents,
            part: overview.alone ? null : part,
            onPart: ref.read(analysisControllerProvider.notifier).choosePart,
          ),
          AnalysisCard(
            title: 'Per categoria',
            children: [
              const SizedBox(height: AppSpacing.xxs),
              CategoryChart(
                entries: [
                  for (final category in categories)
                    CategoryChartEntry(
                      name: category.name ?? 'Senza categoria',
                      value: centsOf(category),
                      text: Money(centsOf(category)).format(),
                      semanticLabel:
                          '${category.name ?? 'Senza categoria'}, '
                          '${Money(centsOf(category)).format()}',
                      onTap: switch (category.id) {
                        final id? => () {
                          ref
                              .read(transactionsViewControllerProvider.notifier)
                              .openForTag(tagId, categoryId: id);
                          context.go(transactionsPath);
                        },
                        null => null,
                      },
                    ),
                ],
                othersText: Money(
                  categories
                      .skip(CategoryChart.collapsed)
                      .fold(0, (sum, category) => sum + centsOf(category)),
                ).format(),
              ),
            ],
          ),
        ];
      },
    );
  }
}

/// The days and the total of a tag, with the choice between the whole
/// amounts and the own part; without [part] there is no choice.
class _TagHero extends StatelessWidget {
  const new({
    required this.tag,
    required this.cents,
    required this.part,
    required this.onPart,
  });

  final TagSpending tag;
  final int cents;
  final AnalysisPart? part;
  final ValueChanged<AnalysisPart> onPart;

  @override
  Widget build(BuildContext context) => HighlightCard(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      18,
      AppSpacing.lg,
      AppSpacing.lg,
    ),
    band: SpendingHero.band,
    // Inside the card the text styles of the theme are white.
    child: Builder(
      builder: (context) {
        final text = Theme.of(context).textTheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    daysLabel(tag.firstDate, tag.lastDate, long: true),
                    style: text.bodySmall?.amount.copyWith(
                      color: context.appColors.suPrimarioTenue,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      Money(cents).format(),
                      style: text.displaySmall?.amount,
                    ),
                  ),
                ],
              ),
            ),
            if (part case final part?) ...[
              const SizedBox(height: 14),
              AnalysisPartChoice(selected: part, onSelected: onPart),
            ],
          ],
        );
      },
    ),
  );
}
