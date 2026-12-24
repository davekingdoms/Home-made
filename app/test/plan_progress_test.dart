import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/plans/plan_progress.dart';

import 'helpers/finance_fakes.dart';

void main() {
  test('one before the start date, one arrived: the last one takes the '
      'cents left', () {
    final progress = PlanProgress.of(
      planOf(
        'p',
        merchant: 'Negozio di prova',
        totalCents: 10000,
        count: 4,
        purchaseDate: '2031-01-10',
        beforeStart: 1,
        nextDueDate: '2031-03-11',
      ),
      arrivedCents: [2501],
    );
    expect(progress.paid, 2);
    expect(progress.toPayCents, 4999);
    expect(progress.upcoming, [
      (number: 3, date: '2031-03-11', cents: 2499),
      (number: 4, date: '2031-04-10', cents: 2500),
    ]);
  });

  test('without the date of the server: 30 days after the last one', () {
    final plan = planOf(
      'p',
      merchant: 'Negozio di prova',
      totalCents: 9999,
      count: 3,
      purchaseDate: '2031-01-10',
      beforeStart: 1,
    );
    expect(
      PlanProgress.of(
        plan,
        arrivedCents: [3333],
        lastArrived: '2031-02-09',
      ).upcoming.single.date,
      '2031-03-11',
    );
    expect(
      PlanProgress.of(plan, arrivedCents: []).upcoming.map((one) => one.date),
      ['2031-02-09', '2031-03-11'],
    );
  });

  test('completed: all paid, also with an instalment not linked', () {
    final progress = PlanProgress.of(
      planOf(
        'p',
        merchant: 'Negozio di prova',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-01-10',
        status: 'completed',
      ),
      arrivedCents: [3333, 3333],
    );
    expect(progress.paid, 3);
    expect(progress.toPayCents, 0);
    expect(progress.upcoming, isEmpty);
  });
}
