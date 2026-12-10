import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';

/// Everything the cache holds, read at once for the screens.
@immutable
class FinanceSnapshot {
  const new({
    required this.memberId,
    required this.memberStartDate,
    required this.householdStartDate,
    required this.lines,
    required this.shares,
    required this.transactions,
    required this.accounts,
    required this.categories,
    required this.tags,
    required this.plans,
    required this.members,
    required this.transfers,
    required this.settlements,
    required this.unclassified,
    required this.refreshedAt,
  });

  /// The own member.
  final String memberId;

  /// `YYYY-MM-DD`.
  final String memberStartDate;
  final String householdStartDate;

  final List<CachedLine> lines;

  /// Shares by line id.
  final Map<String, List<CachedShare>> shares;

  final Map<String, CachedTransaction> transactions;
  final Map<String, CachedAccount> accounts;
  final Map<String, CachedCategory> categories;
  final Map<String, CachedTag> tags;
  final Map<String, CachedPlan> plans;
  final Map<String, CachedMember> members;
  final Map<String, CachedTransfer> transfers;
  final Map<String, CachedSettlement> settlements;

  /// `unclassified_count()` at the last update.
  final int unclassified;

  /// When the last update ended, by the clock of the device.
  final DateTime refreshedAt;
}

/// Keys of [CacheEntries].
abstract final class _Keys {
  static const memberId = 'member_id';
  static const memberStartDate = 'member_start_date';
  static const householdStartDate = 'household_start_date';
  static const unclassified = 'unclassified';
  static const refreshedAt = 'refreshed_at';
  static const hub = 'hub';
  static String watermark(String table) => 'watermark.$table';
}

/// The cache of the finances of one account (`docs/spec/movimenti.md`,
/// section 1): it is updated from a [FinanceRemote] and read whole.
class FinanceCache {
  new(this._db);

  final FinanceDatabase _db;

  /// Margin of the update by changes: the rows changed from the last
  /// `updated_at` seen, minus this, are read again.
  static const changeMargin = Duration(minutes: 2);

  static const _linesTable = 'transaction_lines';
  static const _transactionsTable = 'transactions';
  static const _transfersTable = 'transfers';
  static const _settlementsTable = 'settlements';

  /// Updates the cache from [remote] at [now], the time of the device: the
  /// rows changed since the last update, then the ids of the visible lines,
  /// so that the lines no longer visible leave with their shares. The first
  /// time, or when the own member or start date changed, everything is read
  /// again. The shares are always read whole: they change without touching
  /// their line.
  ///
  /// It throws when [remote] does, and the cache stays as it was.
  Future<void> update(FinanceRemote remote, DateTime now) async {
    final basics = await remote.readBasics();
    final me = basics.members.firstWhere(
      (member) => member.id == basics.memberId,
      orElse: () => throw StateError('no member for the signed-in user'),
    );
    final from = me.startDate;
    final entries = await _entries();
    final full =
        entries[_Keys.memberId] != basics.memberId ||
        entries[_Keys.memberStartDate] != from;
    String? since(String table) {
      if (full) return null;
      final mark = entries[_Keys.watermark(table)];
      if (mark == null) return null;
      return DateTime.parse(mark)
          .subtract(changeMargin)
          .toUtc()
          .toIso8601String();
    }

    final (transactions, lines, transfers, settlements) = await (
      remote.readTransactions(
        from: from,
        changedSince: since(_transactionsTable),
      ),
      remote.readLines(from: from, changedSince: since(_linesTable)),
      remote.readTransfers(changedSince: since(_transfersTable)),
      remote.readSettlements(changedSince: since(_settlementsTable)),
    ).wait;
    final visible = (await remote.readVisibleLineIds(from: from)).toSet();
    final known = full
        ? <String>{}
        : (await _db.select(_db.cachedLines).get()).map((line) => line.id);
    final arrived = {
      for (final line in lines)
        if (line.deletedAt == null) line.id,
    };
    // Visible lines the cache does not have and the changes did not bring:
    // a share given to the own member does not touch the line.
    final missing = visible.difference({...known, ...arrived}).toList();
    final extra = missing.isEmpty
        ? const <CachedLine>[]
        : await remote.readLinesById(missing);
    final shares = await remote.readShares();

    await _db.transaction(() async {
      if (full) {
        // The snapshot of the hub stays; the marks of the changes go.
        for (final table in _db.allTables) {
          if (table != _db.cacheEntries) await _db.delete(table).go();
        }
        await (_db.delete(
          _db.cacheEntries,
        )..where((entry) => entry.key.like('watermark.%'))).go();
      }
      final marks = full ? const <String, String>{} : entries;
      await _replace(_db.cachedMembers, basics.members);
      await _replace(_db.cachedAccounts, basics.accounts);
      await _replace(_db.cachedCategories, basics.categories);
      await _replace(_db.cachedTags, basics.tags);
      await _replace(_db.cachedPlans, basics.plans);

      await _merge(
        _db.cachedTransactions,
        transactions,
        (row) => row.deletedAt != null,
        (row) => _db.cachedTransactions.id.equals(row.id),
      );
      await _merge(
        _db.cachedLines,
        [...lines, ...extra],
        (row) => row.deletedAt != null || !visible.contains(row.id),
        (row) => _db.cachedLines.id.equals(row.id),
      );
      // The lines no longer visible, or deleted.
      await (_db.delete(
        _db.cachedLines,
      )..where((line) => line.id.isNotIn(visible))).go();
      await _merge(
        _db.cachedTransfers,
        transfers,
        (row) => row.deletedAt != null,
        (row) => _db.cachedTransfers.id.equals(row.id),
      );
      await _merge(
        _db.cachedSettlements,
        settlements,
        (row) => row.deletedAt != null,
        (row) => _db.cachedSettlements.id.equals(row.id),
      );

      final lineIds = {
        for (final line in await _db.select(_db.cachedLines).get()) line.id,
      };
      await _replace(_db.cachedShares, [
        for (final share in shares)
          if (lineIds.contains(share.lineId)) share,
      ]);
      // A transaction without a line in the cache says nothing.
      final transactionIds = {
        for (final line in await _db.select(_db.cachedLines).get())
          line.transactionId,
      };
      await (_db.delete(
        _db.cachedTransactions,
      )..where((row) => row.id.isNotIn(transactionIds))).go();

      await _put(_Keys.memberId, basics.memberId);
      await _put(_Keys.memberStartDate, from);
      await _put(_Keys.householdStartDate, basics.householdStartDate);
      await _put(_Keys.unclassified, '${basics.unclassified}');
      await _put(_Keys.refreshedAt, now.toIso8601String());
      await _mark(_transactionsTable, [
        for (final row in transactions) row.updatedAt,
      ], marks);
      await _mark(_linesTable, [
        for (final row in [...lines, ...extra]) row.updatedAt,
      ], marks);
      await _mark(_transfersTable, [
        for (final row in transfers) row.updatedAt,
      ], marks);
      await _mark(_settlementsTable, [
        for (final row in settlements) row.updatedAt,
      ], marks);
    });
  }

