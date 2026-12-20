import 'package:flutter/foundation.dart';

/// An amount typed with the keypad, as the sheet of the amount of H2 does:
/// euros, then optionally a comma and up to two digits; always positive.
@immutable
class TypedAmount {
  const new([this.text = '']);

  /// [cents] as typed: "47,30", "15"; empty for zero.
  factory cents(int cents) {
    final absolute = cents.abs();
    if (absolute == 0) return const TypedAmount();
    final rest = absolute % 100;
    return TypedAmount(
      rest == 0
          ? '${absolute ~/ 100}'
          : '${absolute ~/ 100},${rest.toString().padLeft(2, '0')}',
    );
  }

  /// At most seven digits of euros.
  static const maxEuroDigits = 7;

  final String text;

  int get value {
    if (text.isEmpty) return 0;
    final [euros, ...rest] = text.split(',');
    final cents = rest.isEmpty ? '00' : rest.single.padRight(2, '0');
    return int.parse(euros.isEmpty ? '0' : euros) * 100 + int.parse(cents);
  }

  bool get hasSeparator => text.contains(',');

  TypedAmount digit(int digit) {
    final parts = text.split(',');
    if (parts.length == 2 && parts[1].length == 2) return this;
    if (parts.length == 1 && parts[0].length >= maxEuroDigits) return this;
    return TypedAmount(text == '0' ? '$digit' : '$text$digit');
  }

  TypedAmount separator() =>
      hasSeparator ? this : TypedAmount(text.isEmpty ? '0,' : '$text,');

  TypedAmount backspace() =>
      text.isEmpty ? this : TypedAmount(text.substring(0, text.length - 1));

  @override
  bool operator ==(Object other) => other is TypedAmount && other.text == text;

  @override
  int get hashCode => text.hashCode;
}
