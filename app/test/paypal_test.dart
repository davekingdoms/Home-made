import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_links.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/settings/paypal_settings_screen.dart';

import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// The time of the device: the movements are of the days before.
final _now = DateTime(2031, 12, 6, 9, 40);

const _paypal = CachedAccount(
  id: paypalId,
  kind: 'paypal',
  displayName: paypalName,
  archived: false,
  identifier: 'anna@example.com',
);

const _second = CachedAccount(
  id: 'account-paypal-2',
  kind: 'paypal',
  displayName: paypalName,
  archived: false,
  identifier: 'anna.casa@example.com',
);

/// A PayPal payment of 75,00 € of Anna and the charge on Banca Uno that
/// funds [chargeCents] of it, all invented.
FakeFinanceRemote _funded({int chargeCents = -7500}) {
  final finance = FakeFinanceRemote(unclassified: 0)
    ..addMovement(
      transactionOf(
        'pay',
        cents: -7500,
        date: '2031-12-03',
        counterparty: 'Negozio di prova',
        accountId: paypalId,
        minute: 2,
      ),
      kind: 'expense',
      categoryId: groceryId,
    )
    ..addMovement(
      transactionOf(
        'charge',
        cents: chargeCents,
        date: '2031-12-04',
        counterparty: 'PayPal Europe',
        minute: 3,
      ),
      kind: 'transfer',
    )
    ..transfers['tr1'] = transferOf(
      'tr1',
      from: bankId,
      to: paypalId,
      outId: 'charge',
      fundedId: 'pay',
    );
  finance.lines['line-charge'] = finance.lines['line-charge']!.copyWith(
    transferId: const Value('tr1'),
  );
  return finance;
}

void main() {
  usePhoneWindow();

  group('name of the accounts', () {
    test('"PayPal" alone; "PayPal (email)" with more PayPal accounts not '
        'archived; a name chosen by the user wins', () {
      final one = {paypalId: _paypal};
      expect(accountName(one, paypalId), 'PayPal');
      final two = {paypalId: _paypal, _second.id: _second};
      expect(accountName(two, paypalId), 'PayPal (anna@example.com)');
      expect(accountName(two, _second.id), 'PayPal (anna.casa@example.com)');
      final archived = {
        paypalId: _paypal,
        _second.id: _second.copyWith(archived: true),
      };
      expect(accountName(archived, paypalId), 'PayPal');
      final renamed = {
        paypalId: _paypal.copyWith(displayName: 'PayPal di casa'),
        _second.id: _second,
      };
      expect(accountName(renamed, paypalId), 'PayPal di casa');
      expect(accountName(one, 'missing'), isNull);
    });
  });

  group('one payment, one row', () {
    test('the charge leaves when its payment is in the list, and comes back '
        'when a filter leaves the payment out', () {
      final finance = _funded();
      final snapshot = snapshotOf(
        lines: finance.lines.values.toList(),
        shares: finance.shares,
        transactions: finance.transactions.values.toList(),
        transfers: finance.transfers.values.toList(),
      );
      final all = allItems(snapshot);
      expect(all, hasLength(2));
      final shown = withoutFundingCharges(all, snapshot);
      expect([for (final item in shown) item.transactionId], ['pay']);
      final bankOnly = [
        for (final item in all)
          if (item.accountId == bankId) item,
      ];
      expect(withoutFundingCharges(bankOnly, snapshot), hasLength(1));
    });

    testWidgets('Tutti shows the payment once', (tester) async {
      await pumpApp(
        tester,
        location: transactionsPath,
        now: _now,
        finance: _funded(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tutti').last);
      await tester.pumpAndSettle();
      expect(find.text('Negozio di prova'), findsOneWidget);
      expect(find.text('PayPal Europe'), findsNothing);
    });
  });

  group('the payment in E1', () {
    testWidgets('"Pagato con PayPal · addebitato su Banca Uno il 4 dic", the '
        'tap opens the charge', (tester) async {
      await pumpApp(
        tester,
        location: '$transactionsPath/pay',
        now: _now,
        finance: _funded(),
      );
      await tester.pumpAndSettle();
      final link = find.text(
        'Pagato con PayPal · addebitato su Banca Uno il 4 dic',
      );
      expect(link, findsOneWidget);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('PayPal Europe'), findsWidgets);
      expect(find.byTooltip('Altre azioni'), findsOneWidget);
    });

    test('a payment split between the balance and the bank', () {
      final finance = _funded(chargeCents: -3000);
      final snapshot = snapshotOf(
        lines: finance.lines.values.toList(),
        transactions: finance.transactions.values.toList(),
        transfers: finance.transfers.values.toList(),
      );
      expect(
        paypalFundingOf(snapshot, 'pay')!.text,
        'Pagato con PayPal · ${const Money(4500).format()} dal saldo · '
        '${const Money(3000).format()} da Banca Uno',
      );
      expect(paypalFundingOf(snapshot, 'charge'), isNull);
    });
  });

  group('I13', () {
    testWidgets('"Addebiti su": the own banks and cards, saved at once', (
      tester,
    ) async {
      final finance = FakeFinanceRemote(unclassified: 0)
        ..accounts = [
          ...ownAccounts().where((account) => account.kind != 'paypal'),
          _paypal,
        ];
      final server = FakeClassificationRemote(finance);
      await pumpApp(
        tester,
        location: '/settings/finance/paypal',
        now: _now,
        finance: finance,
        classification: server,
      );
      await tester.pumpAndSettle();
      expect(find.byType(PaypalSettingsScreen), findsOneWidget);
      expect(find.text('Addebiti su'), findsOneWidget);
      expect(find.text(notSet), findsOneWidget);
      expect(find.text(paypalFundingNote), findsOneWidget);

      await tester.tap(find.text('Addebiti su'));
      await tester.pumpAndSettle();
      expect(find.text('Carta Uno'), findsOneWidget);
      await tester.tap(find.text('Banca Uno'));
      await tester.pumpAndSettle();

      final (name, args) = server.directCalls.single;
      expect(name, 'set_funding_account');
      expect(args, {'account_id': paypalId, 'funding_account_id': bankId});
      expect(find.text('Salvato'), findsOneWidget);
      expect(find.text('Banca Uno'), findsOneWidget);
    });

    testWidgets('without a PayPal account: "Nessun PayPal collegato."', (
      tester,
    ) async {
      final finance = FakeFinanceRemote(unclassified: 0)
        ..accounts = [
          ...ownAccounts().where((account) => account.kind != 'paypal'),
        ];
      await pumpApp(
        tester,
        location: '/settings/finance/paypal',
        now: _now,
        finance: finance,
      );
      await tester.pumpAndSettle();
      expect(find.text('Nessun PayPal collegato.'), findsOneWidget);
    });
  });
}
