import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/split_cents.dart';

/// The cases of `supabase/tests/database/split_cents_test.sql`, the same in
/// Dart (`docs/spec/schema.md`, section 6). Invented members: Anna (joined
/// first), Bruno and Carla.
void main() {
  const anna = '00000000-0000-4000-8000-0000000000a1';
  const bruno = '00000000-0000-4000-8000-0000000000b1';
  const carla = '00000000-0000-4000-8000-0000000000c1';
  final today = DateTime.utc(2031, 6, 2);
  final joined = {
    anna: today.subtract(const Duration(days: 60)),
    bruno: today.subtract(const Duration(days: 30)),
    carla: today.subtract(const Duration(days: 10)),
  };
  Map<String, SplitWeight> weights(Map<String, String> values) => {
    for (final MapEntry(:key, :value) in values.entries)
      key: (weight: value, joinedAt: joined[key]!),
  };
  final equal3 = weights({anna: '1', bruno: '1', carla: '1'});

  test('10,00 at 1:1:1 paid by Bruno: Bruno 3,34, Anna 3,33, Carla 3,33', () {
    expect(splitCents(1000, equal3, payer: bruno), {
      anna: 333,
      bruno: 334,
      carla: 333,
    });
  });

  test('an expense splits the same way, with its sign', () {
    expect(splitCents(-1000, equal3, payer: bruno), {
      anna: -333,
      bruno: -334,
      carla: -333,
    });
  });

  test('0,01 among three goes to the payer', () {
    expect(splitCents(1, equal3, payer: carla), {anna: 0, bruno: 0, carla: 1});
  });

  test('0,02 among three: the payer, then the member who joined first', () {
    expect(splitCents(2, equal3, payer: carla), {anna: 1, bruno: 0, carla: 1});
  });

  test('"Per Bruno e Carla" paid by Anna: the odd cent goes to who joined '
      'first', () {
    expect(splitCents(1001, weights({bruno: '1', carla: '1'}), payer: anna), {
      bruno: 501,
      carla: 500,
    });
  });

  test('at 2:1 the larger remainder wins over the payer', () {
    expect(splitCents(1000, weights({anna: '2', bruno: '1'}), payer: bruno), {
      anna: 667,
      bruno: 333,
    });
  });

  test('decimal weights: 9,99 at 0,5:1,5', () {
    expect(
      splitCents(999, weights({anna: '0.5', bruno: '1.5'}), payer: bruno),
      {anna: 250, bruno: 749},
    );
  });

  test('at 1:1:1 the cents always add up to the amount', () {
    for (var amount = -500; amount <= 500; amount++) {
      if (amount == 0) continue;
      final sum = splitCents(
        amount,
        equal3,
        payer: anna,
      ).values.fold(0, (a, b) => a + b);
      expect(sum, amount, reason: '$amount');
    }
  });

  test('at 1:2,5:3,3333 the cents always add up to the amount', () {
    final uneven = weights({anna: '1', bruno: '2.5', carla: '3.3333'});
    for (var amount = -500; amount <= 500; amount++) {
      if (amount == 0) continue;
      final sum = splitCents(
        amount,
        uneven,
        payer: carla,
      ).values.fold(0, (a, b) => a + b);
      expect(sum, amount, reason: '$amount');
    }
  });

  test('weights are rounded to four decimals, half away from zero', () {
    expect(weightUnits('1'), BigInt.from(10000));
    expect(weightUnits('0.33335'), BigInt.from(3334));
    expect(weightUnits('0.33334'), BigInt.from(3333));
    expect(weightUnits('3120.0000'), BigInt.from(31200000));
  });
}
