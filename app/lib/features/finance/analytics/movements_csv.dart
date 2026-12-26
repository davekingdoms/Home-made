import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';

/// The columns of the table (`docs/spec/analisi.md`, G2.3).
const movementsCsvColumns = [
  'Data',
  'Esercente',
  'Tipo',
  'Categoria',
  'Sottocategoria',
  'Importo',
  'Valuta',
  'Tua quota',
  'Pagato da',
  'Condivisa con',
  'Conto',
  'Tag',
  'Detraibile 730',
  'Fuori dal bilancio',
];

/// Without it Excel reads the accents wrong.
const _byteOrderMark = '\u{FEFF}';

/// The movements of [snapshot] from [from] to [to], both included, as a
/// table for Excel and Fogli in Italian: semicolons, decimal commas, UTF-8
/// with its mark. One row for each line of "Tutti", from the oldest; null
/// without any.
Uint8List? movementsCsv(
  FinanceSnapshot snapshot, {
  required DateTime from,
  required DateTime to,
}) {
  final lines = [
    for (final line in snapshot.lines)
      if (involvesOwnMember(line, snapshot) &&
          TransactionPeriod.range(
            from,
            to,
          ).contains(DateTime.parse(line.movementDate)))
        line,
  ]..sort(_oldestFirst);
  if (lines.isEmpty) return null;
  final table = StringBuffer(_byteOrderMark);
  for (final row in [
    movementsCsvColumns,
    for (final line in lines) _row(line, snapshot),
  ]) {
    table.write('${row.map(_cell).join(';')}\r\n');
  }
  return utf8.encode('$table');
}

int _oldestFirst(CachedLine a, CachedLine b) {
  final day = a.movementDate.compareTo(b.movementDate);
  if (day != 0) return day;
  final transaction = a.transactionId.compareTo(b.transactionId);
  return transaction != 0 ? transaction : a.position.compareTo(b.position);
}

List<String> _row(CachedLine line, FinanceSnapshot snapshot) {
  final me = snapshot.memberId;
  final transaction = snapshot.transactions[line.transactionId];
  final category = snapshot.categories[line.categoryId];
  final macro = snapshot.categories[category?.parentId];
  final shares = snapshot.shares[line.id] ?? const <CachedShare>[];
  final own = shares
      .where((share) => share.memberId == me)
      .map((share) => _amount(share.amountCents))
      .firstOrNull;
  final account = line.paidByMemberId == me
      ? snapshot.accounts[transaction?.accountId]
      : null;
  final tags = [
    for (final id in snapshot.lineTags[line.id] ?? const <String>[])
      ?snapshot.tags[id]?.name,
  ];
  final date = DateTime.parse(line.movementDate);
  return [
    '${_two(date.day)}/${_two(date.month)}/${date.year}',
    _text(rowTitle(line, snapshot)),
    switch (line.kind) {
      null => 'Da classificare',
      final kind => kindLabel(kind, line.amountCents),
    },
    _text((macro ?? category)?.name ?? ''),
    _text(macro == null ? '' : category!.name),
    _amount(line.amountCents),
    transaction?.currency ?? Money.euro,
    own ?? '',
    _text(memberName(snapshot, line.paidByMemberId)),
    _text(
      [
        for (final share in shares)
          if (share.memberId != me) memberName(snapshot, share.memberId),
      ].join(', '),
    ),
    _text(
      account == null ? '' : accountLabel(snapshot.accounts.values, account),
    ),
    _text(tags.join(', ')),
    _yesNo(line.deductible730),
    _yesNo(line.excludedFromBudget),
  ];
}

String _two(int value) => value.toString().padLeft(2, '0');

/// "-1234,56", without the points between the thousands: a number for the
/// spreadsheet.
String _amount(int cents) {
  final abs = cents.abs();
  return '${cents < 0 ? '-' : ''}${abs ~/ 100},${_two(abs % 100)}';
}

String _yesNo(bool value) => value ? 'Sì' : 'No';

/// A text from outside never becomes a formula of the spreadsheet.
String _text(String value) =>
    value.startsWith(RegExp(r'[\s]*[=+\-@\t\r]')) ? "'$value" : value;

String _cell(String value) => value.contains(RegExp('[;"\r\n]'))
    ? '"${value.replaceAll('"', '""')}"'
    : value;
