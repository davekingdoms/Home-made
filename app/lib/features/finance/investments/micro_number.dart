import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:homemade/core/money/money.dart';

/// A whole number of millionths: the shares of an investment and the price
/// of one share, in euros (`docs/spec/investimenti.md`, section 0). No
/// floating point; the products go through [BigInt], because on 64 bits
/// they can overflow.
@immutable
class MicroNumber implements Comparable<MicroNumber> {
  const new(this.micros);

  /// Decimals at least of the shares and of the prices, as the banks write
  /// them; the others show when they are not zero.
  static const shareDecimals = 3;
  static const priceDecimals = 4;

  static const _unit = 1000000;
  static const _decimals = 6;

  final int micros;

  /// What was typed, "1234,5": digits, then optionally a comma and up to six
  /// digits. Null when it is not a number above zero.
  static MicroNumber? tryParse(String text) {
    final match = RegExp(r'^(\d{1,8})(?:,(\d{0,6}))?$').firstMatch(text.trim());
    if (match == null) return null;
    final decimals = (match[2] ?? '').padRight(_decimals, '0');
    final micros = int.parse(match[1]!) * _unit + int.parse(decimals);
    return micros == 0 ? null : MicroNumber(micros);
  }

  /// The shares bought with [cents] at [price], to the thousandth: an
  /// estimate, the bank gives the exact ones. Null when they are none.
  static MicroNumber? sharesFor(int cents, MicroNumber price) {
    if (cents <= 0) return null;
    // cents / 100 euros over price / 10^6, in thousandths.
    final thousandths = _divide(
      BigInt.from(cents) * BigInt.from(10000000),
      BigInt.from(price.micros),
    );
    return thousandths == 0 ? null : MicroNumber(thousandths * 1000);
  }

  /// The price of one share when [shares] cost [cents].
  static MicroNumber? priceFor(int cents, MicroNumber shares) {
    if (cents <= 0) return null;
    final micros = _divide(
      BigInt.from(cents) * BigInt.from(10000000000),
      BigInt.from(shares.micros),
    );
    return micros == 0 ? null : MicroNumber(micros);
  }

  /// This many shares at [price], in cents, rounded to the nearest.
  int centsAt(MicroNumber price) => _divide(
    BigInt.from(micros) * BigInt.from(price.micros),
    BigInt.from(10000000000),
  );

  /// The nearest whole of [value] / [by], a half up.
  static int _divide(BigInt value, BigInt by) =>
      ((value * BigInt.two + by) ~/ (by * BigInt.two)).toInt();

  /// "1.234,500": the Italian format, with [decimals] at least.
  String format(int decimals) {
    final units = '${micros.abs() ~/ _unit}';
    var rest = '${micros.abs() % _unit}'.padLeft(_decimals, '0');
    while (rest.length > decimals && rest.endsWith('0')) {
      rest = rest.substring(0, rest.length - 1);
    }
    final grouped = units.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => '.',
    );
    return '${micros < 0 ? Money.minus : ''}$grouped,$rest';
  }

  /// "250,000".
  String get asShares => format(shareDecimals);

  /// "8,4000 €".
  String get asPrice => '${format(priceDecimals)}${Money.symbolSeparator}€';

  /// "+0,2000 €": the difference between two prices.
  String get asPriceChange => '${micros > 0 ? '+' : ''}$asPrice';

  /// "8,0255 €": an average, that has no exact value, to four decimals.
  String get asAveragePrice => MicroNumber((micros + 50) ~/ 100 * 100).asPrice;

  /// As it is typed in a field, without the dots of the thousands.
  String typed(int decimals) => format(decimals).replaceAll('.', '');

  @override
  int compareTo(MicroNumber other) => micros.compareTo(other.micros);

  @override
  bool operator ==(Object other) =>
      other is MicroNumber && other.micros == micros;

  @override
  int get hashCode => micros.hashCode;

  @override
  String toString() => 'MicroNumber($micros)';
}

/// The cents of what was typed, "100,5": null when it is not an amount.
int? tryParseCents(String text) {
  final match = RegExp(r'^(\d{1,9})(?:,(\d{0,2}))?$').firstMatch(text.trim());
  if (match == null) return null;
  return int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '').padRight(2, '0'));
}

/// [cents] as they are typed: "100,00".
String typedCents(int cents) =>
    '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';

/// "+5,00%" of [basisPoints]; without [sign], "21,00%".
String formatBasisPoints(int basisPoints, {bool sign = false}) =>
    Money(basisPoints)
        .format(sign: sign ? MoneySign.always : MoneySign.negativeOnly)
        .replaceFirst('${Money.symbolSeparator}€', '%');

/// Lets through digits, nine at most unless said, and one comma with
/// [decimals] digits after it; a dot of the keyboard becomes the comma.
class DecimalInput extends TextInputFormatter {
  new(this.decimals, {int whole = 9})
    : _allowed = RegExp('^\\d{0,$whole}(,\\d{0,$decimals})?\$');

  final int decimals;
  final RegExp _allowed;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.replaceAll('.', ',');
    return _allowed.hasMatch(text) ? newValue.copyWith(text: text) : oldValue;
  }
}
