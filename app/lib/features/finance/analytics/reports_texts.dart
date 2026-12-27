import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/household/household_dates.dart';

/// Texts of G2 (`docs/spec/analisi.md`).
const reportsTitle = 'Report';
const tagsTitle = 'Viaggi ed etichette';
const noTagsText = 'Qui trovi il totale delle spese con lo stesso tag';
const deductionsTitle = 'Spese per il 730';
const deductionsNote =
    'Chi può detrarre dipende dal documento e da chi ha pagato: '
    'verifica con chi prepara il 730.';
const onlySharedNote = 'Solo condivise';
const exportTitle = 'Esporta';
const exportNote = "Contiene solo ciò che vedi tu nell'app.";
const reportsErrorText = 'Non riesco a caricare i report';
const reportsOfflineText =
    'I report non sono ancora stati aperti su questo telefono.';

/// "Nessuna spesa per il 730 nel 2027".
String noDeductionsText(int year) => 'Nessuna spesa per il 730 nel $year';

/// "Tutte le etichette (7)".
String allTagsLabel(int count) => 'Tutte le etichette ($count)';

/// "4 spese", "1 spesa".
String expensesText(int count) => count == 1 ? '1 spesa' : '$count spese';

/// "Salute", "Animali › Veterinario".
String deductionLabel(Deduction row) => row.category == null
    ? 'Senza categoria'
    : [?row.parent, row.category].join(' › ');

/// "Pagate da te", "Pagate da Bruno".
String paidByText(AnalysisOverview overview, String memberId) =>
    memberId == overview.memberId
    ? 'Pagate da te'
    : 'Pagate da ${incomeMemberName(overview, memberId)}';

/// "Dal 1° gennaio al 18 settembre 2027": two days of the same year.
String reportDays(DateTime from, DateTime to) {
  String day(DateTime date) => formatItalianDayInYear(date, date);
  String article(DateTime date, String plain, String elided) =>
      date.day == 8 || date.day == 11 ? elided : '$plain ';
  return '${article(from, 'Dal', "Dall'")}${day(from)} '
      '${article(to, 'al', "all'")}${day(to)} ${to.year}';
}
