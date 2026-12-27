import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/amount_input.dart';

void main() {
  test('the text gives the cents', () {
    expect(centsOfAmount(''), 0);
    expect(centsOfAmount('0,'), 0);
    expect(centsOfAmount('12'), 1200);
    expect(centsOfAmount('12,'), 1200);
    expect(centsOfAmount('12,5'), 1250);
    expect(centsOfAmount('0,05'), 5);
  });

  test('the cents give the text, without the sign', () {
    expect(amountText(0), '');
    expect(amountText(1500), '15');
    expect(amountText(-4730), '47,30');
    expect(amountText(5), '0,05');
  });

  test('the first amount is all selected, to type in its place', () {
    final controller = AmountController(4730);
    addTearDown(controller.dispose);
    expect(controller.isTyped, isTrue);
    expect(controller.selection.textInside(controller.text), '47,30');
    controller.cents = 0;
    expect(controller.isTyped, isFalse);
  });

  group('the typing', () {
    String typed(String before, String after, {int? max}) =>
        AmountInput(max: max).formatEditUpdate(_at(before), _at(after)).text;

    test('takes the dot as the comma and only one of them', () {
      expect(typed('12', '12.'), '12,');
      expect(typed('12,', '12,.'), '12,');
      expect(typed('', ','), '0,');
    });

    test('drops the zeros in front', () {
      expect(typed('0', '05'), '5');
      expect(typed('', '0'), '0');
      expect(typed('0', '0,'), '0,');
    });

    test('stops at two decimals and seven digits of euros', () {
      expect(typed('1,25', '1,256'), '1,25');
      expect(typed('1234567', '12345678'), '1234567');
    });

    test('refuses letters, spaces and signs', () {
      expect(typed('12', '12a'), '12');
      expect(typed('12', '12 '), '12');
      expect(typed('', '-'), '');
    });

    test('becomes the most it can be beyond it', () {
      expect(typed('3', '31', max: 3000), '30');
      expect(typed('3', '30', max: 3000), '30');
    });

    test('keeps the cursor inside the text', () {
      final result = const AmountInput().formatEditUpdate(
        _at('1234'),
        const TextEditingValue(
          text: '12.34',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      expect(result.text, '12,34');
      expect(result.selection, const TextSelection.collapsed(offset: 3));
    });
  });
}

TextEditingValue _at(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);
