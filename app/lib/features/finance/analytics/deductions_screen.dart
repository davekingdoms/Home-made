import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/export_sheet.dart';
import 'package:homemade/features/finance/analytics/report_exporter.dart';
import 'package:homemade/features/finance/analytics/reports_controller.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/analytics/reports_screen.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show defaultCategoryIcon, macroIcons;
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show transactionsPath;
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// "Spese per il 730" (G2.2, `docs/spec/analisi.md`): the ones of a year by
/// payer and category, at their whole amount.
class DeductionsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<DeductionsScreen> createState() => _DeductionsScreenState();
}

class _DeductionsScreenState extends ConsumerState<DeductionsScreen> {
  /// Null for the current one.
  int? _year;
  bool _exporting = false;

  void _choose(int year) {
    setState(() => _year = year);
    unawaited(ref.read(reportsControllerProvider.notifier).read(year));
  }

  Future<void> _export(int year) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    final outcome = await ref
        .read(reportExporterProvider)
        .run(
          ReportExport.deductions,
          AnalysisPeriod.year(DateTime(year)),
          wanted: () => mounted,
        );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (exportErrorText(outcome) case final text?) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)),
        );
    }
  }

  void _openCategory(
    int year,
    Deduction row,
    String categoryId, {
    required bool own,
  }) {
    ref
        .read(transactionsViewControllerProvider.notifier)
        .openForDeductions(
          year,
          paidBy: row.paidByMemberId,
          categoryId: categoryId,
          own: own,
        );
    context.go(transactionsPath);
  }

  @override
  Widget build(BuildContext context) => ReportPage(
    title: deductionsTitle,
    year: (today) => _year ?? today.year,
    builder: (context, state, overview, today) {
      final year = _year ?? today.year;
      final rows = state.deductions[year];
      final offline = state.freshness == HubFreshness.offline;
      return [
        _YearRow(
          year: year,
          first: overview.startDate.year,
          last: today.year,
          onChosen: _choose,
        ),
        if (rows == null)
          switch (state.freshness) {
            HubFreshness.loading ||
            HubFreshness.fresh => const AnalysisLoading(),
            HubFreshness.offline => const AnalysisMessage(
              icon: Symbols.cloud_off_rounded,
              title: analysisOfflineTitle,
              text: reportsOfflineText,
            ),
            HubFreshness.notUpdated => AnalysisMessage(
              icon: Symbols.error_rounded,
              title: reportsErrorText,
              action: FilledButton(
                onPressed: () => _choose(year),
                child: const Text('Riprova'),
              ),
            ),
          }
        else if (rows.isEmpty)
          AnalysisMessage(
            icon: Symbols.receipt_rounded,
            title: noDeductionsText(year),
          )
        else ...[
          for (final payer in deductionsByPayer(rows))
            _PayerCard(
              payer: payer,
              overview: overview,
              onRow: (row, categoryId) => _openCategory(
                year,
                row,
                categoryId,
                own: payer.memberId == overview.memberId,
              ),
            ),
          const _Note(deductionsNote),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
            ),
            onPressed: offline || _exporting
                ? null
                : () => unawaited(_export(year)),
            icon: const Icon(Symbols.ios_share_rounded),
            label: const Text('Esporta in PDF'),
          ),
        ],
      ];
    },
  );
}

/// The year with the arrows, from the start date to today.
class _YearRow extends StatelessWidget {
  const new({
    required this.year,
    required this.first,
    required this.last,
    required this.onChosen,
  });

  final int year;
  final int first;
  final int last;
  final ValueChanged<int> onChosen;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      IconButton(
        tooltip: 'Anno precedente',
        onPressed: year > first ? () => onChosen(year - 1) : null,
        icon: const Icon(Symbols.chevron_left_rounded),
      ),
      Semantics(
        liveRegion: true,
        child: Text(
          '$year',
          style: Theme.of(context).textTheme.titleMedium?.amount,
        ),
      ),
      IconButton(
        tooltip: 'Anno successivo',
        onPressed: year < last ? () => onChosen(year + 1) : null,
        icon: const Icon(Symbols.chevron_right_rounded),
      ),
    ],
  );
}

/// What a member paid: the total and the categories.
class _PayerCard extends StatelessWidget {
  const new({required this.payer, required this.overview, required this.onRow});

  final PayerDeductions payer;
  final AnalysisOverview overview;
  final void Function(Deduction row, String categoryId) onRow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnalysisCard(
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                paidByText(overview, payer.memberId),
                style: theme.textTheme.titleMedium,
              ),
              if (payer.memberId != overview.memberId)
                Text(
                  onlySharedNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  Money(payer.cents).format(),
                  style: theme.textTheme.headlineMedium?.amount,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final row in payer.rows)
          AnalysisRow(
            icon:
                macroIcons[(row.parent ?? row.category)?.toLowerCase()] ??
                defaultCategoryIcon,
            title: deductionLabel(row),
            subtitle: expensesText(row.expenses),
            amount: Money(row.cents).format(),
            onTap: switch (row.categoryId) {
              final id? => () => onRow(row, id),
              null => null,
            },
          ),
      ],
    );
  }
}

/// A remark under the numbers.
class _Note extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppRadii.inner),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Icon(
              Symbols.info_rounded,
              size: AppSizes.iconSmall,
              color: scheme.onSurfaceVariant,
            ),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
