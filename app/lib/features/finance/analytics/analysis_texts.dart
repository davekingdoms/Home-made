import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show formerMember;
import 'package:homemade/features/household/household_dates.dart';

/// Texts of G1 (`docs/spec/analisi.md`).
const noSpendingText = 'Nessuna spesa in questo periodo';
const analysisErrorText = "Non riesco a caricare l'analisi";
const analysisOfflineTitle = 'Serve la connessione';
const analysisOfflineText =
    'Questo periodo non è ancora stato aperto su questo telefono.';
const involvedNote = 'Solo le spese in cui sei coinvolto';
const partialIncomeNote = 'Comprende solo le entrate di chi le condivide';
const notRecurringLabel = 'Non è ricorrente';
const markRecurringLabel = 'Segna come ricorrente';
const seeMovementsLabel = 'Vedi i movimenti';

/// Under this a difference is "in linea": 10 € (G1.2, G1.4).
const _sameCents = 1000;

String _rounded(int cents) => Money(cents.abs()).formatRounded();

/// "82 € in più della media al 18 del mese", "In linea con la media"; the
/// day only while [period] is going on at [today].
String averageText(int differenceCents, AnalysisPeriod period, DateTime today) {
  final day = period.ongoing(today) ? ' ${toDay(today.day)} del mese' : '';
  if (differenceCents.abs() < _sameCents) return 'In linea con la media$day';
  final way = differenceCents > 0 ? 'in più' : 'in meno';
  return '${_rounded(differenceCents)} $way della media$day';
}

/// "36 € in meno", "In linea con un anno fa".
String yearDifferenceText(int differenceCents) {
  if (differenceCents.abs() < _sameCents) return 'In linea con un anno fa';
  return '${_rounded(differenceCents)} '
      '${differenceCents > 0 ? 'in più' : 'in meno'}';
}

/// "Marzo 2027, fino al 18: 1.084,00 €": what [period] was a year before.
String yearAgoText(int cents, AnalysisPeriod period, DateTime today) {
  final amount = Money(cents).format();
  final label = period.yearBefore.label;
  if (!period.ongoing(today)) return '$label: $amount';
  final month = period.kind == AnalysisPeriodKind.month
      ? ''
      : ' ${italianMonth(today)}';
  return '$label, ${upToDay(today.day)}$month: $amount';
}

/// "60 € più della media", when [category] is over its average by 10 € or
/// more; [short] in the list of the donut: "60 € in più".
String? overAverageText(AnalysisCategory category, {bool short = false}) {
  final difference = category.differenceCents;
  if (difference == null || difference < _sameCents) return null;
  return '${_rounded(difference)} ${short ? 'in più' : 'più della media'}';
}

/// "32%" of [cents] over [total].
String percentText(int cents, int total) =>
    total <= 0 ? '0%' : '${(cents * 100 / total).round()}%';

/// The name of a macro category.
String categoryName(AnalysisCategory category) =>
    category.name ?? 'Senza categoria';

/// "settembre al 18" for the month going on at [today], "luglio" otherwise.
String monthColumnLabel(DateTime month, DateTime today) {
  final name = italianMonth(month);
  final last = DateTime(month.year, month.month + 1, 0);
  final ongoing =
      month.year == today.year &&
      month.month == today.month &&
      last.isAfter(today);
  return ongoing ? '$name ${toDay(today.day)}' : name;
}

/// "verso il 3 ottobre", "verso l'8 ottobre".
String aroundText(DateTime date, DateTime today) {
  final day = formatItalianDayInYear(date, today);
  return date.day == 8 || date.day == 11 ? "verso l'$day" : 'verso il $day';
}

/// "Ogni mese", "Ogni 2 mesi", "Ogni anno".
String everyText(int months) => switch (months) {
  1 => 'Ogni mese',
  12 => 'Ogni anno',
  _ => 'Ogni $months mesi',
};

/// "3 movimenti da classificare non sono contati".
String unclassifiedNote(int count) => count == 1
    ? '1 movimento da classificare non è contato'
    : '$count movimenti da classificare non sono contati';

/// "Tu", the name of the member, "Ex membro".
String incomeMemberName(AnalysisOverview overview, String memberId) {
  if (memberId == overview.memberId) return 'Tu';
  for (final SummaryMember(:id, :name) in overview.members) {
    if (id == memberId && name != null) return name;
  }
  return formerMember;
}
