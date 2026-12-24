import 'package:homemade/features/finance/cache/finance_database.dart';

/// An instalment still to come: its number, the estimated date and the
/// cents, positive.
typedef UpcomingInstalment = ({int number, String date, int cents});

/// Days between two instalments, as the server estimates the next one.
const instalmentGapDays = 30;

/// How far a plan is (E6, `docs/spec/dettaglio.md`): the instalments paid,
/// what is left to pay and the ones to come. The amounts of the instalments
/// before the start date are not in the cache: each counts for the total
/// over the number of instalments.
class PlanProgress {
  /// [arrivedCents] are the instalments arrived as movements, positive, and
  /// [lastArrived] the date of the last one.
  factory of(
    CachedPlan plan, {
    required List<int> arrivedCents,
    String? lastArrived,
  }) {
    final count = plan.installmentsCount;
    if (plan.status == 'completed') {
      return PlanProgress._(count, 0, const []);
    }
    final before = plan.installmentsBeforeStart.clamp(0, count);
    final paid = (before + arrivedCents.length).clamp(0, count);
    final left = count - paid;
    if (left == 0) return PlanProgress._(paid, 0, const []);
    final each = plan.totalCents ~/ count;
    final toPay =
        (plan.totalCents -
                before * each -
                arrivedCents.fold<int>(0, (sum, cents) => sum + cents))
            .clamp(0, plan.totalCents);
    final first = plan.nextDueDate == null
        ? _addDays(
            lastArrived ?? plan.purchaseDate,
            lastArrived == null ? instalmentGapDays * paid : instalmentGapDays,
          )
        : DateTime.parse('${plan.nextDueDate}T00:00:00Z');
    // The last one takes the cents left.
    final upcoming = toPay ~/ left;
    return PlanProgress._(paid, toPay, [
      for (var i = 0; i < left; i++)
        (
          number: paid + i + 1,
          date: _day(first.add(Duration(days: instalmentGapDays * i))),
          cents: i == left - 1 ? toPay - upcoming * (left - 1) : upcoming,
        ),
    ]);
  }

  const new _(this.paid, this.toPayCents, this.upcoming);

  final int paid;
  final int toPayCents;
  final List<UpcomingInstalment> upcoming;

  static DateTime _addDays(String day, int days) =>
      DateTime.parse('${day}T00:00:00Z').add(Duration(days: days));

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);
}
