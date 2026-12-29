import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/trend_chart.dart';
import 'package:homemade/design/trend_periods.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of `docs/spec/grafici.md`.
const todayLabel = 'oggi';
const costLabel = 'Costo';
const valueLabel = 'Valore';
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

/// "in 3 mesi", or "dal 2 gen" when there is less than the period.
String changePeriodText(
  HistorySlice slice,
  HistoryPeriod period,
  DateTime today,
) => slice.whole || period.changeText == null
    ? _onDay('dal', slice.firstDay, today)
    : period.changeText!;

/// What the screen reader says of a chart: period, first and last value,
/// lowest and highest with their day.
String historySemantics(
  HistorySlice slice,
  HistoryPeriod period,
  DateTime today,
) {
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
  return [
    'Andamento, ${changePeriodText(slice, period, today)}',
    'da ${at(0)} a ${Money(cents.last).format()} oggi',
    'minimo ${at(low)}',
    'massimo ${at(high)}',
  ].join('; ');
}

/// The chart of a line, without the periods: the pages of H1 share them.
class HistoryLineChart extends ConsumerWidget {
  const new(
    this.line, {
    this.highlighted = false,
    this.dragReads = true,
    super.key,
  });

  final HistoryLine line;

  /// On the card at the top of H1.
  final bool highlighted;

  /// False where a drag changes the page.
  final bool dragReads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(
      historyControllerProvider.select((state) => state.period),
    );
    final today = dateOnly(ref.read(wallClockProvider)());
    final slice = line.slice(period);
    return TrendChart(
      values: slice.cents,
      secondValues: slice.costCents,
      valueName: valueLabel,
      secondName: costLabel,
      estimated: slice.estimated,
      startLabel: historyDay(slice.firstDay, today),
      endLabel: todayLabel,
      dayLabelOf: (index) => index == slice.cents.length - 1
          ? todayLabel
          : historyDay(slice.dayAt(index), today),
      semanticLabel: historySemantics(slice, period, today),
      highlighted: highlighted,
      dragReads: dragReads,
    );
  }
}

/// Up to which day a line is computed from the movements; nothing when the
/// part on the screen is all kept.
class HistoryNote extends ConsumerWidget {
  const new(this.line, {super.key});

  final HistoryLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(
      historyControllerProvider.select((state) => state.period),
    );
    final slice = line.slice(period);
    if (slice.estimated == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Text(
      estimatedText(
        slice.dayAt(slice.estimated - 1),
        dateOnly(ref.read(wallClockProvider)()),
      ),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// The periods of the charts, one choice for all of them.
class HistoryPeriods extends ConsumerWidget {
  const new({this.highlighted = false, super.key});

  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TrendPeriods(
    values: HistoryPeriod.values,
    labelOf: (period) => period.label,
    selected: ref.watch(
      historyControllerProvider.select((state) => state.period),
    ),
    onSelected: (period) => unawaited(
      ref.read(historyControllerProvider.notifier).choosePeriod(period),
    ),
    highlighted: highlighted,
  );
}

/// The chart of a line with its periods, for H2, H7 and C4.1.
class HistoryChart extends StatelessWidget {
  const new(this.line, {super.key});

  final HistoryLine line;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      HistoryLineChart(line),
      const HistoryPeriods(),
      HistoryNote(line),
    ],
  );
}

/// "+120,00 € in 3 mesi", under a total of H1.
class HistoryChange extends ConsumerWidget {
  const new(this.line, {this.withoutPayments = false, super.key});

  final HistoryLine line;

  /// Of the investments: the purchases are not a gain.
  final bool withoutPayments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(
      historyControllerProvider.select((state) => state.period),
    );
    final today = dateOnly(ref.read(wallClockProvider)());
    final slice = line.slice(period);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.amount.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final text = changePeriodText(slice, period, today);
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
