import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'helpers/finance_fakes.dart';

/// A snapshot of invented finances: Anna is the own member.
FinanceSnapshot _snapshot({
  List<CachedTransaction> transactions = const [],
  List<CachedLine> lines = const [],
  List<CachedShare> shares = const [],
  List<CachedPlan> plans = const [],
  List<CachedMember>? members,
  List<CachedTransfer> transfers = const [],
  List<CachedSettlement> settlements = const [],
  int unclassified = 0,
}) {
  final byLine = <String, List<CachedShare>>{};
  for (final share in shares) {
    (byLine[share.lineId] ??= []).add(share);
  }
  return FinanceSnapshot(
    memberId: annaId,
    memberStartDate: startDate,
    householdId: 'household-test',
    householdStartDate: startDate,
    lines: lines,
    shares: byLine,
    lineTags: const {},
    transactions: {for (final row in transactions) row.id: row},
    accounts: {for (final row in ownAccounts()) row.id: row},
    categories: {for (final row in someCategories()) row.id: row},
    tags: const {},
    plans: {for (final row in plans) row.id: row},
    planShares: const {},
    members: {for (final row in members ?? twoMembers()) row.id: row},
    transfers: {for (final row in transfers) row.id: row},
    settlements: {for (final row in settlements) row.id: row},
    shareSets: const [],
    unclassified: unclassified,
    refreshedAt: DateTime(2031, 12, 6),
  );
}

/// A movement of Anna to classify: its transaction, line and share.
({CachedTransaction transaction, CachedLine line, CachedShare share}) _movement(
  String id, {
  required int cents,
  String date = '2031-12-05',
  String? counterparty,
  String accountId = bankId,
  String? planId,
  String? kind,
  String? categoryId,
  int minute = 0,
}) {
  final transaction = transactionOf(
    id,
    cents: cents,
    date: date,
    counterparty: counterparty,
    accountId: accountId,
    planId: planId,
    minute: minute,
  );
  return (
    transaction: transaction,
    line: lineOf(
      'line-$id',
      transactionId: id,
      cents: cents,
      date: date,
      counterparty: counterparty,
      planId: planId,
      kind: kind,
      categoryId: categoryId,
      minute: minute,
    ),
    share: shareOf('line-$id', annaId, cents),
  );
}

FinanceSnapshot _of(
  List<({CachedTransaction transaction, CachedLine line, CachedShare share})>
  movements, {
  List<CachedPlan> plans = const [],
  List<CachedMember>? members,
}) => _snapshot(
  transactions: [for (final m in movements) m.transaction],
  lines: [for (final m in movements) m.line],
  shares: [for (final m in movements) m.share],
  plans: plans,
  members: members,
);

