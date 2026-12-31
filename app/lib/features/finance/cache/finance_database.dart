import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

part 'finance_database.g.dart';

/// Version of the shape of the cache. When it changes the copies are made
/// again from scratch; from version 2 the operations waiting to be sent
/// ([PendingOps]) stay. Version 3: the `version` of transactions, transfers
/// and plans, the weights of the plans, the funding account and the email
/// of the PayPal accounts. Version 4: who entered a manual movement.
/// Version 5: the manual movements merged into a movement of the bank.
/// Version 6: the `version` of the settlements ("Non è un conguaglio").
/// Version 7: the expense a settlement refers to. Version 8: the people of
/// the address book, the advances and their refunds. Version 9: the next
/// date of the plans and the cancelled ones. Version 10: the category that
/// took the lines of a merged one. Version 11: the names written by hand,
/// the times and the notes. Version 12: the PayPal payment made before the
/// start date. Version 13: the debts to the people of the address book, what
/// was given back and the offsets (`docs/spec/debiti.md`).
const financeCacheVersion = 13;

/// The first version that keeps [PendingOps] across a change of version.
const _firstVersionWithPendingOps = 2;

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

  /// `HH:MM`; null without one.
  TextColumn get movementTime => text().nullable()();
  TextColumn get counterparty => text().nullable()();

  /// The name written by who paid, in place of [counterparty].
  TextColumn get customName => text().nullable()();
  TextColumn get paidByMemberId => text()();
  TextColumn get transferId => text().nullable()();
  TextColumn get settlementId => text().nullable()();
  TextColumn get installmentPlanId => text().nullable()();

  /// Always null in the cache: a deleted line leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  /// `version`, which the classification functions compare.
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Tags of the visible lines (`line_tags`).
@DataClassName('CachedLineTag')
class CachedLineTags extends Table {
  TextColumn get lineId => text()();
  TextColumn get tagId => text()();

  @override
  Set<Column<Object>> get primaryKey => {lineId, tagId};
}

/// Notes of the lines the own member is involved in (`line_notes`).
@DataClassName('CachedLineNote')
class CachedLineNotes extends Table {
  TextColumn get lineId => text()();
  TextColumn get note => text()();

  @override
  Set<Column<Object>> get primaryKey => {lineId};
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

  /// `bank`, `manual`, or `offset`: the two internal movements of an offset
  /// with a person, never in the lists.
  TextColumn get source => text()();
  TextColumn get paidByMemberId => text()();

  /// Who entered a manual movement (`entered_by_member_id`): for an
  /// expense paid by another member, the one who wrote it. Null for the
  /// movements of the banks.
  TextColumn get enteredByMemberId => text().nullable()();
  TextColumn get movementDate => text()();

  /// `HH:MM`; null without one.
  TextColumn get movementTime => text().nullable()();

  /// `YYYY-MM-DD`; null when the bank gave none.
  TextColumn get bookingDate => text().nullable()();
  IntColumn get amountCents => integer()();
  TextColumn get currency => text()();

  /// The original currency of a movement abroad, and its rate as Supabase
  /// writes it: only shown, never computed.
  IntColumn get originalAmountCents => integer().nullable()();
  TextColumn get originalCurrency => text().nullable()();
  TextColumn get exchangeRate => text().nullable()();

  /// A charge to PayPal: the day and the name of its payment, when it was
  /// made before the start date (`docs/spec/sincronizzazione.md`, 7.1).
  TextColumn get earlyPaymentOn => text().nullable()();
  TextColumn get earlyPaymentName => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get counterparty => text().nullable()();

  /// The name written by who paid, in place of [counterparty].
  TextColumn get customName => text().nullable()();
  TextColumn get installmentPlanId => text().nullable()();

  /// Always null in the cache: a deleted transaction leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  /// `version`: the change of date compares it.
  IntColumn get version => integer()();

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

  /// PayPal only: the bank or card account that funds it.
  TextColumn get fundingAccountId => text().nullable()();

  /// PayPal only: the email of the account, for "PayPal (email)". Never
  /// the IBAN or the card of the other accounts.
  TextColumn get identifier => text().nullable()();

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

  /// Only for a personal category.
  TextColumn get ownerMemberId => text().nullable()();

  /// `cash_difference` for the Differenza di cassa.
  TextColumn get systemKey => text().nullable()();
  BoolColumn get deductible730Default => boolean()();
  IntColumn get position => integer()();
  BoolColumn get archived => boolean()();

  /// The category that took its lines (`merge_categories`).
  TextColumn get mergedIntoId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Tags of the household, shared and own (`tags`).
@DataClassName('CachedTag')
class CachedTags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get scope => text()();

