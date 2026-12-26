import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/period_sheet.dart';
import 'package:homemade/features/finance/analytics/report_exporter.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// What to say of an export that did not open the share sheet; null when it
/// did.
String? exportErrorText(ExportOutcome outcome) => switch (outcome) {
  ExportOutcome.shared || ExportOutcome.cancelled => null,
  ExportOutcome.empty => 'Niente da esportare in questo periodo',
  ExportOutcome.offline => analysisOfflineTitle,
  ExportOutcome.failed => 'Non riesco a creare il file: riprova',
};

/// The sheet "Esporta" (G2.3, `docs/spec/analisi.md`): what, of which
/// period, and "Condividi" that opens the share sheet of the system.
class ExportSheet extends ConsumerStatefulWidget {
  const new({required this.start, required this.today, super.key});

  /// The own start date: there is nothing before it.
  final DateTime start;
  final DateTime today;

  @override
  ConsumerState<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<ExportSheet> {
  ReportExport _export = ReportExport.movements;
  late AnalysisPeriod _movements = AnalysisPeriod.month(widget.today);
  late AnalysisPeriod _year = AnalysisPeriod.year(widget.today);
  bool _running = false;
  String? _error;

  AnalysisPeriod get _period =>
      _export == ReportExport.movements ? _movements : _year;

  String get _periodText =>
      _period.kind == AnalysisPeriodKind.year &&
          _export != ReportExport.movements
      ? 'Anno ${_period.label}'
      : _period.label;

  Future<void> _choosePeriod() async {
    final chosen = await showDetailSheet<AnalysisPeriod>(
      context,
      (context) => AnalysisPeriodSheet(
        initial: _period,
        start: widget.start,
        today: widget.today,
        kinds: _export.kinds,
        action: 'Scegli',
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (_export == ReportExport.movements) {
        _movements = chosen;
      } else {
        _year = chosen;
      }
      _error = null;
    });
  }

  Future<void> _share() async {
    setState(() {
      _running = true;
      _error = null;
    });
    final outcome = await ref
        .read(reportExporterProvider)
        .run(_export, _period, wanted: () => mounted);
    if (!mounted) return;
    final error = exportErrorText(outcome);
    if (error == null) return Navigator.of(context).pop();
    setState(() {
      _running = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
            const SheetTitle(exportTitle),
            RadioGroup<ReportExport>(
              groupValue: _export,
              onChanged: (export) => setState(() {
                _export = export ?? _export;
                _error = null;
              }),
              child: EntryGroup(
                children: [
                  for (final export in ReportExport.values)
                    Material(
                      color: scheme.surfaceContainerHigh,
                      child: RadioListTile<ReportExport>(
                        value: export,
                        enabled: !_running,
                        controlAffinity: ListTileControlAffinity.trailing,
                        contentPadding: const EdgeInsets.only(
                          left: AppSpacing.md,
                          right: AppSpacing.xs,
                        ),
                        title: Text(export.title),
                        subtitle: Text(export.description),
                      ),
                    ),
                ],
              ),
            ),
            _PeriodField(
              text: _periodText,
              onTap: _running ? null : () => unawaited(_choosePeriod()),
            ),
            if (_error case final error?)
              SheetError(error)
            else
              Text(
                exportNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
              ),
              onPressed: _running ? null : () => unawaited(_share()),
              icon: _running
                  ? const SizedBox.square(
                      dimension: AppSizes.iconSmall,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Symbols.ios_share_rounded),
              label: Text(_running ? 'Preparo il file…' : 'Condividi'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Periodo" with the one chosen; it opens the sheet of the periods.
class _PeriodField extends StatelessWidget {
  const new({required this.text, required this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: scheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.inner),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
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
                        Text(
                          'Periodo',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(text, style: theme.textTheme.bodyLarge?.amount),
                      ],
                    ),
                  ),
                  Icon(
                    Symbols.arrow_drop_down_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
