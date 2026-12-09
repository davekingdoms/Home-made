import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';

/// Invented ids of the household of the tests: Anna (the own member),
/// Bruno and Carla.
const annaId = 'member-anna';
const brunoId = 'member-bruno';
const carlaId = 'member-carla';

/// Invented own accounts.
const bankId = 'account-bank';
const cardId = 'account-card';
const paypalId = 'account-paypal';

/// Invented categories: Cibo › Spesa, and Stipendio.
const foodId = 'category-food';
const groceryId = 'category-grocery';
const salaryId = 'category-salary';

/// Start date of the own member, `YYYY-MM-DD`: the household of the hub
/// tests starts then too.
const startDate = '2031-03-01';

/// An invented time of Supabase, some minutes after [base].
String serverTime(int minutes, {DateTime? base}) =>
    (base ?? DateTime.utc(2031, 12, 6, 9))
        .add(Duration(minutes: minutes))
        .toIso8601String();

CachedMember member(
  String id,
  String name, {
  bool active = true,
  String start = startDate,
}) => CachedMember(
  id: id,
  displayName: active ? name : null,
  startDate: start,
  active: active,
);

/// Anna and Bruno.
List<CachedMember> twoMembers() => [
  member(annaId, 'Anna'),
  member(brunoId, 'Bruno'),
];

/// Banca Uno, Carta Uno and PayPal.
List<CachedAccount> ownAccounts() => const [
  CachedAccount(
    id: bankId,
    kind: 'bank',
    displayName: 'Banca Uno',
    archived: false,
  ),
  CachedAccount(
    id: cardId,
    kind: 'card',
    displayName: 'Carta Uno',
    archived: false,
  ),
  CachedAccount(
    id: paypalId,
    kind: 'paypal',
    displayName: 'PayPal',
    archived: false,
  ),
];

List<CachedCategory> someCategories() => const [
  CachedCategory(
    id: foodId,
    name: 'Cibo',
    kind: 'expense',
    scope: 'shared',
    archived: false,
  ),
  CachedCategory(
    id: groceryId,
    parentId: foodId,
    name: 'Alimentari',
    kind: 'expense',
    scope: 'shared',
    archived: false,
  ),
  CachedCategory(
    id: salaryId,
    name: 'Stipendio',
    kind: 'income',
    scope: 'shared',
    archived: false,
  ),
];

/// A transaction, of Anna unless [paidBy] says otherwise.
CachedTransaction transactionOf(
  String id, {
  required int cents,
  required String date,
  String? counterparty,
  String? description,
  String? accountId = bankId,
  String paidBy = annaId,
  String? planId,
  int minute = 0,
  String? deletedAt,
}) => CachedTransaction(
  id: id,
  accountId: accountId,
  paidByMemberId: paidBy,
  movementDate: date,
  amountCents: cents,
  currency: 'EUR',
  description: description,
  counterparty: counterparty,
  installmentPlanId: planId,
  deletedAt: deletedAt,
  createdAt: serverTime(minute),
  updatedAt: serverTime(minute),
);

/// The line of a transaction: [id] and the transaction id.
CachedLine lineOf(
  String id, {
  required String transactionId,
  required int cents,
  required String date,
  String? kind,
  String? categoryId,
  String? counterparty,
  String paidBy = annaId,
  String? transferId,
  String? settlementId,
  String? planId,
  bool excluded = false,
  bool deductible = false,
  int minute = 0,
  String? deletedAt,
}) => CachedLine(
  id: id,
  transactionId: transactionId,
  position: 1,
  amountCents: cents,
  kind: kind,
  categoryId: categoryId,
  excludedFromBudget: excluded,
  deductible730: deductible,
  movementDate: date,
  counterparty: counterparty,
  paidByMemberId: paidBy,
  transferId: transferId,
  settlementId: settlementId,
  installmentPlanId: planId,
  deletedAt: deletedAt,
  createdAt: serverTime(minute),
  updatedAt: serverTime(minute),
);

CachedShare shareOf(String lineId, String memberId, int cents) => CachedShare(
  lineId: lineId,
  memberId: memberId,
  weight: '1',
  amountCents: cents,
);

CachedPlan planOf(
  String id, {
  required String merchant,
  required int totalCents,
  required int count,
  required String purchaseDate,
  int beforeStart = 0,
  String? categoryId,
  String accountId = paypalId,
}) => CachedPlan(
  id: id,
  accountId: accountId,
  merchant: merchant,
  totalCents: totalCents,
  installmentsCount: count,
  purchaseDate: purchaseDate,
  installmentsBeforeStart: beforeStart,
  categoryId: categoryId,
  status: 'active',
);

/// [FinanceRemote] in memory, with the policies already applied: what its
/// lists hold is what the own member sees.
class FakeFinanceRemote implements FinanceRemote {
  new({
    List<CachedMember>? members,
    List<CachedAccount>? accounts,
    List<CachedCategory>? categories,
    this._unclassified = 8,
    this.unclassifiedOf,
  }) : members = members ?? twoMembers(),
       accounts = accounts ?? ownAccounts(),
       categories = categories ?? someCategories();

  String memberId = annaId;
  String householdStartDate = startDate;
  List<CachedMember> members;
  List<CachedAccount> accounts;
  List<CachedCategory> categories;
  List<CachedTag> tags = [];
  List<CachedPlan> plans = [];

