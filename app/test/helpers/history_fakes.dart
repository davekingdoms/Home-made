import 'dart:math' as math;

import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/history/history_repository.dart';

/// The lines of the trend charts, without a server: none by default.
class FakeHistoryRepository implements HistoryRepository {
  new({this.totals = const {}, this.lines = const {}});

  Map<HistoryKind, HistoryLine> totals;

  /// By the id of the account, the investment or the piggy bank.
  Map<String, HistoryLine> lines;

  /// When set, every read throws it.
  Exception? error;

  /// "totals", or the kind and the id read.
  final reads = <String>[];

  @override
  Future<Map<HistoryKind, HistoryLine>> readTotals(DateTime today) async {
    reads.add('totals');
    if (error case final error?) throw error;
    return totals;
  }

  @override
  Future<HistoryLine?> read(HistoryKind kind, String id, DateTime today) async {
    reads.add('${kind.name} $id');
    if (error case final error?) throw error;
    return lines[id];
  }
}

/// An invented account up to [today], [days] days long, that ends with
/// [cents]: an income each month, spent a little each day.
HistoryLine accountLine(
  DateTime today, {
  required int cents,
  int days = 120,
  int income = 180000,
  int? estimatedDays,
}) {
  final first = DateTime(today.year, today.month, today.day - days + 1);
  final values = [cents];
  for (var index = 1; index < days; index++) {
    final day = DateTime(today.year, today.month, today.day - index + 1);
    final spent = income ~/ 30 + (math.sin(index * 1.7) * income / 45).round();
    values.add(values.last + spent - (day.day == 27 ? income : 0));
  }
  return HistoryLine(
    firstDay: first,
    cents: values.reversed.toList(),
    estimatedUntil: estimatedDays == null
        ? null
        : DateTime(first.year, first.month, first.day + estimatedDays - 1),
  );
}

/// An invented investment up to [today] that ends with [cents] and
/// [costCents], with a purchase of [bought] on the way.
HistoryLine investmentLine(
  DateTime today, {
  required int cents,
  required int costCents,
  int bought = 50000,
  int days = 120,
}) {
  final start = days ~/ 2;
  int wave(int index) =>
      (math.sin(index / 9) * cents / 120 + math.sin(index) * cents / 700)
          .round() -
      (days - 1 - index) * cents ~/ 6000;
  final change = [
    for (var index = 0; index < days; index++) wave(index) - wave(days - 1),
  ];
  return HistoryLine(
    firstDay: DateTime(today.year, today.month, today.day - days + 1),
    cents: [
      for (final (index, value) in change.indexed)
        cents + value - (index < start ? bought : 0),
    ],
    costCents: [
      for (var index = 0; index < days; index++)
        costCents - (index < start ? bought : 0),
    ],
    changeCents: change,
  );
}

/// An invented piggy bank up to [today]: [steps] by how many days ago.
HistoryLine piggyBankLine(DateTime today, Map<int, int> steps) {
  final days = steps.keys.reduce(math.max) + 1;
  return HistoryLine(
    firstDay: DateTime(today.year, today.month, today.day - days + 1),
    cents: [
      for (var ago = days - 1; ago >= 0; ago--)
        steps.entries
            .where((step) => step.key >= ago)
            .fold(0, (sum, step) => sum + step.value),
    ],
  );
}
