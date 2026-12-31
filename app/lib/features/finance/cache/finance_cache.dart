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
    required this.householdId,
    required this.householdStartDate,
    required this.lines,
    required this.shares,
    required this.lineTags,
    required this.transactions,
    required this.accounts,
    required this.categories,
    required this.tags,
    required this.plans,
    required this.planShares,
    required this.members,
    required this.transfers,
    required this.settlements,
    required this.shareSets,
    required this.unclassified,
    required this.refreshedAt,
    this.queued = const {},
    this.merges = const {},
    this.contacts = const {},
    this.advances = const {},
    this.repayments = const [],
    this.debts = const {},
    this.debtRepayments = const [],
    this.personSettlements = const {},
    this.settlementOfLine = const {},
    this.offsets = const [],
    this.cancelledPlans = const {},
    this.lineNotes = const {},
  });

  /// The own member.
  final String memberId;

  /// `YYYY-MM-DD`.
  final String memberStartDate;
  final String householdId;
  final String householdStartDate;

  final List<CachedLine> lines;

  /// Shares by line id.
  final Map<String, List<CachedShare>> shares;

  /// Tag ids by line id.
  final Map<String, List<String>> lineTags;

  /// Notes by line id, of the lines the own member is involved in.
  final Map<String, String> lineNotes;

  final Map<String, CachedTransaction> transactions;
  final Map<String, CachedAccount> accounts;
  final Map<String, CachedCategory> categories;
  final Map<String, CachedTag> tags;

  /// The plans in force, by id.
  final Map<String, CachedPlan> plans;

  /// The plans the owner cancelled (E6), by id: their instalments are
  /// expenses like any other.
  final Map<String, CachedPlan> cancelledPlans;

  /// The weights of the plans by plan id, by member, as Supabase writes
  /// them.
  final Map<String, Map<String, String>> planShares;
  final Map<String, CachedMember> members;
  final Map<String, CachedTransfer> transfers;
  final Map<String, CachedSettlement> settlements;

  /// The versions of the default shares, from the oldest, with their
  /// weights by member.
  final List<ShareSet> shareSets;

  /// `unclassified_count()` at the last update.
  final int unclassified;

  /// When the last update ended, by the clock of the device.
  final DateTime refreshedAt;

  /// The transactions of the new movements still in the queue of the
  /// device (`docs/spec/inserimento.md`, "Movimenti non inviati"): shown,
  /// never in the totals.
  final Set<String> queued;

  /// The manual movements merged into a movement of the bank, by the id of
  /// the movement of the bank.
  final Map<String, CachedMerge> merges;

  /// The own address book, archived people included, by id.
  final Map<String, CachedContact> contacts;

  /// The advances of the visible lines, by the id of the line; also the
  /// ones made an expense.
  final Map<String, CachedAdvance> advances;

  /// The refunds of those advances.
  final List<CachedRepayment> repayments;

  /// The own debts to the people outside the household, by the id of the
  /// transaction (`docs/spec/debiti.md`).
  final Map<String, CachedDebt> debts;

  /// What was given back of those debts.
  final List<CachedDebtRepayment> debtRepayments;

  /// The settlements with a person ("Pareggia"), by id; which one made a
  /// line of a movement, and their offsets.
  final Map<String, CachedPersonSettlement> personSettlements;
  final Map<String, String> settlementOfLine;
  final List<CachedOffset> offsets;

  /// The same snapshot with other [lines], [shares], [lineTags],
  /// [transactions], [unclassified] and [queued]: the operations waiting to
  /// be sent, applied on top.
  FinanceSnapshot copyWith({
    List<CachedLine>? lines,
    Map<String, List<CachedShare>>? shares,
    Map<String, List<String>>? lineTags,
    Map<String, CachedTransaction>? transactions,
    int? unclassified,
    Set<String>? queued,
  }) => FinanceSnapshot(
    memberId: memberId,
    memberStartDate: memberStartDate,
    householdId: householdId,
    householdStartDate: householdStartDate,
    lines: lines ?? this.lines,
    shares: shares ?? this.shares,
    lineTags: lineTags ?? this.lineTags,
    lineNotes: lineNotes,
    transactions: transactions ?? this.transactions,
    accounts: accounts,
    categories: categories,
    tags: tags,
    plans: plans,
    cancelledPlans: cancelledPlans,
    planShares: planShares,
    members: members,
    transfers: transfers,
    settlements: settlements,
    shareSets: shareSets,
    unclassified: unclassified ?? this.unclassified,
    refreshedAt: refreshedAt,
    queued: queued ?? this.queued,
    merges: merges,
    contacts: contacts,
    advances: advances,
    repayments: repayments,
    debts: debts,
    debtRepayments: debtRepayments,
    personSettlements: personSettlements,
    settlementOfLine: settlementOfLine,
    offsets: offsets,
  );
}

/// A version of the default shares of the household: from [validFrom],
/// `YYYY-MM-DD`, the [weights] by member, as Supabase writes them.
@immutable
class ShareSet {
  const new({required this.validFrom, required this.weights});

