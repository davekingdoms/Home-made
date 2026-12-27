import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:homemade/core/links/file_sharer.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/movements_csv.dart';
import 'package:homemade/features/finance/analytics/report_pdf.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'report_exporter.g.dart';

/// What the sheet "Esporta" makes (`docs/spec/analisi.md`, G2.3).
enum ReportExport {
  movements('Movimenti', 'Tabella CSV, per Excel o Fogli'),
  year("Riepilogo dell'anno", 'PDF da stampare'),
  deductions('Spese per il 730', 'PDF da stampare');

  new(this.title, this.description);

  final String title;
  final String description;

  /// The periods it can be of: the PDFs are of a year.
  List<AnalysisPeriodKind> get kinds => this == movements
      ? AnalysisPeriodKind.values
      : const [AnalysisPeriodKind.year];
}

/// How an export ended.
enum ExportOutcome {
  /// The share sheet of the system opened.
  shared,

  /// Its screen was closed in the meantime.
  cancelled,

  /// There is nothing to write in the period.
  empty,
  offline,
  failed,
}

/// Makes the files of G2.3 from what the member sees, read again right
/// before, and hands them to the share sheet of the system.
class ReportExporter {
  const new(this._ref);

  final Ref _ref;

  static const _font = 'assets/fonts/GoogleSansFlex.ttf';
  static const Duration _timeout = AnalysisController.readTimeout;

  /// Exports [export] of [period], unless [wanted] says before the share
  /// sheet that its screen is gone. It never throws.
  Future<ExportOutcome> run(
    ReportExport export,
    AnalysisPeriod period, {
    required bool Function() wanted,
  }) async {
    try {
      if (export == ReportExport.movements) {
        // An old table would pass for the one of today.
        await _ref.read(financeControllerProvider.notifier).refresh();
        final state = _ref.read(financeControllerProvider);
        if (state.freshness != FinanceFreshness.fresh) {
          return state.reachable ? ExportOutcome.failed : ExportOutcome.offline;
        }
      }
      final file = switch (export) {
        ReportExport.movements => _movements(period),
        ReportExport.year => await _year(period),
        ReportExport.deductions => await _deductions(period.from.year),
      };
      if (!wanted()) return ExportOutcome.cancelled;
      if (file == null) return ExportOutcome.empty;
      return await _ref.read(fileSharerProvider).share(file)
          ? ExportOutcome.shared
          : ExportOutcome.failed;
    } on Object catch (error) {
      // Only its code: the message may quote the data.
      developer.log('export failed: ${remoteErrorCode(error)}', name: 'export');
      return error is! Error &&
              RemoteFailure.of(error) == RemoteFailure.connection
          ? ExportOutcome.offline
          : ExportOutcome.failed;
    }
  }

  SharedFile? _movements(AnalysisPeriod period) {
    final snapshot = _ref.read(financeControllerProvider).snapshot;
    if (snapshot == null) return null;
    final bytes = movementsCsv(snapshot, from: period.from, to: period.to);
    return bytes == null
        ? null
        : SharedFile(
            name: 'movimenti-${_nameOf(period)}.csv',
            mimeType: 'text/csv',
            bytes: bytes,
          );
  }

  Future<SharedFile?> _year(AnalysisPeriod period) async {
    final now = _ref.read(wallClockProvider)();
    final numbers = await _ref
        .read(analysisRepositoryProvider)
        .readNumbers(period.from, period.to, now)
        .timeout(_timeout);
    if (numbers.personal.categories.isEmpty &&
        numbers.whole.categories.isEmpty &&
        numbers.income.ownCents == 0) {
      return null;
    }
    final year = period.from.year;
    final pdf = await _pdf(now);
    return SharedFile(
      name: 'riepilogo-$year.pdf',
      mimeType: 'application/pdf',
      bytes: await pdf.year(year, numbers),
    );
  }

  Future<SharedFile?> _deductions(int year) async {
    final rows = await _ref
        .read(reportsRepositoryProvider)
        .readDeductions(year)
        .timeout(_timeout);
    if (rows.isEmpty) return null;
    final pdf = await _pdf(_ref.read(wallClockProvider)());
    return SharedFile(
      name: 'spese-730-$year.pdf',
      mimeType: 'application/pdf',
      bytes: await pdf.deductions(year, rows),
    );
  }

  Future<ReportPdf> _pdf(DateTime now) async {
    final overview =
        _ref.read(analysisControllerProvider).overview ??
        await _ref
            .read(analysisRepositoryProvider)
            .readOverview(now)
            .timeout(_timeout);
    return ReportPdf(
      font: await rootBundle.load(_font),
      overview: overview,
      today: dateOnly(now),
    );
  }

  /// "2027-09", "2027", "2027-08-05_2027-09-18".
  static String _nameOf(AnalysisPeriod period) => switch (period.kind) {
    AnalysisPeriodKind.month => isoDate(period.from).substring(0, 7),
    AnalysisPeriodKind.year => '${period.from.year}',
    AnalysisPeriodKind.quarter ||
    AnalysisPeriodKind.range => '${isoDate(period.from)}_${isoDate(period.to)}',
  };
}

@Riverpod(keepAlive: true)
ReportExporter reportExporter(Ref ref) => ReportExporter(ref);