  /// Everything the cache holds; null before the first update.
  Future<FinanceSnapshot?> read() async {
    final entries = await _entries();
    final memberId = entries[_Keys.memberId];
    final memberStart = entries[_Keys.memberStartDate];
    final householdStart = entries[_Keys.householdStartDate];
    final refreshedAt = entries[_Keys.refreshedAt];
    if (memberId == null ||
        memberStart == null ||
        householdStart == null ||
        refreshedAt == null) {
      return null;
    }
    final shares = <String, List<CachedShare>>{};
    for (final share in await _db.select(_db.cachedShares).get()) {
      (shares[share.lineId] ??= []).add(share);
    }
    return FinanceSnapshot(
      memberId: memberId,
      memberStartDate: memberStart,
      householdStartDate: householdStart,
      lines: await _db.select(_db.cachedLines).get(),
      shares: shares,
      transactions: {
        for (final row in await _db.select(_db.cachedTransactions).get())
          row.id: row,
      },
      accounts: {
        for (final row in await _db.select(_db.cachedAccounts).get())
          row.id: row,
      },
      categories: {
        for (final row in await _db.select(_db.cachedCategories).get())
          row.id: row,
      },
      tags: {
        for (final row in await _db.select(_db.cachedTags).get()) row.id: row,
      },
      plans: {
        for (final row in await _db.select(_db.cachedPlans).get()) row.id: row,
      },
      members: {
        for (final row in await _db.select(_db.cachedMembers).get())
          row.id: row,
      },
      transfers: {
        for (final row in await _db.select(_db.cachedTransfers).get())
          row.id: row,
      },
      settlements: {
        for (final row in await _db.select(_db.cachedSettlements).get())
          row.id: row,
      },
      unclassified: int.parse(entries[_Keys.unclassified] ?? '0'),
      refreshedAt: DateTime.parse(refreshedAt),
    );
  }

  /// The number to classify of the last update, or of the hub; null before
  /// the first.
  Future<int?> unclassified() async {
    final value = (await _entries())[_Keys.unclassified];
    return value == null ? null : int.parse(value);
  }

  /// Saves the number to classify read by the hub, the same function.
  Future<void> saveUnclassified(int count) =>
      _put(_Keys.unclassified, '$count');

  /// The snapshot of the hub, as [saveHub] wrote it; null without one.
  Future<String?> readHub() async => (await _entries())[_Keys.hub];

  Future<void> saveHub(String json) => _put(_Keys.hub, json);

  /// Removes everything.
  Future<void> clear() => _db.clearAll();

  Future<void> close() => _db.close();

  Future<Map<String, String>> _entries() async => {
    for (final entry in await _db.select(_db.cacheEntries).get())
      entry.key: entry.value,
  };

  Future<void> _put(String key, String value) => _db
      .into(_db.cacheEntries)
      .insertOnConflictUpdate(CacheEntry(key: key, value: value));

  /// Keeps the latest of the times seen for [table].
  Future<void> _mark(
    String table,
    List<String> times,
    Map<String, String> entries,
  ) async {
    final old = entries[_Keys.watermark(table)];
    var latest = old;
    for (final time in times) {
      if (latest == null ||
          DateTime.parse(time).isAfter(DateTime.parse(latest))) {
        latest = time;
      }
    }
    if (latest != null && latest != old) {
      await _put(_Keys.watermark(table), latest);
    }
  }

  Future<void> _replace<T extends Table, D extends Insertable<D>>(
    TableInfo<T, D> table,
    List<D> rows,
  ) async {
    await _db.delete(table).go();
    await _db.batch((batch) => batch.insertAll(table, rows));
  }

  /// Writes [rows] over the cache, and removes the ones that [leaves].
  Future<void> _merge<T extends Table, D extends Insertable<D>>(
    TableInfo<T, D> table,
    List<D> rows,
    bool Function(D row) leaves,
    Expression<bool> Function(D row) isRow,
  ) async {
    for (final row in rows) {
      if (leaves(row)) {
        await (_db.delete(table)..where((_) => isRow(row))).go();
      }
    }
    await _db.batch(
      (batch) => batch.insertAllOnConflictUpdate(table, [
        for (final row in rows)
          if (!leaves(row)) row,
      ]),
    );
  }
}