  /// Only for a personal tag.
  TextColumn get ownerMemberId => text().nullable()();
  BoolColumn get archived => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Instalment plans of the own accounts, also the cancelled ones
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

  /// `YYYY-MM-DD`: when the next instalment is due; null once completed.
  TextColumn get nextDueDate => text().nullable()();

  /// `deleted_at` set: cancelled by the owner, who can bring it back.
  BoolColumn get cancelled => boolean()();

  /// `version`, which `classify_plan` compares.
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Weights of the plans of the own accounts (`installment_plan_shares`).
@DataClassName('CachedPlanShare')
class CachedPlanShares extends Table {
  TextColumn get planId => text()();
  TextColumn get memberId => text()();

  /// `numeric` as Supabase writes it.
  TextColumn get weight => text()();

  @override
  Set<Column<Object>> get primaryKey => {planId, memberId};
}

/// Members of the household, also the ones who left, with the name shown;
/// null when the profile is not readable ("Ex membro").
@DataClassName('CachedMember')
class CachedMembers extends Table {
  TextColumn get id => text()();
  TextColumn get displayName => text().nullable()();
  TextColumn get startDate => text()();

  /// When the member joined: the ties of `split_cents` follow it.
  TextColumn get joinedAt => text()();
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

  /// The two movements, either may be missing, and the PayPal payment the
  /// transfer funded.
  TextColumn get outTransactionId => text().nullable()();
  TextColumn get inTransactionId => text().nullable()();
  TextColumn get fundedTransactionId => text().nullable()();
  TextColumn get origin => text()();

  /// Always null in the cache: a deleted transfer leaves it.
  TextColumn get deletedAt => text().nullable()();
  TextColumn get updatedAt => text()();

  /// `version`, which `cancel_transfer` compares.
  IntColumn get version => integer()();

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
  IntColumn get version => integer()();

  /// The expense line the settlement refers to (it6-8); only informative.
  TextColumn get expenseLineId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A manual movement merged into a movement of the bank
/// (`transactions.merged_into_id` with `deleted_at`,
/// `docs/spec/inserimento.md`, "Unione con i movimenti importati"): the
/// label "Unita" and "Inserita a mano da Anna · 5 dic" in E1 of the movement
/// of the bank.
@DataClassName('CachedMerge')
class CachedMerges extends Table {
  /// The movement of the bank.
  TextColumn get bankTransactionId => text()();

  /// The manual movement, deleted.
  TextColumn get manualTransactionId => text()();

  /// Who entered the manual movement.
  TextColumn get enteredByMemberId => text().nullable()();

  /// When the manual movement was entered, ISO 8601.
  TextColumn get enteredAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {bankTransactionId};
}

/// The own address book (`contacts`): the people outside the household,
/// archived ones included.
@DataClassName('CachedContact')
class CachedContacts extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  BoolColumn get archived => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Lines a person outside the household gives back (`advances`), for the
/// visible lines.
@DataClassName('CachedAdvance')
class CachedAdvances extends Table {
  TextColumn get id => text()();
  TextColumn get lineId => text()();
  TextColumn get contactId => text()();

  /// The name of the person, copied: the other members involved have not
  /// the person in their address book.
  TextColumn get contactName => text()();
  IntColumn get expectedCents => integer()();

  /// "Trasforma in spesa": the line is an expense again.
  BoolColumn get writtenOff => boolean()();

  /// `version`, which goes up at each refund.
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Refunds of the visible advances (`advance_repayments`).
@DataClassName('CachedRepayment')
class CachedRepayments extends Table {
  TextColumn get advanceId => text()();

  /// The line of the refund: of one advance only.
  TextColumn get lineId => text()();
  IntColumn get amountCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {lineId};
}

/// Expenses a person outside the household paid for the own member
/// (`debts`): the whole movement is owed.
@DataClassName('CachedDebt')
class CachedDebts extends Table {
  TextColumn get id => text()();
  TextColumn get transactionId => text()();
  TextColumn get contactId => text()();

  /// `version`, which goes up at each repayment.
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// What was given back of the own debts (`debt_repayments`).
@DataClassName('CachedDebtRepayment')
class CachedDebtRepayments extends Table {
  TextColumn get debtId => text()();

  /// The line of the repayment: of one debt only.
  TextColumn get lineId => text()();
  IntColumn get amountCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {lineId};
}

/// The settlements with a person, "Pareggia" (`person_settlements`).
@DataClassName('CachedPersonSettlement')
class CachedPersonSettlements extends Table {
  TextColumn get id => text()();
  TextColumn get contactId => text()();
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// The lines of the movement that paid the difference of a settlement
/// (`person_settlement_lines`).
@DataClassName('CachedPersonSettlementLine')
class CachedPersonSettlementLines extends Table {
  TextColumn get lineId => text()();
  TextColumn get settlementId => text()();

