import 'package:drift/drift.dart';

part 'finance_database.g.dart';

/// Version of the shape of the cache. When it changes the cache is made
/// again from scratch: it holds only copies of what Supabase has.
const financeCacheVersion = 1;

/// Visible lines of `transaction_lines`, with their copies of the
/// transaction (`docs/spec/schema.md`, section 5). Dates are `YYYY-MM-DD`,
/// times ISO 8601 as Supabase writes them.
@DataClassName('CachedLine')
class CachedLines extends Table {
  TextColumn get id => text()();
  TextColumn get transactionId => text()();
  IntColumn get position => integer()();
  IntColumn get amountCents => integer()();

  /// Null: to classify.
  TextColumn get kind => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  BoolColumn get excludedFromBudget => boolean()();
  BoolColumn get deductible730 => boolean()();
  TextColumn get movementDate => text()();
  TextColumn get counterparty => text().nullable()();
  TextColumn get paidByMemberId => text()();
  TextColumn get transferId => text().nullable()();
  TextColumn get settlementId => text().nullable()();
  TextColumn get installmentPlanId => text().nullable()();

  /// Always null in the cache: a deleted line leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Shares of the visible lines (`line_shares`).
@DataClassName('CachedShare')
class CachedShares extends Table {
  TextColumn get lineId => text()();
  TextColumn get memberId => text()();

  /// `numeric(12,4)` as Supabase writes it: only read again, never summed.
  TextColumn get weight => text()();
  IntColumn get amountCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {lineId, memberId};
}

/// The own transactions (`transactions`): title, bank text and account.
@DataClassName('CachedTransaction')
class CachedTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text().nullable()();
  TextColumn get paidByMemberId => text()();
  TextColumn get movementDate => text()();
  IntColumn get amountCents => integer()();
  TextColumn get currency => text()();
  TextColumn get description => text().nullable()();
  TextColumn get counterparty => text().nullable()();
  TextColumn get installmentPlanId => text().nullable()();

  /// Always null in the cache: a deleted transaction leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// The own accounts (`accounts`), with the name shown.
@DataClassName('CachedAccount')
class CachedAccounts extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get displayName => text()();
  BoolColumn get archived => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Categories of the household, shared and own (`categories`).
@DataClassName('CachedCategory')
class CachedCategories extends Table {
  TextColumn get id => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get kind => text()();
  TextColumn get scope => text()();
  BoolColumn get archived => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Tags of the household, shared and own (`tags`).
@DataClassName('CachedTag')
class CachedTags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get scope => text()();
  BoolColumn get archived => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Instalment plans of the own accounts, not deleted
/// (`installment_plans`).
@DataClassName('CachedPlan')
class CachedPlans extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get merchant => text()();
  IntColumn get totalCents => integer()();
  IntColumn get installmentsCount => integer()();
  TextColumn get purchaseDate => text()();
  IntColumn get installmentsBeforeStart => integer()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get status => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Members of the household, also the ones who left, with the name shown;
/// null when the profile is not readable ("Ex membro").
@DataClassName('CachedMember')
class CachedMembers extends Table {
  TextColumn get id => text()();
  TextColumn get displayName => text().nullable()();
  TextColumn get startDate => text()();
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Transfers between the own accounts (`transfers`), for "Automatico" and
/// the two accounts of the subtitle.
@DataClassName('CachedTransfer')
class CachedTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get fromAccountId => text()();
  TextColumn get toAccountId => text()();
  TextColumn get origin => text()();

  /// Always null in the cache: a deleted transfer leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Settlements of the own member (`settlements`), for "Automatico".
@DataClassName('CachedSettlement')
class CachedSettlements extends Table {
  TextColumn get id => text()();
  TextColumn get origin => text()();

  /// Always null in the cache: a deleted settlement leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Single values of the cache: the marks of the last update, the number to
/// classify and the snapshot of the hub.
@DataClassName('CacheEntry')
class CacheEntries extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// The cache of the finances of one account, on the device
/// (`docs/spec/movimenti.md`, section 1). Only copies: when its version
/// changes it is made again from scratch.
@DriftDatabase(
  tables: [
    CachedLines,
    CachedShares,
    CachedTransactions,
    CachedAccounts,
    CachedCategories,
    CachedTags,
    CachedPlans,
    CachedMembers,
    CachedTransfers,
    CachedSettlements,
    CacheEntries,
  ],
)
class FinanceDatabase extends _$FinanceDatabase {
  new(super.e);

  @override
  int get schemaVersion => financeCacheVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      // Another version: everything goes, and the next update reads it all
      // again.
      final tables = await customSelect(
        "select name from sqlite_master where type = 'table' "
        "and name not like 'sqlite_%'",
      ).get();
      for (final table in tables) {
        await customStatement(
          'drop table if exists "${table.read<String>('name')}"',
        );
      }
      await migrator.createAll();
    },
  );

  /// Removes every row, and the pages they used.
  Future<void> clearAll() async {
    await transaction(() async {
      for (final table in allTables) {
        await delete(table).go();
      }
    });
    await customStatement('vacuum');
  }
}
