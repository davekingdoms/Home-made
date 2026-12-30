import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/trend_chart.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of `docs/spec/grafici.md`.
const todayLabel = 'oggi';
const costLabel = 'Costo';
const valueLabel = 'Valore';
const inPeriodText = 'nel periodo';
const withoutPaymentsText = 'senza i versamenti';

/// "5 feb", with the year when it is not the one of [today].
String historyDay(DateTime day, DateTime today) =>
    day.year == today.year ? dayMonth(day) : dayMonthYear(day);

/// "dal 2 gen", "dall'8 gen": [word] is "il", "al" or "dal".
String _onDay(String word, DateTime day, DateTime today) {
  final text = historyDay(day, today);
  if (day.day != 8 && day.day != 11) return '$word $text';
  return word == 'il' ? "l'$text" : "${word}l'$text";
}

/// "Punteggiato: fino al 2 gen è calcolato dai movimenti."
String estimatedText(DateTime day, DateTime today) =>
    'Punteggiato: fino ${_onDay('al', day, today)} è calcolato dai movimenti.';

/// "nel periodo", or "dal 2 gen" when nothing is known before.
String changeText(HistorySlice slice, DateTime today) =>
    slice.whole ? _onDay('dal', slice.firstDay, today) : inPeriodText;

/// What the screen reader says of a chart: since when, first and last value,
/// lowest and highest with their day.
String historySemantics(HistorySlice slice, DateTime today) {
  final cents = slice.cents;
  var low = 0;
  var high = 0;
  for (var index = 1; index < cents.length; index++) {
    if (cents[index] < cents[low]) low = index;
    if (cents[index] > cents[high]) high = index;
  }
  String at(int index) =>
      '${Money(cents[index]).format()} '
      '${_onDay('il', slice.dayAt(index), today)}';
  final end = isSameDay(slice.lastDay, today)
      ? '${Money(cents.last).format()} $todayLabel'
      : at(cents.length - 1);
  return [
    'Andamento, ${changeText(slice, today)}',
    'da ${at(0)} a $end',
    'minimo ${at(low)}',
    'massimo ${at(high)}',
  ].join('; ');
}

/// The chart of a part of a line.
class HistoryLineChart extends ConsumerWidget {
  const new(
    this.slice, {
    this.highlighted = false,
    this.dragReads = true,
    super.key,
  });

  final HistorySlice slice;

  /// On the card at the top of H1.
  final bool highlighted;

  /// False where a drag changes the page.
  final bool dragReads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = dateOnly(ref.read(wallClockProvider)());
    String dayLabel(DateTime day) =>
        isSameDay(day, today) ? todayLabel : historyDay(day, today);
    return TrendChart(
      values: slice.cents,
      secondValues: slice.costCents,
      valueName: valueLabel,
      secondName: costLabel,
      estimated: slice.estimated,
      startLabel: historyDay(slice.firstDay, today),
      endLabel: dayLabel(slice.lastDay),
      dayLabelOf: (index) => dayLabel(slice.dayAt(index)),
      semanticLabel: historySemantics(slice, today),
      highlighted: highlighted,
      dragReads: dragReads,
    );
  }
}

/// Up to which day a line is computed from the movements; nothing when the
/// part on the screen is all kept.
class HistoryNote extends ConsumerWidget {
  const new(this.slice, {super.key});

  final HistorySlice slice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (slice.estimated == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Text(
        estimatedText(
          slice.dayAt(slice.estimated - 1),
          dateOnly(ref.read(wallClockProvider)()),
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The whole line with its note, for H2, H7 and C4.1.
class HistoryChart extends StatelessWidget {
  const new(this.line, {super.key});

  final HistoryLine line;

  @override
  Widget build(BuildContext context) {
    final slice = line.all;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [HistoryLineChart(slice), HistoryNote(slice)],
    );
  }
}

/// "+120,00 € dal 2 gen", under a total.
class HistoryChange extends ConsumerWidget {
  const new(this.slice, {this.withoutPayments = false, super.key});

  final HistorySlice slice;

  /// Of the investments: the purchases are not a gain.
  final bool withoutPayments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.amount.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final text = changeText(slice, dateOnly(ref.read(wallClockProvider)()));
    return Text.rich(
      TextSpan(
        text: Money(slice.changeCents).format(sign: MoneySign.always),
        style: withWeight(
          style.copyWith(color: theme.colorScheme.onSurface),
          FontWeight.w600,
        ),
        children: [
          TextSpan(
            text: withoutPayments ? ' $text, $withoutPaymentsText' : ' $text',
            style: style,
          ),
        ],
      ),
    );
  }
}
