import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/export_sheet.dart';
import 'package:homemade/features/finance/analytics/reports_controller.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Paths of a tag (G2.1) and of the expenses for the 730 (G2.2).
String tagReportPath(String tagId) => '$reportsPath/tags/$tagId';
const deductionsPath = '$reportsPath/deductions';

/// Report (G2, `docs/spec/analisi.md`): the tags, the expenses for the 730
/// and the export.
class ReportsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool _allTags = false;

  /// Tags shown before "Tutte le etichette".
  static const _collapsed = 3;

  @override
  Widget build(BuildContext context) => ReportPage(
    title: reportsTitle,
    year: (today) => today.year,
    builder: (context, state, overview, today) {
      final tags = state.tags!;
      final ownPart = ref.watch(
        analysisControllerProvider.select(
          (state) => state.part == AnalysisPart.own,
        ),
      );
      final deductions = state.deductions[today.year];
      return [
        AnalysisCard(
          title: tagsTitle,
          children: [
            const SizedBox(height: AppSpacing.xxs),
            if (tags.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  noTagsText,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final (index, tag)
                in tags.take(_allTags ? tags.length : _collapsed).indexed)
              AnalysisRow(
                title: tag.name,
                subtitle: [
                  daysLabel(tag.firstDate, tag.lastDate),
                  if (ownPart && !overview.alone) 'La mia parte',
                ].join(' · '),
                amount: Money(
                  ownPart || overview.alone ? tag.ownCents : tag.cents,
                ).format(),
                divider: index > 0,
                onTap: () => context.go(tagReportPath(tag.tagId)),
              ),
            if (tags.length > _collapsed)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, AppSizes.minTouchTarget),
                    ),
                    onPressed: () => setState(() => _allTags = !_allTags),
                    child: Text(
                      _allTags ? 'Mostra meno' : allTagsLabel(tags.length),
                    ),
                  ),
                ),
              ),
          ],
        ),
        _LinkCard(
          icon: Symbols.receipt_rounded,
          title: deductionsTitle,
          subtitle: 'Anno ${today.year}',
          amount: deductions == null
              ? null
              : Money(deductionsTotal(deductions)).format(),
          onTap: () => context.go(deductionsPath),
        ),
        _LinkCard(
          icon: Symbols.ios_share_rounded,
          title: exportTitle,
          subtitle: 'Tabella o PDF',
          onTap: state.freshness == HubFreshness.offline
              ? null
              : () => unawaited(
                  showDetailSheet<void>(
                    context,
                    (context) =>
                        ExportSheet(start: overview.startDate, today: today),
                  ),
                ),
        ),
      ];
    },
  );
}

/// A card with one row that opens something; without [onTap] it is off,
/// because there is no network.
class _LinkCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.amount,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: AnalysisRow(
      icon: icon,
      title: title,
      subtitle: onTap == null ? analysisOfflineTitle : subtitle,
      amount: amount,
      divider: false,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.cardPadding,
        vertical: AppSpacing.md,
      ),
      onTap: onTap,
    ),
  );
}

/// A screen of the reports: its bar, what to say while there is nothing to
/// show, and the cards of [builder] once the reports are read.
class ReportPage extends ConsumerStatefulWidget {
  const new({
    required this.title,
    required this.year,
    required this.builder,
    super.key,
  });

  final String title;

  /// The year of the expenses for the 730 to read, on a day.
  final int Function(DateTime today) year;

  /// The cards, with the tags of the state never null.
  final List<Widget> Function(
    BuildContext context,
    ReportsState state,
    AnalysisOverview overview,
    DateTime today,
  )
  builder;

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  DateTime get _today => dateOnly(ref.read(wallClockProvider)());

  Future<void> _read() =>
      ref.read(reportsControllerProvider.notifier).read(widget.year(_today));

  @override
  void initState() {
    super.initState();
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_read());
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reportsControllerProvider);
    final overview = ref.watch(
      analysisControllerProvider.select((state) => state.overview),
    );
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _read,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              AppSpacing.xs,
              AppSpacing.screenMargin,
              AppSpacing.xl,
            ),
            children: [
              ContentColumn(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.cardGap,
                  children: overview == null || state.tags == null
                      ? [_missing(state)]
                      : _today.isBefore(overview.startDate)
                      ? [
                          NotStartedMessage(
                            start: overview.startDate,
                            today: _today,
                          ),
                        ]
                      : [
                          if (state.freshness
                              case HubFreshness.offline ||
                                  HubFreshness.notUpdated)
                            AnalysisFreshnessChip(state.freshness),
                          ...widget.builder(context, state, overview, _today),
                        ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _missing(ReportsState state) => switch (state.freshness) {
    HubFreshness.loading => const AnalysisLoading(),
    HubFreshness.offline => const AnalysisMessage(
      icon: Symbols.cloud_off_rounded,
      title: analysisOfflineTitle,
      text: reportsOfflineText,
    ),
    HubFreshness.fresh || HubFreshness.notUpdated => AnalysisMessage(
      icon: Symbols.error_rounded,
      title: reportsErrorText,
      action: FilledButton(
        onPressed: () => unawaited(_read()),
        child: const Text('Riprova'),
      ),
    ),
  };
}
