// The suggested transfer to PayPal of a charge classified by hand
// (docs/spec/sincronizzazione.md, 7.5): the banner in E1, its
// confirmation with convert_paypal_charges, the dismissal, the notice of the
// Summary and its sheet. Invented data.
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:homemade/features/finance/summary/paypal_charges_sheet.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

final _now = DateTime(2031, 3, 20, 9, 40);

class _Suggestions implements TransferSuggestionRepository {
  new(this.items);

  List<TransferSuggestion> items;
  final dismissed = <String>[];

  @override
  Future<List<TransferSuggestion>> read(DateTime today) async => items;

  @override
  Future<bool> dismiss(String transactionId) async {
    dismissed.add(transactionId);
    items = [
      for (final item in items)
        if (item.transactionId != transactionId) item,
    ];
    return true;
  }
}

FakeFinanceRemote _finances() => FakeFinanceRemote()
  ..addMovement(
    transactionOf(
      't1',
      cents: -3200,
      date: '2031-03-11',
      description: 'SDD A : PAYPAL EUROPE 0001/PAYPAL ADDEBITO SDD',
      minute: 2,
    ),
    kind: 'expense',
    categoryId: groceryId,
  )
  ..addMovement(
    transactionOf(
      'p1',
      cents: -3200,
      date: '2031-03-08',
      counterparty: 'Negozio di prova',
      accountId: paypalId,
      minute: 1,
    ),
  );

final _suggestion = TransferSuggestion.fromJson(const {
  'transaction_id': 't1',
  'line_id': 'line-t1',
  'line_version': 3,
  'charge_counterparty': null,
  'charge_date': '2031-03-11',
  'charge_amount_cents': -3200,
  'paypal_account_id': paypalId,
  'funded_transaction_id': 'p1',
  'funded_counterparty': 'Negozio di prova',
  'funded_date': '2031-03-08',
  'funded_amount_cents': -3200,
  'currency': 'EUR',
});

/// A charge whose payment was not found.
final _alone = TransferSuggestion.fromJson(const {
  'transaction_id': 't2',
  'line_id': 'line-t2',
  'line_version': 1,
  'charge_counterparty': null,
  'charge_date': '2031-03-05',
  'charge_amount_cents': -5500,
  'paypal_account_id': paypalId,
  'funded_transaction_id': null,
  'funded_counterparty': null,
  'funded_date': null,
  'funded_amount_cents': null,
  'currency': 'EUR',
});

void main() {
  usePhoneWindow();

  test('the texts of the notice and of the payment', () {
    expect(
      suggestionsTitle(1),
      '1 addebito verso PayPal classificato come spesa',
    );
    expect(
      suggestionsTitle(2),
      '2 addebiti verso PayPal classificati come spese',
    );
    expect(
      suggestionPayment(_suggestion, _now),
      'Negozio di prova · 8 marzo · ${const Money(3200).format()}',
    );
  });

  testWidgets('E1: "Trasforma in giroconto" confirms with the PayPal '
      'account and the funded payment', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance);
    await pumpApp(
      tester,
      location: detailPath('t1'),
      now: _now,
      finance: finance,
      classification: server,
      transferSuggestions: _Suggestions([_suggestion]),
    );
    expect(find.text(suggestionTitle), findsOneWidget);
    expect(
      find.text('Negozio di prova · 8 marzo · ${const Money(3200).format()}'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, suggestionConfirm));
    await tester.pumpAndSettle();
    expect(find.text(suggestionConfirmText), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, suggestionConfirm));
    await tester.pumpAndSettle();

    expect(server.conversionCalls.single, [
      {
        'line_id': 'line-t1',
        'version': 3,
        'paypal_account_id': paypalId,
        'funded_transaction_id': 'p1',
      },
    ]);
    expect(find.text(suggestionDone), findsOneWidget);
  });

  testWidgets('E1: "No, è una spesa" dismisses it, and the banner goes', (
    tester,
  ) async {
    final suggestions = _Suggestions([_suggestion]);
    final server = FakeClassificationRemote(_finances());
    await pumpApp(
      tester,
      location: detailPath('t1'),
      now: _now,
      finance: server.finance,
      classification: server,
      transferSuggestions: suggestions,
    );
    await tester.tap(find.widgetWithText(TextButton, suggestionDismiss));
    await tester.pumpAndSettle();

    expect(suggestions.dismissed, ['t1']);
    expect(server.conversionCalls, isEmpty);
    expect(find.text(suggestionTitle), findsNothing);
    expect(find.text(suggestionDismissed), findsOneWidget);
  });

  testWidgets('C1: the notice counts the charges with a payment, the sheet '
      'lists them all and converts the chosen ones', (tester) async {
    final finance = _finances();
    final server = FakeClassificationRemote(finance)
      ..conversionAnswer = const PaypalConversion(converted: 2);
    await pumpApp(
      tester,
      location: '/finance/summary',
      now: _now,
      finance: finance,
      classification: server,
      transferSuggestions: _Suggestions([_suggestion, _alone]),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('1 addebito verso PayPal classificato come spesa'),
    );
    await tester.pumpAndSettle();

    expect(find.text(chargesTitle), findsOneWidget);
    List<bool?> ticks() => [
      for (final tile in tester.widgetList<Checkbox>(find.byType(Checkbox)))
        tile.value,
    ];
    expect(ticks(), [true, false]);
    expect(find.widgetWithText(FilledButton, 'Trasforma 1 addebito'), findsOne);

    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Trasforma 2 addebiti'));
    await tester.pumpAndSettle();
    expect(find.textContaining('esce dal bilancio'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Trasforma 2 addebiti').last,
    );
    await tester.pumpAndSettle();

    expect(
      [for (final one in server.conversionCalls.single) one['line_id']],
      ['line-t1', 'line-t2'],
    );
    expect(find.text('2 addebiti trasformati in giroconti'), findsOneWidget);
    expect(find.text(chargesTitle), findsNothing);
  });

  testWidgets('C1: only charges without a payment, no notice', (tester) async {
    await pumpApp(
      tester,
      location: '/finance/summary',
      now: _now,
      finance: _finances(),
      transferSuggestions: _Suggestions([_alone]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('verso PayPal'), findsNothing);
  });

  test('the outcome of a conversion', () {
    expect(
      conversionText(const PaypalConversion(converted: 1)),
      '1 addebito trasformato in giroconto',
    );
    expect(
      conversionText(const PaypalConversion(converted: 2, failed: 1)),
      '2 addebiti trasformati in giroconti · 1 non riuscito',
    );
    expect(
      conversionText(const PaypalConversion(converted: 0, failed: 1)),
      suggestionFailed,
    );
    expect(conversionText(null), 'Serve la connessione');
  });

  testWidgets('another movement has no banner', (tester) async {
    final finance = _finances();
    await pumpApp(
      tester,
      location: detailPath('p1'),
      now: _now,
      finance: finance,
      transferSuggestions: _Suggestions([_suggestion]),
    );
    expect(find.text(suggestionTitle), findsNothing);
  });
}
