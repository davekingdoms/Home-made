import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/amount_field.dart';
import 'package:material_ui/material_ui.dart';

/// The amount of the open sheet, dialog or screen.
Finder amountInput() => find
    .descendant(of: find.byType(AmountField), matching: find.byType(TextField))
    .last;

/// Writes [text] in the amount in place of what it has, with the keyboard.
Future<void> typeAmount(WidgetTester tester, String text) async {
  await tester.enterText(amountInput(), text);
  await tester.pumpAndSettle();
}

/// What is written in the amount.
String amountTyped(WidgetTester tester) =>
    tester.widget<TextField>(amountInput()).controller!.text;
