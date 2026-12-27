import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// An amount in euro while it is typed: euros, then optionally a comma and
/// up to two digits; always positive. The screens read the [cents], never
/// the text.
class AmountController extends TextEditingController {
  /// Starts from [cents], without their sign; empty for zero.
  new([int cents = 0]) : super.fromValue(_valueOf(cents));

  int get cents => centsOfAmount(text);

  /// Writes [cents], all selected: a digit typed replaces them.
  set cents(int cents) => value = _valueOf(cents);

  /// Whether something is written, also "0".
  bool get isTyped => text.isNotEmpty;

  static TextEditingValue _valueOf(int cents) {
    final text = amountText(cents);
    return TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
  }
}

/// [cents] as they are typed, without the sign: "47,30", "15"; empty for
/// zero.
String amountText(int cents) {
  final absolute = cents.abs();
  if (absolute == 0) return '';
  final rest = absolute % 100;
  return rest == 0
      ? '${absolute ~/ 100}'
      : '${absolute ~/ 100},${rest.toString().padLeft(2, '0')}';
}

/// The cents of [text] as [AmountInput] lets it be written: "12,5" is 1250,
/// "12," is 1200, nothing is 0.
int centsOfAmount(String text) {
  if (text.isEmpty) return 0;
  final [euros, ...rest] = text.split(',');
  final cents = rest.isEmpty ? '00' : rest.single.padRight(2, '0');
  return int.parse(euros.isEmpty ? '0' : euros) * 100 + int.parse(cents);
}

/// Lets through at most seven digits of euros, one comma and two digits
/// after it. The dot of the keyboard becomes the comma, a comma alone "0,",
/// and the zeros in front go.
class AmountInput extends TextInputFormatter {
  const new({this.max});

  /// The most it can be, in cents: beyond it the field gets this amount.
  final int? max;

  static final _amount = RegExp(r'^\d{0,7}(,\d{0,2})?$');
  static final _leadingZeros = RegExp(r'^0+(?=\d)');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text
        .replaceAll('.', ',')
        .replaceFirst(_leadingZeros, '');
    if (text.startsWith(',')) text = '0$text';
    if (!_amount.hasMatch(text)) return oldValue;
    final max = this.max;
    if (max != null && centsOfAmount(text) > max) text = amountText(max);
    if (text.length == newValue.text.length) {
      return newValue.copyWith(text: text);
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