void main() {
  group('names, times and notes', () {
    final snapshot = snapshotOf(
      transactions: [
        transactionOf('t1', cents: -100, date: '2031-12-05', minute: 1),
        transactionOf(
          't2',
          cents: -200,
          date: '2031-12-05',
          time: '08:10',
          minute: 2,
          counterparty: 'Alimentari Uno',
          customName: 'Colazione',
        ),
        transactionOf('t3', cents: -300, date: '2031-12-05', time: '21:00'),
        transactionOf('t4', cents: -400, date: '2031-12-05', minute: 9),
      ],
      lines: [
        lineOf(
          'l1',
          transactionId: 't1',
          cents: -100,
          date: '2031-12-05',
          minute: 1,
        ),
        lineOf(
          'l2',
          transactionId: 't2',
          cents: -200,
          date: '2031-12-05',
          time: '08:10',
          counterparty: 'Alimentari Uno',
          customName: 'Colazione',
          kind: 'expense',
          categoryId: groceryId,
        ),
        lineOf(
          'l3',
          transactionId: 't3',
          cents: -300,
          date: '2031-12-05',
          time: '21:00',
        ),
        lineOf(
          'l4',
          transactionId: 't4',
          cents: -400,
          date: '2031-12-05',
          minute: 9,
        ),
      ],
      shares: [
        for (final (id, cents) in [('l1', -100), ('l2', -200), ('l3', -300)])
          shareOf(id, annaId, cents),
      ],
      lineNotes: {'l1': 'Con gli amici'},
    );

    test('within a day by time, then the ones without a time', () {
      expect(allItems(snapshot).map((item) => item.key), [
        'line:l3',
        'line:l2',
        'line:l4',
        'line:l1',
      ]);
      expect(inboxItems(snapshot).map((item) => item.transactionId), [
        't3',
        't4',
        't1',
      ]);
    });

    test('the row has the time and the name written by hand', () {
      final row = allItems(snapshot)[1];
      expect(row.title, 'Colazione');
      expect(row.subtitle, '08:10 · Alimentari · Banca Uno');
      expect(row.semanticLabel, endsWith('ore 08:10'));
      expect(
        inboxItems(snapshot).first.subtitle,
        '21:00 · Da classificare · Banca Uno',
      );
    });

    test('the search finds the name, the one of the bank and the note', () {
      List<String> found(String query) => [
        for (final item in allItems(snapshot))
          if (matchesSearch(item, snapshot, query)) item.lines.single.id,
      ];
      expect(found('colazione'), ['l2']);
      expect(found('alimentari uno'), ['l2']);
      expect(found('amici'), ['l1']);
    });
  });

  group('Da classificare', () {
    test('has the own transactions with a line without a kind', () {
      final items = inboxItems(
        _of([
          _movement(
            't1',
            cents: -8240,
            counterparty: 'Alimentari Uno',
            minute: 1,
          ),
          _movement(
            't2',
            cents: 4500,
            date: '2031-12-06',
            counterparty: 'Bonifico di prova',
          ),
          _movement('t3', cents: -1450, kind: 'expense', categoryId: groceryId),
        ]),
      );
      expect(items.map((item) => item.title), [
        'Bonifico di prova',
        'Alimentari Uno',
      ]);
      final income = items.first;
      expect(income.icon, Symbols.south_west_rounded);
      expect(income.classified, isFalse);
      expect(income.subtitle, 'Da classificare · Banca Uno');
      expect(income.amount, '+45,00 €');
      expect(income.tone, AmountTone.income);
      final expense = items.last;
      expect(expense.icon, Symbols.north_east_rounded);
      expect(expense.amount, '−82,40 €');
      expect(expense.tone, AmountTone.expense);
      expect(
        expense.semanticLabel,
        'Alimentari Uno, 82,40 euro in uscita, da classificare, Banca Uno, '
        '5 dicembre',
      );
      expect(expense.transactionId, 't1');
    });

    test('a plan without a category stands for its instalments', () {
      final plan = planOf(
        'p1',
        merchant: 'Abbigliamento Esempio',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-10-18',
      );
      final items = inboxItems(
        _of(
          [
            _movement('r1', cents: -3333, date: '2031-10-18', planId: 'p1'),
            _movement('r2', cents: -3333, date: '2031-11-12', planId: 'p1'),
          ],
          plans: [plan],
        ),
      );
      final item = items.single;
      expect(item.planId, 'p1');
      expect(item.icon, Symbols.calendar_month_rounded);
      expect(item.title, 'Abbigliamento Esempio');
      expect(item.subtitle, 'Piano in 3 rate · 2/3 pagate · PayPal');
      expect(item.amount, '3 × 33,33 €');
      expect(item.tone, AmountTone.muted);
      // At its last instalment.
      expect(item.date, DateTime(2031, 11, 12));
      expect(item.secondLine, isNull);
    });

    test('the instalments of a deleted or classified plan count again', () {
      final movements = [
        _movement('r1', cents: -3333, date: '2031-11-12', planId: 'p1'),
      ];
      // Deleted: the cache no longer has it.
      expect(inboxItems(_of(movements)).single.transactionId, 'r1');
      // Classified: the instalment without a kind counts with its own.
      expect(
        inboxItems(
          _of(
            movements,
            plans: [
              planOf(
                'p1',
                merchant: 'Abbigliamento Esempio',
                totalCents: 9999,
                count: 3,
                purchaseDate: '2031-10-18',
                categoryId: groceryId,
              ),
            ],
          ),
        ).single.transactionId,
        'r1',
      );
    });

    test('a plan bought before the start date says so', () {
      final items = inboxItems(
        _snapshot(
          plans: [
            planOf(
              'p1',
              merchant: 'Abbigliamento Esempio',
              totalCents: 9999,
              count: 3,
              purchaseDate: '2031-02-12',
              beforeStart: 1,
            ),
          ],
        ),
      );
      final item = items.single;
      expect(item.subtitle, 'Piano in 3 rate · 1/3 pagate · PayPal');
      expect(item.secondLine, 'Acquisto del 12 feb, prima dell’inizio');
      // No instalment is a movement yet: it stands at the purchase.
      expect(item.date, DateTime(2031, 2, 12));
    });

    test('counts as many as the rows', () {
      final snapshot = _of([
        _movement('t1', cents: -100),
        _movement('t2', cents: -200),
      ]);
      expect(inboxCount(snapshot), 2);
    });
  });

  group('Tutti', () {
    test('a shared line of Anna says with whom, and her share', () {
      final snapshot = _snapshot(
        transactions: [transactionOf('t1', cents: -8240, date: '2031-12-05')],
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -8240,
            date: '2031-12-05',
            kind: 'expense',
            categoryId: groceryId,
            counterparty: 'Alimentari Uno',
          ),
        ],
        shares: [shareOf('l1', annaId, -4120), shareOf('l1', brunoId, -4120)],
      );
      final item = allItems(snapshot).single;
      expect(item.icon, Symbols.restaurant_rounded);
      expect(item.classified, isTrue);
      expect(item.subtitle, 'Alimentari · Banca Uno');
      expect(item.secondLine, 'Condivisa con Bruno');
      expect(item.share, 'tua quota 41,20 €');
      expect(
        item.semanticLabel,
        'Alimentari Uno, 82,40 euro in uscita, Alimentari, Banca Uno, '
        'condivisa con Bruno, tua quota 41,20 euro, 5 dicembre',
      );
    });

    test('a line of Bruno never shows his account', () {
      final snapshot = _snapshot(
        lines: [
          lineOf(
            'l1',
            transactionId: 'tb',
            cents: -9600,
            date: '2031-12-05',
            kind: 'expense',
            categoryId: groceryId,
            counterparty: 'Acqua e Luce',
            paidBy: brunoId,
          ),
          lineOf(
            'l2',
            transactionId: 'tc',
            cents: -2400,
            date: '2031-12-04',
            kind: 'expense',
            categoryId: groceryId,
            paidBy: brunoId,
          ),
        ],
        shares: [
          shareOf('l1', annaId, -4800),
          shareOf('l1', brunoId, -4800),
          shareOf('l2', annaId, -2400),
        ],
      );
      final items = allItems(snapshot);
      expect(items.first.subtitle, 'Alimentari · Pagata da Bruno');
      expect(items.first.secondLine, 'Condivisa con Bruno');
      expect(items.first.accountId, isNull);
      expect(items.last.secondLine, 'Per te');
      expect(items.last.share, isNull);
    });

    test('paid by Anna for another member', () {
      final snapshot = _snapshot(
        transactions: [transactionOf('t1', cents: -1800, date: '2031-12-05')],
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -1800,
            date: '2031-12-05',
            kind: 'expense',
            categoryId: groceryId,
          ),
        ],
        shares: [shareOf('l1', brunoId, -1800)],
      );
      final item = allItems(snapshot).single;
      expect(item.secondLine, 'Per Bruno');
      expect(item.share, isNull);
    });

    test('with three members and one who left', () {
      final snapshot = _snapshot(
        members: [
          member(annaId, 'Anna'),
          member(brunoId, 'Bruno'),
          member(carlaId, 'Carla', active: false),
        ],
        transactions: [transactionOf('t1', cents: -3000, date: '2031-12-05')],
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -3000,
            date: '2031-12-05',
            kind: 'expense',
            categoryId: groceryId,
          ),
          lineOf(
            'l2',
            transactionId: 'tc',
            cents: -1000,
            date: '2031-12-04',
            kind: 'expense',
            categoryId: groceryId,
            paidBy: carlaId,
          ),
        ],
        shares: [
          shareOf('l1', annaId, -1000),
          shareOf('l1', brunoId, -1000),
          shareOf('l1', carlaId, -1000),
          shareOf('l2', annaId, -500),
          shareOf('l2', carlaId, -500),
        ],
      );
      final items = allItems(snapshot);
      expect(items.first.secondLine, 'Condivisa · 3 membri');
      expect(items.last.subtitle, 'Alimentari · Pagata da Ex membro');
      expect(items.last.secondLine, 'Condivisa con Ex membro');
    });

    test('with one member nothing is said about the shares', () {
      final snapshot = _snapshot(
        members: [
          member(annaId, 'Anna'),
          member(brunoId, 'Bruno', active: false),
        ],
        transactions: [transactionOf('t1', cents: -3000, date: '2031-12-05')],
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -3000,
            date: '2031-12-05',
            kind: 'expense',
            categoryId: groceryId,
          ),
        ],
        shares: [shareOf('l1', annaId, -1500), shareOf('l1', brunoId, -1500)],
      );
      final item = allItems(snapshot).single;
      expect(item.secondLine, isNull);
      expect(item.share, isNull);
    });

    test('the income of another member is not there', () {
      final snapshot = _snapshot(
        lines: [
          lineOf(
            'l1',
            transactionId: 'tb',
            cents: 185000,
            date: '2031-12-05',
            kind: 'income',
            categoryId: salaryId,
            paidBy: brunoId,
          ),
        ],
        shares: [shareOf('l1', brunoId, 185000)],
      );
      expect(allItems(snapshot), isEmpty);
    });

    test('a transfer of the server, an instalment and the flags', () {
      final plan = planOf(
        'p1',
        merchant: 'Sport Più',
        totalCents: 9999,
        count: 3,
        purchaseDate: '2031-02-10',
        beforeStart: 1,
        categoryId: groceryId,
      );
      final snapshot = _snapshot(
        plans: [plan],
        transactions: [
          transactionOf('t1', cents: -4500, date: '2031-12-05'),
          transactionOf(
            't2',
            cents: -3333,
            date: '2031-11-18',
            accountId: paypalId,
            planId: 'p1',
          ),
        ],
        lines: [
          lineOf(
            'l1',
            transactionId: 't1',
            cents: -4500,
            date: '2031-12-05',
            kind: 'transfer',
            transferId: 'tr1',
            counterparty: 'PayPal',
          ),
          lineOf(
            'l2',
            transactionId: 't2',
            cents: -3333,
            date: '2031-11-18',
            kind: 'expense',
            categoryId: groceryId,
            planId: 'p1',
            excluded: true,
            deductible: true,
          ),
        ],
        shares: [shareOf('l1', annaId, -4500), shareOf('l2', annaId, -3333)],
        transfers: [transferOf('tr1', from: bankId, to: paypalId)],
      );
      final items = allItems(snapshot);
      final transfer = items.first;
      expect(transfer.icon, Symbols.swap_horiz_rounded);
      expect(transfer.subtitle, 'Giroconto · Banca Uno → PayPal');
      expect(transfer.tags.map((tag) => tag.label), ['Automatico']);
      final instalment = items.last;
      expect(instalment.tags.map((tag) => tag.label), [
        'Rata 2/3',
        'Fuori dal bilancio',
        '730',
      ]);
      expect(instalment.tone, AmountTone.offBudget);
      expect(instalment.tags.map((tag) => tag.offBudget), [false, true, false]);
      expect(transfer.tone, isNot(AmountTone.offBudget));
      // The plan bought before the start date has no row of its own.
      expect(items.where((item) => item.planId != null), isEmpty);
    });

    test('a plan bought from the start date has its row at the purchase', () {
      final snapshot = _snapshot(
        plans: [
          planOf(
            'p1',
            merchant: 'Arredi Esempio',
            totalCents: 30000,
            count: 3,
            purchaseDate: '2031-11-02',
          ),
        ],
      );
      final item = allItems(snapshot).single;
      expect(item.planId, 'p1');
      expect(item.date, DateTime(2031, 11, 2));
    });
  });

  group('filters', () {
    final items = inboxItems(
      _of([
        _movement('t1', cents: -100),
        _movement('t2', cents: -200, date: '2031-11-05', accountId: cardId),
      ]),
    );

    test('by month and by account', () {
      expect(
        filterItems(
          items,
          TransactionFilters(
            period: TransactionPeriod.month(DateTime(2031, 11, 20)),
          ),
        ).map((item) => item.transactionId),
        ['t2'],
      );
      expect(
        filterItems(
          items,
          const TransactionFilters(
            period: TransactionPeriod.all(),
            accountIds: {bankId},
          ),
        ).map((item) => item.transactionId),
        ['t1'],
      );
    });

    test('start with every day to classify and the month for Tutti', () {
      final today = DateTime(2031, 12, 6);
      expect(
        TransactionFilters.initial(TransactionsView.inbox, today).period.isAll,
        isTrue,
      );
      expect(
        TransactionFilters.initial(TransactionsView.all, today).period.month,
        DateTime(2031, 12),
      );
    });
  });

  group('days', () {
    final today = DateTime(2031, 12, 6);

    test('Oggi, Ieri, then the weekday', () {
      expect(dayLabel(DateTime(2031, 12, 6), today), 'Oggi');
      expect(dayLabel(DateTime(2031, 12, 5), today), 'Ieri');
      expect(dayLabel(DateTime(2031, 11, 3), today), 'lun 3 novembre');
    });

    test('the months show only when the list covers more of them', () {
      final items = inboxItems(
        _of([
          _movement('t1', cents: -100, date: '2031-12-06'),
          _movement('t2', cents: -200, date: '2031-12-06'),
          _movement('t3', cents: -300, date: '2031-11-03'),
        ]),
      );
      final labels = [
        for (final entry in groupByDay(items, today))
          switch (entry) {
            MonthHeader(:final label) => 'M $label',
            DayHeader(:final label) => 'D $label',
            ItemEntry(:final item) => item.transactionId!,
          },
      ];
      expect(labels, [
        'M Dicembre 2031',
        'D Oggi',
        't1',
        't2',
        'M Novembre 2031',
        'D lun 3 novembre',
        't3',
      ]);
      expect(
        groupByDay(items.take(2).toList(), today).whereType<MonthHeader>(),
        isEmpty,
      );
    });
  });
}