  /// Rows by id, deleted ones included: the changes bring them.
  final transactions = <String, CachedTransaction>{};
  final lines = <String, CachedLine>{};
  final shares = <CachedShare>[];
  final transfers = <String, CachedTransfer>{};
  final settlements = <String, CachedSettlement>{};

  /// `unclassified_count()`, unless [unclassifiedOf] gives it.
  int get unclassified => unclassifiedOf?.call() ?? _unclassified;
  set unclassified(int count) => _unclassified = count;
  int _unclassified;

  /// Where `unclassified_count()` comes from: the same function the hub
  /// reads.
  int Function()? unclassifiedOf;

  /// When set, every read throws it.
  Exception? error;

  /// When set, [readBasics] waits for it.
  Completer<void>? gate;

  /// How many updates began.
  int updates = 0;

  /// The `changedSince` of each read of the lines.
  final lineReads = <String?>[];

  /// The ids asked one by one.
  final idReads = <String>[];

  /// Adds [transaction] with one line of the whole amount, Anna's share.
  void addMovement(
    CachedTransaction transaction, {
    String? lineId,
    String? kind,
    String? categoryId,
  }) {
    transactions[transaction.id] = transaction;
    final id = lineId ?? 'line-${transaction.id}';
    lines[id] = lineOf(
      id,
      transactionId: transaction.id,
      cents: transaction.amountCents,
      date: transaction.movementDate,
      kind: kind,
      categoryId: categoryId,
      counterparty: transaction.counterparty,
      paidBy: transaction.paidByMemberId,
      planId: transaction.installmentPlanId,
      minute: DateTime.parse(transaction.updatedAt).minute,
    );
    shares.add(
      shareOf(id, transaction.paidByMemberId, transaction.amountCents),
    );
  }

  void _check() {
    final error = this.error;
    if (error != null) throw error;
  }

  static bool _since(String updatedAt, String? since) =>
      since == null ||
      !DateTime.parse(updatedAt).isBefore(DateTime.parse(since));

  @override
  Future<FinanceBasics> readBasics() async {
    updates++;
    await gate?.future;
    _check();
    return FinanceBasics(
      memberId: memberId,
      householdStartDate: householdStartDate,
      members: members,
      accounts: accounts,
      categories: categories,
      tags: tags,
      plans: plans,
      unclassified: unclassified,
    );
  }

  @override
  Future<List<CachedTransaction>> readTransactions({
    required String from,
    String? changedSince,
  }) async {
    _check();
    return [
      for (final row in transactions.values)
        if (row.movementDate.compareTo(from) >= 0 &&
            (changedSince == null
                ? row.deletedAt == null
                : _since(row.updatedAt, changedSince)))
          row,
    ];
  }

  @override
  Future<List<CachedLine>> readLines({
    required String from,
    String? changedSince,
  }) async {
    _check();
    lineReads.add(changedSince);
    return [
      for (final row in lines.values)
        if (row.movementDate.compareTo(from) >= 0 &&
            (changedSince == null
                ? row.deletedAt == null
                : _since(row.updatedAt, changedSince)))
          row,
    ];
  }

  @override
  Future<List<CachedLine>> readLinesById(List<String> ids) async {
    _check();
    idReads.addAll(ids);
    return [for (final id in ids) ?lines[id]];
  }

  @override
  Future<List<String>> readVisibleLineIds({required String from}) async {
    _check();
    return [
      for (final row in lines.values)
        if (row.deletedAt == null && row.movementDate.compareTo(from) >= 0)
          row.id,
    ];
  }

  @override
  Future<List<CachedShare>> readShares() async {
    _check();
    return [
      for (final share in shares)
        if (lines[share.lineId]?.deletedAt == null) share,
    ];
  }

  @override
  Future<List<CachedTransfer>> readTransfers({String? changedSince}) async {
    _check();
    return [
      for (final row in transfers.values)
        if (changedSince == null
            ? row.deletedAt == null
            : _since(row.updatedAt, changedSince))
          row,
    ];
  }

  @override
  Future<List<CachedSettlement>> readSettlements({String? changedSince}) async {
    _check();
    return [
      for (final row in settlements.values)
        if (changedSince == null
            ? row.deletedAt == null
            : _since(row.updatedAt, changedSince))
          row,
    ];
  }
}

/// Cache databases in memory: a new one at each opening, kept by account so
/// that the tests can look into them.
class MemoryDatabases {
  new() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  /// The databases opened, by account.
  final opened = <String, FinanceDatabase>{};

  FinanceDatabaseOpener get opener =>
      (userId) => opened[userId] = FinanceDatabase(NativeDatabase.memory());
}

/// Cache databases in files of [dir], as the app opens them: the same
/// account finds its cache again, also in another run of the app.
class FileDatabases {
  new(this.dir) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  final Directory dir;

  /// Every database opened, to close them before the files go.
  final opened = <FinanceDatabase>[];

  FinanceDatabaseOpener get opener => (userId) {
    final db = FinanceDatabase(
      NativeDatabase(File('${dir.path}/finance_$userId')),
    );
    opened.add(db);
    return db;
  };

  Future<void> closeAll() async {
    for (final db in opened) {
      await db.close();
    }
    opened.clear();
  }
}
