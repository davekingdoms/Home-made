/// A member in [splitCents]: their weight, as `numeric` is written ("1",
/// "0.5", "3120"), and when they joined, for the ties.
typedef SplitWeight = ({String weight, DateTime joinedAt});

/// The cents of each member for [amount] and [weights], by member id: the
/// algorithm of `split_cents` (`docs/spec/schema.md`, section 6), only for
/// the preview of the shares.
///
/// 1. Exact share = amount × weight / sum of the weights; integer part
///    towards zero.
/// 2. The cents missing go one at a time to the largest remainders.
/// 3. Ties: first [payer], then who joined first, then the smallest id.
///
/// The weights are rounded to four decimals, as Supabase saves them; the
/// shares have the sign of [amount]. No floating point: weights become whole
/// ten-thousandths, and the products [BigInt].
Map<String, int> splitCents(
  int amount,
  Map<String, SplitWeight> weights, {
  required String payer,
}) {
  if (weights.isEmpty) return const {};
  final units = {
    for (final MapEntry(:key, :value) in weights.entries)
      key: weightUnits(value.weight),
  };
  final total = units.values.fold(BigInt.zero, (sum, unit) => sum + unit);
  if (total == BigInt.zero) {
    throw ArgumentError.value(weights, 'weights', 'The weights add up to 0');
  }
  final absolute = BigInt.from(amount.abs());
  final base = <String, BigInt>{};
  final remainder = <String, BigInt>{};
  for (final MapEntry(:key, :value) in units.entries) {
    final product = absolute * value;
    base[key] = product ~/ total;
    remainder[key] = product.remainder(total);
  }
  final assigned = base.values.fold(BigInt.zero, (sum, cents) => sum + cents);
  final missing = (absolute - assigned).toInt();
  final order = units.keys.toList()
    ..sort((a, b) {
      final byRemainder = remainder[b]!.compareTo(remainder[a]!);
      if (byRemainder != 0) return byRemainder;
      if ((a == payer) != (b == payer)) return a == payer ? -1 : 1;
      final byJoin = weights[a]!.joinedAt.compareTo(weights[b]!.joinedAt);
      if (byJoin != 0) return byJoin;
      return a.compareTo(b);
    });
  final sign = amount < 0 ? -1 : 1;
  return {
    for (final (index, member) in order.indexed)
      member: sign * (base[member]!.toInt() + (index < missing ? 1 : 0)),
  };
}

/// [weight], a decimal number as `numeric` writes it, in whole
/// ten-thousandths, rounded half away from zero as Postgres rounds.
BigInt weightUnits(String weight) {
  final text = weight.trim();
  final negative = text.startsWith('-');
  final digits = negative || text.startsWith('+') ? text.substring(1) : text;
  final [whole, ...rest] = digits.split('.');
  if (rest.length > 1) throw FormatException('Not a decimal number', weight);
  final fraction = rest.isEmpty ? '' : rest.single;
  final kept = fraction.padRight(4, '0').substring(0, 4);
  var units = BigInt.parse('${whole.isEmpty ? '0' : whole}$kept');
  if (fraction.length > 4 && fraction.codeUnitAt(4) >= 0x35) {
    units += BigInt.one;
  }
  return negative ? -units : units;
}