  @override
  Set<Column<Object>> get primaryKey => {lineId};
}

/// The two internal movements that set an advance and a debt against each
/// other (`debt_offsets`).
@DataClassName('CachedOffset')
class CachedOffsets extends Table {
  TextColumn get refundTransactionId => text()();
  TextColumn get repaymentTransactionId => text()();
  TextColumn get settlementId => text()();

  @override
  Set<Column<Object>> get primaryKey => {refundTransactionId};
}

/// Versions of the default shares of the household (`default_share_sets`),
/// for "Con tutti" also offline.
@DataClassName('CachedShareSet')
class CachedShareSets extends Table {
  TextColumn get id => text()();

  /// `YYYY-MM-DD`.
  TextColumn get validFrom => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Weights of each version of the default shares
/// (`default_share_weights`).
@DataClassName('CachedShareWeight')
class CachedShareWeights extends Table {
  TextColumn get setId => text()();
  TextColumn get memberId => text()();

  /// `numeric` as Supabase writes it.
  TextColumn get weight => text()();

  @override
  Set<Column<Object>> get primaryKey => {setId, memberId};
}

/// Operations waiting to be sent to Supabase, or sent and not yet in the
/// cache, or refused by it (`docs/spec/dettaglio.md`, section 1). Not a
/// copy: they stay when the version of the cache changes, and go only when
/// the user leaves the account.
@DataClassName('PendingOp')
class PendingOps extends Table {
  /// A UUID made on the device.
  TextColumn get id => text()();

  /// `classify_line` or `insert_movement`.
  TextColumn get op => text()();

  /// The line of `classify_line`; the id of the new movement of
  /// `insert_movement`, made on the device.
  TextColumn get lineId => text()();

  /// The whole state wanted, as JSON. `classify_line`: `kind`,
  /// `category_id`, `shares`, `tag_ids`, `deductible_730`,
  /// `excluded_from_budget`. `insert_movement`: the argument of
  /// `save_manual_movement`.
  TextColumn get state => text()();

  /// The `version` read when the first change of the line was made.
  IntColumn get readVersion => integer()();

  /// Whether a conflict sends the same state again with the new version
  /// (E1: the last one wins).
  BoolColumn get reapplyOnConflict => boolean()();

  /// ISO 8601, by the clock of the device: the order of sending.
  TextColumn get createdAt => text()();

  /// ISO 8601: not sent before then ("Annulla" of a snackbar).
  TextColumn get holdUntil => text().nullable()();

  /// Sendings that did not reach an answer.
  IntColumn get attempts => integer()();

  /// `pending`, `sent` or `rejected`.
  TextColumn get status => text()();

  /// The key of the refusal.
  TextColumn get errorKey => text().nullable()();

  /// The `version` Supabase returned for a `sent` operation.
  IntColumn get returnedVersion => integer().nullable()();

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
    CachedLineTags,
    CachedLineNotes,
    CachedShares,
    CachedTransactions,
    CachedAccounts,
    CachedCategories,
    CachedTags,
    CachedPlans,
    CachedPlanShares,
    CachedMembers,
    CachedTransfers,
    CachedSettlements,
    CachedMerges,
    CachedContacts,
    CachedAdvances,
    CachedRepayments,
    CachedDebts,
    CachedDebtRepayments,
    CachedPersonSettlements,
    CachedPersonSettlementLines,
    CachedOffsets,
    CachedShareSets,
    CachedShareWeights,
    CacheEntries,
    PendingOps,
  ],
)
class FinanceDatabase extends _$FinanceDatabase {
  new(super.e) : _schemaVersion = financeCacheVersion;

  /// A database that says it has [version]: the tests of a change of
  /// version.
  @visibleForTesting
  new withVersion(super.e, int version) : _schemaVersion = version;

  final int _schemaVersion;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      // Another version: the copies go, and the next update reads them all
      // again. From version 2 the operations waiting to be sent stay.
      final keep = from >= _firstVersionWithPendingOps
          ? pendingOps.actualTableName
          : null;
      final tables = await customSelect(
        "select name from sqlite_master where type = 'table' "
        "and name not like 'sqlite_%'",
      ).get();
      for (final table in tables) {
        final name = table.read<String>('name');
        if (name == keep) continue;
        await customStatement('drop table if exists "$name"');
      }
      for (final table in allTables) {
        if (table.actualTableName == keep) continue;
        await migrator.createTable(table);
      }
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

/// The name a line shows: the one written by who paid, or the bank's.
extension CachedLineName on CachedLine {
  String? get shownName => customName ?? counterparty;
}

/// The name a transaction shows, as [CachedLineName].
extension CachedTransactionName on CachedTransaction {
  String? get shownName => customName ?? counterparty;
}
