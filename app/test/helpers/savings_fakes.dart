import 'dart:async';

import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_banks_repository.dart';
import 'package:homemade/features/household/household_dates.dart';

import 'finance_fakes.dart';

/// An entry as `my_piggy_banks()` gives it; [account], [transaction] and
/// [line] only on the own ones.
Map<String, Object?> entryRow(
  String id, {
  required String member,
  required int cents,
  required String date,
  bool real = false,
  String? account,
  String? transaction,
  String? line,
}) => {
  'id': id,
  'member_id': member,
  'kind': real ? 'real' : 'virtual',
  'amount_cents': cents,
  'entry_date': date,
  'version': 1,
  'account_id': account,
  'transaction_id': transaction,
  'line_id': line,
};

/// A piggy bank as `my_piggy_banks()` gives it, with the numbers of its
/// [entries]; [months] are the totals at the end of the months up to
/// [lastMonth].
Map<String, Object?> bankRow(
  String id,
  String name, {
  required List<String> members,
  int? target,
  bool archived = false,
  List<Map<String, Object?>> entries = const [],
  List<int> months = const [],
  DateTime? lastMonth,
}) {
  final byMember = <String, int>{};
  for (final entry in entries) {
    byMember.update(
      entry['member_id']! as String,
      (cents) => cents + (entry['amount_cents']! as int),
      ifAbsent: () => entry['amount_cents']! as int,
    );
  }
  final last = lastMonth ?? DateTime(2027, 9);
  return {
    'id': id,
    'name': name,
    'target_cents': target,
    'archived': archived,
    'version': 1,
    'members': members,
    'total_cents': byMember.values.fold<int>(0, (sum, cents) => sum + cents),
    'by_member': [
      for (final MapEntry(:key, :value)
          in byMember.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)))
        {'member_id': key, 'cents': value},
    ],
    'entries': entries,
    'months': [
      for (final (index, cents) in months.indexed)
        {
          'month': isoDate(
            DateTime(last.year, last.month - months.length + 1 + index),
          ),
          'cents': cents,
        },
    ],
  };
}

/// The piggy banks in memory.
class FakePiggyBanksRepository implements PiggyBanksRepository {
  new([List<Object?> rows = const []]) : data = PiggyBanksData(rows);

  PiggyBanksData data;

  /// When set, [read] waits for it.
  Completer<void>? gate;

  /// When set, [read] throws it.
  Exception? error;

  /// When set, every write throws it.
  Exception? writeError;

  /// What the writes answer.
  OpResult result = const OpResult(status: 'ok', version: 2);

  /// The rows [read] gives after a write that worked.
  List<Object?>? after;

  final reads = <DateTime>[];
  final writes = <Map<String, Object?>>[];

  Future<OpResult> _write(Map<String, Object?> call) async {
    writes.add(call);
    if (writeError case final error?) throw error;
    if (after case final rows? when result.saved) data = PiggyBanksData(rows);
    return result;
  }

  @override
  Future<PiggyBanksData> read(DateTime today) async {
    reads.add(today);
    await gate?.future;
    if (error case final error?) throw error;
    return data;
  }

  @override
  Future<OpResult> save({
    required String id,
    required String name,
    required List<String> memberIds,
    int? version,
    int? targetCents,
  }) => _write({
    'save': name,
    'version': version,
    'target': targetCents,
    'members': memberIds,
  });

  @override
  Future<OpResult> archive({
    required String id,
    required int version,
    required bool archived,
  }) => _write({'archive': id, 'archived': archived});

  @override
  Future<OpResult> saveEntry(PiggyBankEntryDraft entry) => _write({
    'entry': entry.version == null ? null : entry.id,
    'bank': entry.bankId,
    'account': entry.accountId,
    'cents': entry.cents,
    'date': isoDate(entry.date),
  });

  @override
  Future<OpResult> deleteEntry({required String id, required int version}) =>
      _write({'delete': id});

  @override
  Future<OpResult> linkSaving({required String lineId, String? bankId}) =>
      _write({'link': lineId, 'bank': bankId});
}

/// The invented piggy banks of the board of C4: "Vacanze" with Bruno, two
/// of one's own and one archived.
List<Map<String, Object?>> boardBanks() => [
  bankRow(
    'vacanze',
    'Vacanze',
    members: const [annaId, brunoId],
    target: 300000,
    entries: [
      entryRow(
        'e3',
        member: annaId,
        cents: 20000,
        date: '2031-11-18',
        account: bankId,
      ),
      entryRow(
        'e2',
        member: brunoId,
        cents: 50000,
        date: '2031-11-10',
        real: true,
      ),
      entryRow(
        'e1',
        member: annaId,
        cents: 50000,
        date: '2031-11-04',
        account: bankId,
      ),
    ],
    months: const [60000, 90000, 120000],
  ),
  bankRow(
    'regali',
    'Regali di Natale',
    members: const [annaId],
    target: 30000,
    entries: [
      entryRow(
        'e4',
        member: annaId,
        cents: 18000,
        date: '2031-10-02',
        account: bankId,
      ),
    ],
    months: const [6000, 12000, 18000],
  ),
  bankRow(
    'spese',
    'Spese importanti',
    members: const [annaId],
    entries: [
      entryRow(
        'e5',
        member: annaId,
        cents: 85000,
        date: '2031-09-01',
        account: bankId,
      ),
    ],
    months: const [85000],
  ),
  bankRow(
    'bici',
    'Bicicletta',
    members: const [annaId],
    target: 40000,
    archived: true,
    entries: [
      entryRow(
        'e6',
        member: annaId,
        cents: 40000,
        date: '2031-05-01',
        account: bankId,
      ),
    ],
  ),
];