  final String validFrom;
  final Map<String, String> weights;
}

/// Keys of [CacheEntries].
abstract final class _Keys {
  static const memberId = 'member_id';
  static const memberStartDate = 'member_start_date';
  static const householdId = 'household_id';
  static const householdStartDate = 'household_start_date';
  static const unclassified = 'unclassified';
  static const refreshedAt = 'refreshed_at';
  static const hub = 'hub';
  static const summary = 'summary';
  static const investments = 'investments';
  static const analysis = 'analysis';
  static const reports = 'reports';
  static const piggyBanks = 'piggy_banks';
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
    final lineTags = await remote.readLineTags();
    final lineNotes = await remote.readLineNotes();

    await _db.transaction(() async {
      if (full) {
        // The snapshots of the hub and of the Summary and the operations
        // waiting to be sent stay; the marks of the changes go.
        for (final table in _db.allTables) {
          if (table != _db.cacheEntries && table != _db.pendingOps) {
            await _db.delete(table).go();
          }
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
      await _replace(_db.cachedPlanShares, basics.planShares);
      await _replace(_db.cachedShareSets, basics.shareSets);
      await _replace(_db.cachedShareWeights, basics.shareWeights);
      await _replace(_db.cachedMerges, basics.merges);
      await _replace(_db.cachedContacts, basics.contacts);
      await _replace(_db.cachedAdvances, basics.advances);
      await _replace(_db.cachedRepayments, basics.repayments);
      await _replace(_db.cachedDebts, basics.debts);
      await _replace(_db.cachedDebtRepayments, basics.debtRepayments);
      await _replace(_db.cachedPersonSettlements, basics.personSettlements);
      await _replace(
        _db.cachedPersonSettlementLines,
        basics.personSettlementLines,
      );
      await _replace(_db.cachedOffsets, basics.offsets);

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
      await _replace(_db.cachedLineTags, [
        for (final tag in lineTags)
          if (lineIds.contains(tag.lineId)) tag,
      ]);
      await _replace(_db.cachedLineNotes, [
        for (final note in lineNotes)
          if (lineIds.contains(note.lineId)) note,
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
      await _put(_Keys.householdId, basics.householdId);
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
    final householdId = entries[_Keys.householdId];
    final refreshedAt = entries[_Keys.refreshedAt];
    if (memberId == null ||
        householdId == null ||
        memberStart == null ||
        householdStart == null ||
        refreshedAt == null) {
      return null;
    }
    final shares = <String, List<CachedShare>>{};
    for (final share in await _db.select(_db.cachedShares).get()) {
      (shares[share.lineId] ??= []).add(share);
    }
    final lineTags = <String, List<String>>{};
    for (final tag in await _db.select(_db.cachedLineTags).get()) {
      (lineTags[tag.lineId] ??= []).add(tag.tagId);
    }
    final weights = <String, Map<String, String>>{};
    for (final weight in await _db.select(_db.cachedShareWeights).get()) {
      (weights[weight.setId] ??= {})[weight.memberId] = weight.weight;
    }
    final planShares = <String, Map<String, String>>{};
    for (final share in await _db.select(_db.cachedPlanShares).get()) {
      (planShares[share.planId] ??= {})[share.memberId] = share.weight;
    }
    final sets = await _db.select(_db.cachedShareSets).get()
      ..sort((a, b) => a.validFrom.compareTo(b.validFrom));
    final plans = await _db.select(_db.cachedPlans).get();
    return FinanceSnapshot(
      memberId: memberId,
      memberStartDate: memberStart,
      householdId: householdId,
      householdStartDate: householdStart,
      lines: await _db.select(_db.cachedLines).get(),
      shares: shares,
      lineTags: lineTags,
      lineNotes: {
        for (final row in await _db.select(_db.cachedLineNotes).get())
          row.lineId: row.note,
      },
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
        for (final row in plans)
          if (!row.cancelled) row.id: row,
      },
      cancelledPlans: {
        for (final row in plans)
          if (row.cancelled) row.id: row,
      },
      planShares: planShares,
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
      shareSets: [
        for (final set in sets)
          ShareSet(validFrom: set.validFrom, weights: weights[set.id] ?? {}),
      ],
      unclassified: int.parse(entries[_Keys.unclassified] ?? '0'),
      refreshedAt: DateTime.parse(refreshedAt),
      merges: {
        for (final row in await _db.select(_db.cachedMerges).get())
          row.bankTransactionId: row,
      },
      contacts: {
        for (final row in await _db.select(_db.cachedContacts).get())
          row.id: row,
      },
      advances: {
        for (final row in await _db.select(_db.cachedAdvances).get())
          row.lineId: row,
      },
      repayments: await _db.select(_db.cachedRepayments).get(),
      debts: {
        for (final row in await _db.select(_db.cachedDebts).get())
          row.transactionId: row,
      },
      debtRepayments: await _db.select(_db.cachedDebtRepayments).get(),
      personSettlements: {
        for (final row in await _db.select(_db.cachedPersonSettlements).get())
          row.id: row,
      },
      settlementOfLine: {
        for (final row
            in await _db.select(_db.cachedPersonSettlementLines).get())
          row.lineId: row.settlementId,
      },
      offsets: await _db.select(_db.cachedOffsets).get(),
    );
  }

  /// Writes [lines] over the cache: the lines read again after a conflict
  /// or an answer of Supabase. A line that is deleted, or missing from what
  /// was asked ([asked]), leaves with its shares, tags and note.
  Future<void> putLines(List<CachedLine> lines, {List<String>? asked}) =>
      _db.transaction(() async {
        final arrived = {for (final line in lines) line.id};
        final gone = [
          for (final line in lines)
            if (line.deletedAt != null) line.id,
          for (final id in asked ?? const <String>[])
            if (!arrived.contains(id)) id,
        ];
        await _db.batch(
          (batch) => batch.insertAllOnConflictUpdate(_db.cachedLines, [
            for (final line in lines)
              if (line.deletedAt == null) _Whole(line),
          ]),
        );
        if (gone.isNotEmpty) await removeLines(gone);
      });

  /// Writes the [shares] and [tags] of the lines [lineIds] over theirs.
  Future<void> putLineDetails(
    List<String> lineIds,
    List<CachedShare> shares,
    List<CachedLineTag> tags,
  ) => _db.transaction(() async {
    final cached = {
      for (final line in await (_db.select(
        _db.cachedLines,
      )..where((row) => row.id.isIn(lineIds))).get())
        line.id,
    };
    await (_db.delete(
      _db.cachedShares,
    )..where((row) => row.lineId.isIn(lineIds))).go();
    await (_db.delete(
      _db.cachedLineTags,
    )..where((row) => row.lineId.isIn(lineIds))).go();
    await _db.batch((batch) {
      batch
        ..insertAll(_db.cachedShares, [
          for (final share in shares)
            if (cached.contains(share.lineId)) share,
        ])
        ..insertAll(_db.cachedLineTags, [
          for (final tag in tags)
            if (cached.contains(tag.lineId)) tag,
        ]);
    });
  });

  /// Removes the lines [ids], with their shares, tags and notes.
  Future<void> removeLines(List<String> ids) => _db.transaction(() async {
    await (_db.delete(_db.cachedLines)..where((row) => row.id.isIn(ids))).go();
    await (_db.delete(
      _db.cachedShares,
    )..where((row) => row.lineId.isIn(ids))).go();
    await (_db.delete(
      _db.cachedLineTags,
    )..where((row) => row.lineId.isIn(ids))).go();
    await (_db.delete(
      _db.cachedLineNotes,
    )..where((row) => row.lineId.isIn(ids))).go();
  });

  /// The operations kept on the device, in the order they were made.
  Future<List<PendingOp>> readOps() =>
      (_db.select(_db.pendingOps)..orderBy([
            (op) => OrderingTerm.asc(op.createdAt),
            (op) => OrderingTerm.asc(op.id),
          ]))
          .get();

  /// Writes [op] over the one with its id.
  Future<void> putOp(PendingOp op) =>
      _db.into(_db.pendingOps).insertOnConflictUpdate(_Whole(op));

  Future<void> deleteOp(String id) =>
      (_db.delete(_db.pendingOps)..where((op) => op.id.equals(id))).go();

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

  /// The snapshot of the Summary, as [saveSummary] wrote it; null without
  /// one.
  Future<String?> readSummary() async => (await _entries())[_Keys.summary];

  Future<void> saveSummary(String json) => _put(_Keys.summary, json);

  /// The snapshot of the investments, as [saveInvestments] wrote it; null
  /// without one.
  Future<String?> readInvestments() async =>
      (await _entries())[_Keys.investments];

  Future<void> saveInvestments(String json) => _put(_Keys.investments, json);

  /// The snapshot of the Analysis, as [saveAnalysis] wrote it; null without
  /// one.
  Future<String?> readAnalysis() async => (await _entries())[_Keys.analysis];

  Future<void> saveAnalysis(String json) => _put(_Keys.analysis, json);

  /// The snapshot of the reports, as [saveReports] wrote it; null without
  /// one.
  Future<String?> readReports() async => (await _entries())[_Keys.reports];

  Future<void> saveReports(String json) => _put(_Keys.reports, json);

  /// The snapshot of the piggy banks, as [savePiggyBanks] wrote it; null
  /// without one.
  Future<String?> readPiggyBanks() async =>
      (await _entries())[_Keys.piggyBanks];

  Future<void> savePiggyBanks(String json) => _put(_Keys.piggyBanks, json);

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
          if (!leaves(row)) _Whole(row),
      ]),
    );
  }
}

/// [row] with every column, the null ones too: drift leaves out the null
/// values of a data class, and an update would keep the old ones (a line
/// back to classify would keep its kind).
class _Whole<D> implements Insertable<D> {
  const new(this.row);

  final Insertable<D> row;

  @override
  Map<String, Expression<Object>> toColumns(bool nullToAbsent) =>
      row.toColumns(false);
}
