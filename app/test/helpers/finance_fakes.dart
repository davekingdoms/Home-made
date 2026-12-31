import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:homemade/core/money/split_cents.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';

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
  // Anna joined first, then Bruno, then Carla: the ties of the shares.
  joinedAt: DateTime.utc(
    2031,
    3,
  ).add(Duration(days: _joinOrder(id))).toIso8601String(),
  active: active,
);

int _joinOrder(String id) => switch (id) {
  annaId => 0,
  brunoId => 1,
  carlaId => 2,
  _ => 3,
};

/// An invented category, shared unless [owner] says whose it is.
CachedCategory categoryOf(
  String id,
  String name, {
  String? parent,
  String kind = 'expense',
  String? owner,
  bool deductible = false,
  bool archived = false,
  int position = 0,
  String? system,
  String? mergedInto,
}) => CachedCategory(
  id: id,
  parentId: parent,
  name: name,
  kind: kind,
  scope: owner == null ? 'shared' : 'personal',
  ownerMemberId: owner,
  deductible730Default: deductible,
  position: position,
  archived: archived,
  systemKey: system,
  mergedIntoId: mergedInto,
);

/// An invented tag, shared unless [owner] says whose it is.
CachedTag tagOf(
  String id,
  String name, {
  String? owner,
  bool archived = false,
}) => CachedTag(
  id: id,
  name: name,
  scope: owner == null ? 'shared' : 'personal',
  ownerMemberId: owner,
  archived: archived,
);

/// A transfer between two own accounts.
CachedTransfer transferOf(
  String id, {
  required String from,
  required String to,
  String? outId,
  String? inId,
  String? fundedId,
  String origin = 'auto',
  int version = 1,
}) => CachedTransfer(
  id: id,
  fromAccountId: from,
  toAccountId: to,
  outTransactionId: outId,
  inTransactionId: inId,
  fundedTransactionId: fundedId,
  origin: origin,
  updatedAt: serverTime(0),
  version: version,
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

List<CachedCategory> someCategories() => [
  categoryOf(foodId, 'Cibo'),
  categoryOf(groceryId, 'Alimentari', parent: foodId),
  categoryOf(salaryId, 'Stipendio', kind: 'income'),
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
  String source = 'bank',
  String? bookingDate,
  String? time,
  String? customName,
  int? originalCents,
  String? originalCurrency,
  String? exchangeRate,
  String? earlyPaymentOn,
  String? earlyPaymentName,
  int version = 1,
}) => CachedTransaction(
  id: id,
  accountId: accountId,
  source: source,
  paidByMemberId: paidBy,
  movementDate: date,
  movementTime: time,
  bookingDate: bookingDate,
  amountCents: cents,
  currency: 'EUR',
  originalAmountCents: originalCents,
  originalCurrency: originalCurrency,
  exchangeRate: exchangeRate,
  earlyPaymentOn: earlyPaymentOn,
  earlyPaymentName: earlyPaymentName,
  description: description,
  counterparty: counterparty,
  customName: customName,
  installmentPlanId: planId,
  deletedAt: deletedAt,
  createdAt: serverTime(minute),
  updatedAt: serverTime(minute),
  version: version,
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
  int position = 1,
  int version = 1,
  String? time,
  String? customName,
}) => CachedLine(
  id: id,
  transactionId: transactionId,
  position: position,
  amountCents: cents,
  kind: kind,
  categoryId: categoryId,
  excludedFromBudget: excluded,
  deductible730: deductible,
  movementDate: date,
  movementTime: time,
  counterparty: counterparty,
  customName: customName,
  paidByMemberId: paidBy,
  transferId: transferId,
  settlementId: settlementId,
  installmentPlanId: planId,
  deletedAt: deletedAt,
  createdAt: serverTime(minute),
  updatedAt: serverTime(minute),
  version: version,
);

CachedShare shareOf(
  String lineId,
  String memberId,
  int cents, {
  String weight = '1',
}) => CachedShare(
  lineId: lineId,
  memberId: memberId,
  weight: weight,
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
  int version = 1,
  String status = 'active',
  String? nextDueDate,
  bool cancelled = false,
}) => CachedPlan(
  id: id,
  accountId: accountId,
  merchant: merchant,
  totalCents: totalCents,
  installmentsCount: count,
  purchaseDate: purchaseDate,
  installmentsBeforeStart: beforeStart,
  categoryId: categoryId,
  status: status,
  nextDueDate: nextDueDate,
  cancelled: cancelled,
  version: version,
);

/// A snapshot of invented finances: Anna is the own member.
FinanceSnapshot snapshotOf({
  List<CachedTransaction> transactions = const [],
  List<CachedLine> lines = const [],
  List<CachedShare> shares = const [],
  List<CachedPlan> plans = const [],
  Map<String, Map<String, String>> planShares = const {},
  List<CachedMember>? members,
  List<CachedAccount>? accounts,
  List<CachedTransfer> transfers = const [],
  List<ShareSet> shareSets = const [],
  Map<String, CachedSettlement> settlements = const {},
  List<CachedAdvance> advances = const [],
  List<CachedRepayment> repayments = const [],
  List<CachedTag> tags = const [],
  Map<String, List<String>> lineTags = const {},
  Map<String, String> lineNotes = const {},
  List<CachedContact> contacts = const [],
  List<CachedDebt> debts = const [],
  List<CachedDebtRepayment> debtRepayments = const [],
  List<CachedPersonSettlement> personSettlements = const [],
  Map<String, String> settlementOfLine = const {},
  List<CachedOffset> offsets = const [],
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
    lineTags: lineTags,
    lineNotes: lineNotes,
    transactions: {for (final row in transactions) row.id: row},
    accounts: {for (final row in accounts ?? ownAccounts()) row.id: row},
    categories: {for (final row in someCategories()) row.id: row},
    tags: {for (final row in tags) row.id: row},
    plans: {for (final row in plans) row.id: row},
    planShares: planShares,
    members: {for (final row in members ?? twoMembers()) row.id: row},
    transfers: {for (final row in transfers) row.id: row},
    settlements: settlements,
    shareSets: shareSets,
    unclassified: 0,
    refreshedAt: DateTime(2031, 12, 6),
    advances: {for (final row in advances) row.lineId: row},
    repayments: repayments,
    contacts: {for (final row in contacts) row.id: row},
    debts: {for (final row in debts) row.transactionId: row},
    debtRepayments: debtRepayments,
    personSettlements: {for (final row in personSettlements) row.id: row},
    settlementOfLine: settlementOfLine,
    offsets: offsets,
  );
}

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
  String householdId = 'household-test';
  String householdStartDate = startDate;
  List<CachedMember> members;
  List<CachedAccount> accounts;
  List<CachedCategory> categories;
  List<CachedTag> tags = [];
  List<CachedPlan> plans = [];
  List<CachedPlanShare> planShares = [];

  /// The default shares: from [startDate], 1 for each member.
  List<CachedShareSet>? shareSets;
  List<CachedShareWeight>? shareWeights;
  final lineTags = <CachedLineTag>[];

  /// The notes, by line.
  final lineNotes = <String, String>{};

  /// Rows by id, deleted ones included: the changes bring them.
  final transactions = <String, CachedTransaction>{};
  final lines = <String, CachedLine>{};
  final shares = <CachedShare>[];
  final transfers = <String, CachedTransfer>{};
  final settlements = <String, CachedSettlement>{};

  /// The manual movements merged into a movement of the bank.
  final merges = <CachedMerge>[];

  /// The own address book, the advances and their refunds.
  final contacts = <CachedContact>[];
  final advances = <CachedAdvance>[];
  final repayments = <CachedRepayment>[];

  /// The own debts to those people, what was given back, and the
  /// settlements with them.
  final debts = <CachedDebt>[];
  final debtRepayments = <CachedDebtRepayment>[];
  final personSettlements = <CachedPersonSettlement>[];
  final personSettlementLines = <CachedPersonSettlementLine>[];
  final offsets = <CachedOffset>[];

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
      time: transaction.movementTime,
      customName: transaction.customName,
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
      householdId: householdId,
      householdStartDate: householdStartDate,
      members: members,
      accounts: accounts,
      categories: categories,
      tags: tags,
      plans: plans,
      planShares: planShares,
      shareSets:
          shareSets ??
          [CachedShareSet(id: 'set-1', validFrom: householdStartDate)],
      shareWeights:
          shareWeights ??
          [
            for (final member in members)
              if (member.active)
                CachedShareWeight(
                  setId: 'set-1',
                  memberId: member.id,
                  weight: '1',
                ),
          ],
      unclassified: unclassified,
      merges: [...merges],
      contacts: [...contacts],
      advances: [...advances],
      repayments: [...repayments],
      debts: [...debts],
      debtRepayments: [...debtRepayments],
      personSettlements: [...personSettlements],
      personSettlementLines: [...personSettlementLines],
      offsets: [...offsets],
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
  Future<List<CachedLineTag>> readLineTags() async {
    _check();
    return [
      for (final tag in lineTags)
        if (lines[tag.lineId]?.deletedAt == null) tag,
    ];
  }

  @override
  Future<List<CachedLineNote>> readLineNotes() async {
    _check();
    return [
      for (final MapEntry(:key, :value) in lineNotes.entries)
        if (lines[key]?.deletedAt == null)
          CachedLineNote(lineId: key, note: value),
    ];
  }

  @override
  Future<List<CachedShare>> readSharesOf(List<String> lineIds) async {
    _check();
    return [
      for (final share in shares)
        if (lineIds.contains(share.lineId)) share,
    ];
  }

  @override
  Future<List<CachedLineTag>> readLineTagsOf(List<String> lineIds) async {
    _check();
    return [
      for (final tag in lineTags)
        if (lineIds.contains(tag.lineId)) tag,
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

  /// What [readOpenSettlements] gives, and the questions asked.
  final openSettlements = <OpenSettlement>[];
  final openQuestions = <Map<String, Object?>>[];

  @override
  Future<List<OpenSettlement>> readOpenSettlements({
    required String otherMemberId,
    required bool outgoing,
    required int cents,
  }) async {
    _check();
    openQuestions.add({
      'other_member_id': otherMemberId,
      'outgoing': outgoing,
      'cents': cents,
    });
    return [...openSettlements];
  }
}

/// [ClassificationRemote] in memory: it changes the rows of [finance] as
/// Supabase would, unless [scripted] answers are waiting.
class FakeClassificationRemote implements ClassificationRemote {
  new(this.finance);

  final FakeFinanceRemote finance;

  /// The `ops` of every call of `classify_lines`.
  final calls = <List<Map<String, Object?>>>[];

  /// The calls of `set_manual_transfer`.
  final transferCalls = <Map<String, Object?>>[];

  /// When set, every call throws it.
  Exception? error;

  /// When set, every call waits for it.
  Completer<void>? gate;

  /// Answers given in place of the work, one list per call.
  final scripted = <List<OpResult>>[];

  /// The answer of the next `set_manual_transfer`, in place of the work.
  OpResult? transferAnswer;

  /// A server time later than every row before it.
  int _minute = 1000;
  String _later() => serverTime(_minute++);

  Future<void> _check() async {
    await gate?.future;
    final error = this.error;
    if (error != null) throw error;
  }

  @override
  Future<List<OpResult>> classifyLines(List<Map<String, Object?>> ops) async {
    calls.add(ops);
    await _check();
    if (scripted.isNotEmpty) return scripted.removeAt(0);
    return [for (final op in ops) _classify(op)];
  }

  OpResult _classify(Map<String, Object?> op) {
    final id = op['line_id']! as String;
    final line = finance.lines[id];
    if (line == null || line.deletedAt != null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (line.version != op['version']) {
      return OpResult(status: 'conflict', version: line.version);
    }
    final categoryId = op['category_id'] as String?;
    final category = finance.categories
        .where((category) => category.id == categoryId)
        .firstOrNull;
    final shares = op['shares']! as Map<String, Object?>;
    final weights = switch (shares['mode']) {
      'payer_only' => {line.paidByMemberId: '1'},
      'household_default' => {
        for (final member in finance.members)
          if (member.active) member.id: '1',
      },
      _ => {
        for (final item
            in (shares['weights']! as List<Object?>)
                .cast<Map<String, Object?>>())
          item['member_id']! as String: '${item['weight']}',
      },
    };
    final cents = splitCents(line.amountCents, {
      for (final MapEntry(:key, :value) in weights.entries)
        key: (weight: value, joinedAt: DateTime.utc(2031)),
    }, payer: line.paidByMemberId);
    final version = line.version + 1;
    finance.lines[id] = line.copyWith(
      kind: Value(op['kind']! as String),
      categoryId: Value(categoryId),
      deductible730:
          op['deductible_730'] as bool? ??
          category?.deductible730Default ??
          false,
      excludedFromBudget: op['excluded_from_budget']! as bool,
      version: version,
      updatedAt: _later(),
    );
    finance.shares
      ..removeWhere((share) => share.lineId == id)
      ..addAll([
        for (final MapEntry(:key, :value) in cents.entries)
          shareOf(id, key, value, weight: weights[key]!),
      ]);
    finance.lineTags
      ..removeWhere((tag) => tag.lineId == id)
      ..addAll([
        for (final tag in (op['tag_ids']! as List<Object?>).cast<String>())
          CachedLineTag(lineId: id, tagId: tag),
      ]);
    return OpResult(status: 'ok', version: version);
  }

  /// The charges of each `convert_paypal_charges`, and its answer (all
  /// converted by default).
  final conversionCalls = <List<Map<String, Object?>>>[];
  PaypalConversion? conversionAnswer;

  @override
  Future<PaypalConversion> convertPaypalCharges(
    List<Map<String, Object?>> charges,
  ) async {
    conversionCalls.add(charges);
    await _check();
    return conversionAnswer ?? PaypalConversion(converted: charges.length);
  }

  @override
  Future<OpResult> setManualTransfer({
    required String lineId,
    required int version,
    required String otherAccountId,
    String? otherTransactionId,
    String? fundedTransactionId,
  }) async {
    transferCalls.add({
      'line_id': lineId,
      'version': version,
      'other_account_id': otherAccountId,
      'other_transaction_id': otherTransactionId,
      'funded_transaction_id': fundedTransactionId,
    });
    await _check();
    if (transferAnswer case final answer?) return answer;
    final line = finance.lines[lineId]!;
    final transaction = finance.transactions[line.transactionId]!;
    final id = 'transfer-${transferCalls.length}';
    final out = line.amountCents < 0;
    finance.transfers[id] = transferOf(
      id,
      from: out ? transaction.accountId! : otherAccountId,
      to: out ? otherAccountId : transaction.accountId!,
      outId: out ? transaction.id : otherTransactionId,
      inId: out ? otherTransactionId : transaction.id,
      fundedId: fundedTransactionId,
      origin: 'manual',
    );
    finance.lines[lineId] = line.copyWith(
      kind: const Value('transfer'),
      transferId: Value(id),
      categoryId: const Value(null),
      version: line.version + 1,
      updatedAt: _later(),
    );
    return OpResult(status: 'ok', version: line.version + 1);
  }

  /// The calls of `set_manual_settlement`, and the answer to give in
  /// place of the work.
  final settlementCalls = <Map<String, Object?>>[];
  OpResult? settlementAnswer;

  @override
  Future<OpResult> setManualSettlement({
    required String lineId,
    required int version,
    required String otherMemberId,
    String? settlementId,
  }) async {
    settlementCalls.add({
      'line_id': lineId,
      'version': version,
      'other_member_id': otherMemberId,
      'settlement_id': settlementId,
    });
    await _check();
    if (settlementAnswer case final answer?) return answer;
    final line = finance.lines[lineId]!;
    final id = settlementId ?? 'settlement-${settlementCalls.length}';
    finance.settlements[id] = CachedSettlement(
      id: id,
      origin: settlementId == null ? 'bank_transfer' : 'manual',
      updatedAt: _later(),
      version: 1,
    );
    finance.lines[lineId] = line.copyWith(
      kind: const Value('settlement'),
      settlementId: Value(id),
      categoryId: const Value(null),
      version: line.version + 1,
      updatedAt: _later(),
    );
    return OpResult(status: 'ok', version: line.version + 1);
  }

  @override
  Future<OpResult> cancelSettlement({
    required String settlementId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('cancel_settlement', {
      'settlement_id': settlementId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final settlement = finance.settlements[settlementId];
    if (settlement == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (settlement.version != version) {
      return OpResult(status: 'conflict', version: settlement.version);
    }
    finance.settlements[settlementId] = settlement.copyWith(
      deletedAt: Value(_later()),
      version: settlement.version + 1,
      updatedAt: _later(),
    );
    for (final line in [...finance.lines.values]) {
      if (line.settlementId != settlementId) continue;
      finance.lines[line.id] = line.copyWith(
        kind: const Value(null),
        settlementId: const Value(null),
        categoryId: const Value(null),
        version: line.version + 1,
        updatedAt: _later(),
      );
      _reshare(line.id, line.amountCents, {line.paidByMemberId: '1'});
    }
    return OpResult(status: 'ok', version: settlement.version + 1);
  }

  /// The direct actions called (A55-3), by name, with their arguments.
  final directCalls = <(String, Map<String, Object?>)>[];

  /// Answers given in place of the work, by name of the direct action, one
  /// per call.
  final directAnswers = <String, List<Object>>{};

  Future<T?> _direct<T>(String name, Map<String, Object?> args) async {
    directCalls.add((name, args));
    await _check();
    final answers = directAnswers[name];
    if (answers != null && answers.isNotEmpty) return answers.removeAt(0) as T;
    return null;
  }

  /// The shares of [lineId] from [weights], on [cents].
  void _reshare(String lineId, int cents, Map<String, String> weights) {
    final line = finance.lines[lineId]!;
    final split = splitCents(cents, {
      for (final MapEntry(:key, :value) in weights.entries)
        key: (weight: value, joinedAt: DateTime.utc(2031)),
    }, payer: line.paidByMemberId);
    finance.shares
      ..removeWhere((share) => share.lineId == lineId)
      ..addAll([
        for (final MapEntry(:key, :value) in split.entries)
          shareOf(lineId, key, value, weight: weights[key]!),
      ]);
  }

  Map<String, String> _weightsOf(String lineId) => {
    for (final share in finance.shares)
      if (share.lineId == lineId) share.memberId: share.weight,
  };

  /// The line of [transactionId] with the lowest position, not deleted.
  CachedLine? _first(String transactionId) =>
      (finance.lines.values
              .where(
                (line) =>
                    line.transactionId == transactionId &&
                    line.deletedAt == null,
              )
              .toList()
            ..sort((a, b) => a.position.compareTo(b.position)))
          .firstOrNull;

  void _setAmount(String lineId, int cents) {
    final line = finance.lines[lineId]!;
    finance.lines[lineId] = line.copyWith(
      amountCents: cents,
      version: line.version + 1,
      updatedAt: _later(),
    );
    _reshare(lineId, cents, _weightsOf(lineId));
  }

  @override
  Future<OpResult> splitLine({
    required String lineId,
    required List<LinePart> parts,
  }) async {
    final scripted = await _direct<OpResult>('split_line', {
      'line_id': lineId,
      'parts': [for (final part in parts) (part.id, part.cents)],
    });
    if (scripted != null) return scripted;
    final line = finance.lines[lineId];
    if (line == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (parts.every((part) => finance.lines.containsKey(part.id))) {
      return const OpResult(status: 'ok');
    }
    final sum = parts.fold(0, (total, part) => total + part.cents);
    if (parts.any((part) => part.cents.sign != line.amountCents.sign) ||
        sum.abs() >= line.amountCents.abs()) {
      return const OpResult(status: 'error', error: 'invalid_parts');
    }
    final weights = _weightsOf(lineId);
    var position = finance.lines.values
        .where((other) => other.transactionId == line.transactionId)
        .fold(0, (top, other) => other.position > top ? other.position : top);
    for (final part in parts) {
      finance.lines[part.id] = line.copyWith(
        id: part.id,
        position: ++position,
        amountCents: part.cents,
        version: 1,
        createdAt: _later(),
        updatedAt: _later(),
      );
      _reshare(part.id, part.cents, weights);
    }
    _setAmount(lineId, line.amountCents - sum);
    return const OpResult(status: 'ok');
  }

  @override
  Future<OpResult> setLineAmount({
    required String lineId,
    required int version,
    required int amountCents,
  }) async {
    final scripted = await _direct<OpResult>('set_line_amount', {
      'line_id': lineId,
      'version': version,
      'amount_cents': amountCents,
    });
    if (scripted != null) return scripted;
    final line = finance.lines[lineId];
    if (line == null || line.deletedAt != null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    final first = _first(line.transactionId)!;
    if (first.id == lineId) {
      return const OpResult(status: 'error', error: 'first_line');
    }
    if (line.amountCents == amountCents) {
      return OpResult(status: 'unchanged', version: line.version);
    }
    if (line.version != version) {
      return OpResult(status: 'conflict', version: line.version);
    }
    final rest = first.amountCents + line.amountCents - amountCents;
    if (amountCents == 0 ||
        amountCents.sign != line.amountCents.sign ||
        rest == 0 ||
        rest.sign != first.amountCents.sign) {
      return const OpResult(status: 'error', error: 'invalid_amount');
    }
    _setAmount(lineId, amountCents);
    _setAmount(first.id, rest);
    return OpResult(status: 'ok', version: finance.lines[lineId]!.version);
  }

  @override
  Future<OpResult> deleteLine({
    required String lineId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('delete_line', {
      'line_id': lineId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final line = finance.lines[lineId];
    if (line == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (line.deletedAt != null) {
      return OpResult(status: 'unchanged', version: line.version);
    }
    final first = _first(line.transactionId)!;
    if (first.id == lineId) {
      return const OpResult(status: 'error', error: 'first_line');
    }
    if (line.version != version) {
      return OpResult(status: 'conflict', version: line.version);
    }
    finance.lines[lineId] = line.copyWith(
      deletedAt: Value(_later()),
      version: line.version + 1,
      updatedAt: _later(),
    );
    _setAmount(first.id, first.amountCents + line.amountCents);
    return OpResult(status: 'ok', version: line.version + 1);
  }

  @override
  Future<OpResult> setMovementDate({
    required String transactionId,
    required int version,
    required String date,
  }) async {
    final scripted = await _direct<OpResult>('set_movement_date', {
      'transaction_id': transactionId,
      'version': version,
      'date': date,
    });
    if (scripted != null) return scripted;
    final transaction = finance.transactions[transactionId]!;
    if (transaction.version != version) {
      return const OpResult(status: 'conflict');
    }
    final starts = {
      for (final member in finance.members) member.id: member.startDate,
    };
    if (date.compareTo(starts[transaction.paidByMemberId]!) < 0) {
      return const OpResult(
        status: 'error',
        error: 'movement_before_start_date',
      );
    }
    final lineIds = [
      for (final line in finance.lines.values)
        if (line.transactionId == transactionId && line.deletedAt == null)
          line.id,
    ];
    if (finance.shares.any(
      (share) =>
          lineIds.contains(share.lineId) &&
          date.compareTo(starts[share.memberId]!) < 0,
    )) {
      return const OpResult(status: 'error', error: 'member_not_eligible');
    }
    finance.transactions[transactionId] = transaction.copyWith(
      movementDate: date,
      version: transaction.version + 1,
      updatedAt: _later(),
    );
    for (final id in lineIds) {
      final line = finance.lines[id]!;
      finance.lines[id] = line.copyWith(
        movementDate: date,
        version: line.version + 1,
        updatedAt: _later(),
      );
    }
    return OpResult(status: 'ok', version: transaction.version + 1);
  }

  @override
  Future<OpResult> setCustomName({
    required String transactionId,
    required int version,
    required String? name,
  }) => _rewrite(
    'set_custom_name',
    {'transaction_id': transactionId, 'version': version, 'name': name},
    (row) => row.copyWith(customName: Value(name)),
    (line) => line.copyWith(customName: Value(name)),
  );

  @override
  Future<OpResult> setMovementTime({
    required String transactionId,
    required int version,
    required String? time,
  }) => _rewrite(
    'set_movement_time',
    {'transaction_id': transactionId, 'version': version, 'time': time},
    (row) => row.copyWith(movementTime: Value(time)),
    (line) => line.copyWith(movementTime: Value(time)),
  );

  /// An update of a transaction at its version, copied on its lines.
  Future<OpResult> _rewrite(
    String name,
    Map<String, Object?> args,
    CachedTransaction Function(CachedTransaction row) change,
    CachedLine Function(CachedLine line) changeLine,
  ) async {
    final scripted = await _direct<OpResult>(name, args);
    if (scripted != null) return scripted;
    final id = args['transaction_id']! as String;
    final row = finance.transactions[id]!;
    if (row.version != args['version']) {
      return const OpResult(status: 'conflict');
    }
    finance.transactions[id] = change(row)
        .copyWith(version: row.version + 1, updatedAt: _later());
    for (final line in finance.lines.values.toList()) {
      if (line.transactionId != id || line.deletedAt != null) continue;
      finance.lines[line.id] = changeLine(line)
          .copyWith(version: line.version + 1, updatedAt: _later());
    }
    return OpResult(status: 'ok', version: row.version + 1);
  }

  @override
  Future<void> setLineNote(String lineId, String? note) async {
    await _direct<Object>('set_line_note', {'line_id': lineId, 'note': note});
    if (note == null) {
      finance.lineNotes.remove(lineId);
    } else {
      finance.lineNotes[lineId] = note;
    }
  }

  /// The arguments of every call of `save_manual_movement`.
  final movementCalls = <Map<String, Object?>>[];

  /// The answers of the next calls of `save_manual_movement`, in place of
  /// the work.
  final movementAnswers = <OpResult>[];

  @override
  Future<OpResult> saveManualMovement(Map<String, Object?> movement) async {
    movementCalls.add(movement);
    await _check();
    if (movementAnswers.isNotEmpty) return movementAnswers.removeAt(0);
    final id = movement['id']! as String;
    if (finance.transactions.containsKey(id)) {
      return const OpResult(status: 'unchanged', version: 1);
    }
    final kind = movement['kind']! as String;
    final cents = movement['amount_cents']! as int;
    if (kind == 'transfer') {
      // Only the side of the account From, enough for the tests.
      finance.addMovement(
        transactionOf(
          id,
          cents: -cents,
          date: movement['movement_date']! as String,
          accountId: movement['account_id'] as String?,
          time: movement['movement_time'] as String?,
          source: 'manual',
          minute: 50,
        ),
        kind: 'transfer',
      );
      return const OpResult(status: 'ok', version: 1);
    }
    finance.addMovement(
      transactionOf(
        id,
        cents: kind == 'expense' ? -cents : cents,
        date: movement['movement_date']! as String,
        accountId: movement['account_id'] as String?,
        paidBy: movement['paid_by_member_id'] as String? ?? annaId,
        counterparty: movement['counterparty'] as String?,
        time: movement['movement_time'] as String?,
        source: 'manual',
        minute: 50,
      ),
      kind: kind,
      categoryId: movement['category_id'] as String?,
    );
    if (movement['creditor_contact_id'] case final String creditor) {
      finance.debts.add(
        CachedDebt(
          id: 'debt-$id',
          transactionId: id,
          contactId: creditor,
          version: 1,
        ),
      );
    }
    return const OpResult(status: 'ok', version: 1);
  }

  @override
  Future<OpResult> deleteManualMovement({
    required String transactionId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('delete_manual_movement', {
      'transaction_id': transactionId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final transaction = finance.transactions[transactionId];
    if (transaction == null || transaction.source != 'manual') {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (transaction.version != version) {
      return OpResult(status: 'conflict', version: transaction.version);
    }
    finance.transactions[transactionId] = transaction.copyWith(
      deletedAt: Value(_later()),
      version: transaction.version + 1,
      updatedAt: _later(),
    );
    for (final line in [...finance.lines.values]) {
      if (line.transactionId != transactionId) continue;
      finance.lines[line.id] = line.copyWith(
        deletedAt: Value(_later()),
        version: line.version + 1,
        updatedAt: _later(),
      );
    }
    finance.debts.removeWhere((debt) => debt.transactionId == transactionId);
    finance.debtRepayments.removeWhere(
      (one) => finance.lines[one.lineId]?.transactionId == transactionId,
    );
    return OpResult(status: 'ok', version: transaction.version + 1);
  }

  @override
  Future<OpResult> moveManualToCash({
    required String transactionId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('move_manual_to_cash', {
      'transaction_id': transactionId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final transaction = finance.transactions[transactionId];
    if (transaction == null ||
        transaction.source != 'manual' ||
        transaction.deletedAt != null ||
        transaction.paidByMemberId != finance.memberId) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (transaction.version != version) {
      return OpResult(status: 'conflict', version: transaction.version);
    }
    final cash = finance.accounts
        .where((account) => account.kind == 'cash' && !account.archived)
        .firstOrNull;
    if (cash == null) {
      return const OpResult(status: 'error', error: 'account_not_allowed');
    }
    finance.transactions[transactionId] = transaction.copyWith(
      accountId: Value(cash.id),
      version: transaction.version + 1,
      updatedAt: _later(),
    );
    return OpResult(status: 'ok', version: transaction.version + 1);
  }

  @override
  Future<OpResult> clearManualAccount({
    required String transactionId,
    required int version,
    required String payerId,
  }) async {
    final scripted = await _direct<OpResult>('clear_manual_account', {
      'transaction_id': transactionId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final transaction = finance.transactions[transactionId];
    if (transaction == null || transaction.version != version) {
      return const OpResult(status: 'conflict');
    }
    finance.transactions[transactionId] = transaction.copyWith(
      accountId: const Value(null),
      version: transaction.version + 1,
      updatedAt: _later(),
    );
    return OpResult(status: 'ok', version: transaction.version + 1);
  }

  @override
  Future<OpResult> separateManualMovement({
    required String transactionId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('separate_manual_movement', {
      'transaction_id': transactionId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final bank = finance.transactions[transactionId];
    final merge = finance.merges
        .where((merge) => merge.bankTransactionId == transactionId)
        .firstOrNull;
    if (bank == null || merge == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (bank.version != version) {
      return OpResult(status: 'conflict', version: bank.version);
    }
    finance.merges.remove(merge);
    final manual = finance.transactions[merge.manualTransactionId];
    if (manual != null) {
      finance.transactions[manual.id] = manual.copyWith(
        deletedAt: const Value(null),
        version: manual.version + 1,
        updatedAt: _later(),
      );
    }
    for (final line in [...finance.lines.values]) {
      if (line.transactionId == manual?.id) {
        finance.lines[line.id] = line.copyWith(
          deletedAt: const Value(null),
          version: line.version + 1,
          updatedAt: _later(),
        );
      }
      if (line.transactionId == transactionId) {
        finance.lines[line.id] = line.copyWith(
          kind: const Value(null),
          categoryId: const Value(null),
          version: line.version + 1,
          updatedAt: _later(),
        );
        _reshare(line.id, line.amountCents, {bank.paidByMemberId: '1'});
      }
    }
    finance.transactions[transactionId] = bank.copyWith(
      version: bank.version + 1,
      updatedAt: _later(),
    );
    return OpResult(status: 'ok', version: bank.version + 1);
  }

  @override
  Future<OpResult> cancelTransfer({
    required String transferId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('cancel_transfer', {
      'transfer_id': transferId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final transfer = finance.transfers[transferId];
    if (transfer == null) {
      return const OpResult(status: 'error', error: 'not_found');
    }
    if (transfer.deletedAt != null) {
      return OpResult(status: 'unchanged', version: transfer.version);
    }
    if (transfer.version != version) {
      return OpResult(status: 'conflict', version: transfer.version);
    }
    finance.transfers[transferId] = transfer.copyWith(
      deletedAt: Value(_later()),
      version: transfer.version + 1,
      updatedAt: _later(),
    );
    for (final line in [...finance.lines.values]) {
      if (line.transferId != transferId) continue;
      finance.lines[line.id] = line.copyWith(
        kind: const Value(null),
        transferId: const Value(null),
        categoryId: const Value(null),
        version: line.version + 1,
        updatedAt: _later(),
      );
      _reshare(line.id, line.amountCents, {line.paidByMemberId: '1'});
    }
    return OpResult(status: 'ok', version: transfer.version + 1);
  }

  /// The plan [planId] cancelled or not, with the check of the version.
  OpResult _setCancelled(String planId, int version, {required bool value}) {
    final index = finance.plans.indexWhere((plan) => plan.id == planId);
    if (index < 0) return const OpResult(status: 'error', error: 'not_found');
    final plan = finance.plans[index];
    if (plan.version != version) {
      return OpResult(status: 'conflict', version: plan.version);
    }
    finance.plans[index] = plan.copyWith(
      cancelled: value,
      version: version + 1,
    );
    return OpResult(status: 'ok', version: version + 1);
  }

  @override
  Future<OpResult> cancelPlan({
    required String planId,
    required int version,
  }) async =>
      await _direct<OpResult>('cancel_plan', {
        'plan_id': planId,
        'version': version,
      }) ??
      _setCancelled(planId, version, value: true);

  @override
  Future<PlanResult> restorePlan({
    required String planId,
    required int version,
  }) async =>
      await _direct<PlanResult>('restore_plan', {
        'plan_id': planId,
        'version': version,
      }) ??
      PlanResult(result: _setCancelled(planId, version, value: false));

  @override
  Future<PlanResult> classifyPlan({
    required String planId,
    required int version,
    required String categoryId,
    required Map<String, Object?> shares,
    bool includeClassified = false,
  }) async {
    final scripted = await _direct<PlanResult>('classify_plan', {
      'plan_id': planId,
      'version': version,
      'category_id': categoryId,
      'shares': shares,
      'include_classified': includeClassified,
    });
    if (scripted != null) return scripted;
    final index = finance.plans.indexWhere((plan) => plan.id == planId);
    if (index < 0) {
      return const PlanResult(
        result: OpResult(status: 'error', error: 'not_found'),
      );
    }
    final plan = finance.plans[index];
    if (plan.version != version) {
      return PlanResult(
        result: OpResult(status: 'conflict', version: plan.version),
      );
    }
    final weights = switch (shares['mode']) {
      'payer_only' => {annaId: '1'},
      'household_default' => {
        for (final member in finance.members)
          if (member.active) member.id: '1',
      },
      _ => {
        for (final item
            in (shares['weights']! as List<Object?>)
                .cast<Map<String, Object?>>())
          item['member_id']! as String: '${item['weight']}',
      },
    };
    finance.plans[index] = plan.copyWith(
      categoryId: Value(categoryId),
      version: plan.version + 1,
    );
    finance.planShares
      ..removeWhere((share) => share.planId == planId)
      ..addAll([
        for (final MapEntry(:key, :value) in weights.entries)
          CachedPlanShare(planId: planId, memberId: key, weight: value),
      ]);
    var classified = 0;
    for (final line in [...finance.lines.values]) {
      if (line.installmentPlanId != planId ||
          line.deletedAt != null ||
          (line.kind != null && !includeClassified) ||
          line.transferId != null ||
          line.settlementId != null) {
        continue;
      }
      finance.lines[line.id] = line.copyWith(
        kind: const Value('expense'),
        categoryId: Value(categoryId),
        version: line.version + 1,
        updatedAt: _later(),
      );
      _reshare(line.id, line.amountCents, weights);
      classified++;
    }
    return PlanResult(
      result: OpResult(status: 'ok', version: plan.version + 1),
      classified: classified,
    );
  }

  @override
  Future<OpResult> setFundingAccount({
    required String accountId,
    String? fundingAccountId,
  }) async {
    final scripted = await _direct<OpResult>('set_funding_account', {
      'account_id': accountId,
      'funding_account_id': fundingAccountId,
    });
    if (scripted != null) return scripted;
    finance.accounts = [
      for (final account in finance.accounts)
        if (account.id == accountId)
          account.copyWith(fundingAccountId: Value(fundingAccountId))
        else
          account,
    ];
    return const OpResult(status: 'ok');
  }

  /// The line [id] with its new values, one version up.
  void _change(String id, {String? kind, String? categoryId, int? cents}) {
    final line = finance.lines[id]!;
    finance.lines[id] = line.copyWith(
      kind: Value(kind),
      categoryId: Value(categoryId),
      amountCents: cents,
      version: line.version + 1,
      updatedAt: _later(),
    );
  }

  /// [cents] of the line [id] on the new line [newId].
  void _splitOff(String id, String newId, int cents) {
    final line = finance.lines[id]!;
    finance.lines[newId] = line.copyWith(
      id: newId,
      position: line.position + 1,
      amountCents: cents,
      updatedAt: _later(),
    );
    _reshare(newId, cents, _weightsOf(id));
    _setAmount(id, line.amountCents - cents);
  }

  @override
  Future<OpResult> saveAdvance(Map<String, Object?> advance) async {
    final scripted = await _direct<OpResult>('save_advance', advance);
    if (scripted != null) return scripted;
    final lineId = advance['line_id']! as String;
    final newId = advance['advance_line_id'] as String?;
    final expected = advance['expected_cents']! as int;
    if (finance.lines[lineId]!.version != advance['version']) {
      return const OpResult(status: 'conflict');
    }
    if (newId != null) _splitOff(lineId, newId, -expected);
    final target = newId ?? lineId;
    final categoryId = advance['category_id'] as String?;
    final before = finance.lines[target]!;
    _change(target, kind: 'advance', categoryId: categoryId);
    finance.lines[target] = finance.lines[target]!.copyWith(
      deductible730:
          advance['deductible_730'] as bool? ??
          (before.categoryId == categoryId ? before.deductible730 : null) ??
          finance.categories
              .where((one) => one.id == categoryId)
              .firstOrNull
              ?.deductible730Default ??
          false,
    );
    final shares = advance['shares']! as Map<String, Object?>;
    _reshare(target, -expected, switch (shares['mode']) {
      'payer_only' => {finance.lines[target]!.paidByMemberId: '1'},
      'household_default' => {
        for (final member in finance.members)
          if (member.active) member.id: '1',
      },
      _ => {
        for (final item
            in (shares['weights']! as List<Object?>)
                .cast<Map<String, Object?>>())
          item['member_id']! as String: '${item['weight']}',
      },
    });
    final contactId = advance['contact_id']! as String;
    final old = finance.advances
        .where((one) => one.lineId == target)
        .firstOrNull;
    finance.advances
      ..remove(old)
      ..add(
        CachedAdvance(
          id: old?.id ?? 'advance-$target',
          lineId: target,
          contactId: contactId,
          contactName:
              finance.contacts
                  .where((contact) => contact.id == contactId)
                  .firstOrNull
                  ?.name ??
              old!.contactName,
          expectedCents: expected,
          writtenOff: false,
          version: 1,
        ),
      );
    return OpResult(status: 'ok', version: finance.lines[target]!.version);
  }

  @override
  Future<OpResult> clearAdvance({
    required String lineId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('clear_advance', {
      'line_id': lineId,
      'version': version,
    });
    if (scripted != null) return scripted;
    finance.advances.removeWhere((advance) => advance.lineId == lineId);
    final category = finance.lines[lineId]!.categoryId;
    _change(
      lineId,
      kind: category == null ? null : 'expense',
      categoryId: category,
    );
    return OpResult(status: 'ok', version: version + 1);
  }

  @override
  Future<OpResult> linkRefund({
    required String lineId,
    required int version,
    required String advanceId,
    required int amountCents,
    String? refundLineId,
    Map<String, Object?>? rest,
  }) async {
    final scripted = await _direct<OpResult>('link_refund', {
      'line_id': lineId,
      'version': version,
      'advance_id': advanceId,
      'amount_cents': amountCents,
      'refund_line_id': refundLineId,
      'rest': rest,
    });
    if (scripted != null) return scripted;
    if (refundLineId != null) {
      _splitOff(lineId, refundLineId, amountCents);
      if (rest != null) {
        _change(
          lineId,
          kind: 'income',
          categoryId: rest['category_id']! as String,
        );
      }
    }
    final target = refundLineId ?? lineId;
    _change(target, kind: 'refund');
    final advance = finance.advances.firstWhere((one) => one.id == advanceId);
    _reshare(target, amountCents, _weightsOf(advance.lineId));
    finance.repayments.add(
      CachedRepayment(
        advanceId: advanceId,
        lineId: target,
        amountCents: amountCents,
      ),
    );
    return OpResult(status: 'ok', version: finance.lines[target]!.version);
  }

  @override
  Future<OpResult> cancelRefund({
    required String lineId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('cancel_refund', {
      'line_id': lineId,
      'version': version,
    });
    if (scripted != null) return scripted;
    finance.repayments.removeWhere((refund) => refund.lineId == lineId);
    _change(lineId);
    final line = finance.lines[lineId]!;
    _reshare(lineId, line.amountCents, {line.paidByMemberId: '1'});
    return OpResult(status: 'ok', version: line.version);
  }

  @override
  Future<OpResult> saveCashRefund({
    required String id,
    required String advanceId,
    required int amountCents,
    required String date,
  }) async {
    final scripted = await _direct<OpResult>('save_cash_refund', {
      'id': id,
      'advance_id': advanceId,
      'amount_cents': amountCents,
      'movement_date': date,
    });
    if (scripted != null) return scripted;
    final advance = finance.advances.firstWhere((one) => one.id == advanceId);
    finance.addMovement(
      transactionOf(
        id,
        cents: amountCents,
        date: date,
        counterparty: advance.contactName,
      ),
      kind: 'refund',
    );
    _reshare('line-$id', amountCents, _weightsOf(advance.lineId));
    finance.repayments.add(
      CachedRepayment(
        advanceId: advanceId,
        lineId: 'line-$id',
        amountCents: amountCents,
      ),
    );
    return const OpResult(status: 'ok', version: 1);
  }

  @override
  Future<OpResult> writeOffAdvance({
    required String advanceId,
    required int version,
    required String categoryId,
    required String expenseLineId,
  }) async {
    final scripted = await _direct<OpResult>('write_off_advance', {
      'advance_id': advanceId,
      'version': version,
      'category_id': categoryId,
      'expense_line_id': expenseLineId,
    });
    if (scripted != null) return scripted;
    final index = finance.advances.indexWhere((one) => one.id == advanceId);
    final advance = finance.advances[index];
    if (advance.version != version) return const OpResult(status: 'conflict');
    final back = finance.repayments
        .where((refund) => refund.advanceId == advanceId)
        .fold(0, (sum, refund) => sum + refund.amountCents);
    if (back == 0) {
      finance.advances[index] = advance.copyWith(writtenOff: true);
      _change(advance.lineId, kind: 'expense', categoryId: categoryId);
    } else {
      _splitOff(advance.lineId, expenseLineId, back - advance.expectedCents);
      _change(expenseLineId, kind: 'expense', categoryId: categoryId);
      finance.advances[index] = advance.copyWith(expectedCents: back);
    }
    return OpResult(status: 'ok', version: version + 1);
  }

  /// The debt [id] has a version more, and another person with [contactId].
  void _touchDebt(String id, {String? contactId}) {
    final index = finance.debts.indexWhere((one) => one.id == id);
    final debt = finance.debts[index];
    finance.debts[index] = debt.copyWith(
      contactId: contactId,
      version: debt.version + 1,
    );
  }

  @override
  Future<OpResult> setDebtContact({
    required String debtId,
    required int version,
    required String contactId,
  }) async {
    final scripted = await _direct<OpResult>('set_debt_contact', {
      'debt_id': debtId,
      'version': version,
      'contact_id': contactId,
    });
    if (scripted != null) return scripted;
    _touchDebt(debtId, contactId: contactId);
    return OpResult(status: 'ok', version: version + 1);
  }

  @override
  Future<OpResult> waiveDebt({
    required String debtId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('waive_debt', {
      'debt_id': debtId,
      'version': version,
    });
    if (scripted != null) return scripted;
    // Nothing given back, enough for the tests: the expense goes away.
    final debt = finance.debts.firstWhere((one) => one.id == debtId);
    finance.debts.remove(debt);
    finance.transactions[debt.transactionId] = finance
        .transactions[debt.transactionId]!
        .copyWith(deletedAt: Value(_later()), updatedAt: _later());
    for (final line in [...finance.lines.values]) {
      if (line.transactionId != debt.transactionId) continue;
      finance.lines[line.id] = line.copyWith(
        deletedAt: Value(_later()),
        updatedAt: _later(),
      );
    }
    return OpResult(status: 'ok', version: version + 1);
  }

  @override
  Future<OpResult> linkRepayment({
    required String lineId,
    required int version,
    required String debtId,
    required int amountCents,
    String? repaymentLineId,
    Map<String, Object?>? rest,
  }) async {
    final scripted = await _direct<OpResult>('link_repayment', {
      'line_id': lineId,
      'version': version,
      'debt_id': debtId,
      'amount_cents': amountCents,
      'repayment_line_id': repaymentLineId,
      'rest': rest,
    });
    if (scripted != null) return scripted;
    if (repaymentLineId != null) {
      _splitOff(lineId, repaymentLineId, -amountCents);
      if (rest != null) {
        _change(
          lineId,
          kind: 'expense',
          categoryId: rest['category_id']! as String,
        );
      }
    }
    final target = repaymentLineId ?? lineId;
    _change(target, kind: 'repayment');
    finance.debtRepayments.add(
      CachedDebtRepayment(
        debtId: debtId,
        lineId: target,
        amountCents: amountCents,
      ),
    );
    _touchDebt(debtId);
    return OpResult(status: 'ok', version: finance.lines[target]!.version);
  }

  @override
  Future<OpResult> cancelRepayment({
    required String lineId,
    required int version,
  }) async {
    final scripted = await _direct<OpResult>('cancel_repayment', {
      'line_id': lineId,
      'version': version,
    });
    if (scripted != null) return scripted;
    final repayment = finance.debtRepayments.firstWhere(
      (one) => one.lineId == lineId,
    );
    finance.debtRepayments.remove(repayment);
    _touchDebt(repayment.debtId);
    _change(lineId);
    return OpResult(status: 'ok', version: finance.lines[lineId]!.version);
  }

  @override
  Future<OpResult> saveCashRepayment({
    required String id,
    required String debtId,
    required int amountCents,
    required String date,
  }) async {
    final scripted = await _direct<OpResult>('save_cash_repayment', {
      'id': id,
      'debt_id': debtId,
      'amount_cents': amountCents,
      'movement_date': date,
    });
    if (scripted != null) return scripted;
    finance.addMovement(
      transactionOf(id, cents: -amountCents, date: date, source: 'manual'),
      kind: 'repayment',
    );
    finance.debtRepayments.add(
      CachedDebtRepayment(
        debtId: debtId,
        lineId: 'line-$id',
        amountCents: amountCents,
      ),
    );
    _touchDebt(debtId);
    return const OpResult(status: 'ok', version: 1);
  }

  @override
  Future<OpResult> settlePerson(Map<String, Object?> settlement) async =>
      await _direct<OpResult>('settle_person', settlement) ??
      const OpResult(status: 'ok', version: 1);

  @override
  Future<OpResult> cancelPersonSettlement(String settlementId) async =>
      await _direct<OpResult>('cancel_person_settlement', {
        'settlement_id': settlementId,
      }) ??
      const OpResult(status: 'ok', version: 1);

  @override
  Future<void> moveDebts({required String from, required String to}) async {
    await _direct<Object>('move_debts', {'from': from, 'to': to});
    for (final debt in [...finance.debts]) {
      if (debt.contactId == from) _touchDebt(debt.id, contactId: to);
    }
  }

  @override
  Future<void> updateContact(String id, {String? name, bool? archived}) async {
    await _direct<Object>('update_contact', {
      'id': id,
      'name': ?name,
      'archived': ?archived,
    });
    final index = finance.contacts.indexWhere((one) => one.id == id);
    finance.contacts[index] = finance.contacts[index].copyWith(
      name: name,
      archived: archived,
    );
  }

  @override
  Future<void> moveAdvances({required String from, required String to}) async {
    await _direct<Object>('move_advances', {'from': from, 'to': to});
    final name = finance.contacts.firstWhere((one) => one.id == to).name;
    for (final (index, advance) in finance.advances.indexed.toList()) {
      if (advance.contactId != from) continue;
      finance.advances[index] = advance.copyWith(
        contactId: to,
        contactName: name,
      );
    }
  }

  @override
  Future<void> insertContact({
    required String id,
    required String householdId,
    required String ownerMemberId,
    required String name,
  }) async {
    await _direct<Object>('insert_contact', {
      'id': id,
      'household_id': householdId,
      'owner_member_id': ownerMemberId,
      'name': name,
    });
    finance.contacts.add(CachedContact(id: id, name: name, archived: false));
  }

  bool _taken(String name, bool Function(String other) same) =>
      same(name.trim().toLowerCase());

  @override
  Future<void> insertCategory({
    required String id,
    required String householdId,
    required String name,
    required String kind,
    required String scope,
    String? parentId,
    String? ownerMemberId,
  }) async {
    await _check();
    if (scope == 'shared' &&
        _taken(
          name,
          (lower) => finance.categories.any(
            (category) =>
                category.scope == 'shared' &&
                category.parentId == parentId &&
                category.kind == kind &&
                category.name.toLowerCase() == lower,
          ),
        )) {
      throw const DuplicateNameException();
    }
    finance.categories = [
      ...finance.categories,
      categoryOf(id, name, parent: parentId, kind: kind, owner: ownerMemberId),
    ];
  }

  @override
  Future<void> shareCategory(String id) async {
    await _check();
    finance.categories = [
      for (final category in finance.categories)
        if (category.id == id)
          category.copyWith(scope: 'shared', ownerMemberId: const Value(null))
        else
          category,
    ];
  }

  /// Whether another shared category, not archived, has the place of
  /// [category]: its name, under the same macro.
  bool _categoryTaken(CachedCategory category) =>
      category.scope == 'shared' &&
      finance.categories.any(
        (other) =>
            other.id != category.id &&
            other.scope == 'shared' &&
            !other.archived &&
            other.parentId == category.parentId &&
            other.kind == category.kind &&
            other.name.toLowerCase() == category.name.toLowerCase(),
      );

  @override
  Future<void> updateCategory(
    String id, {
    String? name,
    String? parentId,
    bool? deductible,
    bool share = false,
  }) async {
    await _check();
    final index = finance.categories.indexWhere((one) => one.id == id);
    final before = finance.categories[index];
    final after = before.copyWith(
      name: name,
      parentId: parentId == null ? const Value.absent() : Value(parentId),
      deductible730Default: deductible,
      scope: share ? 'shared' : null,
      ownerMemberId: share ? const Value(null) : const Value.absent(),
    );
    if (_categoryTaken(after)) throw const DuplicateNameException();
    finance.categories = [...finance.categories]..[index] = after;
  }

  @override
  Future<void> archiveCategory(String id, {required bool archived}) async {
    await _check();
    final category = finance.categories.firstWhere((one) => one.id == id);
    if (!archived && _categoryTaken(category)) {
      throw const DuplicateNameException();
    }
    finance.categories = [
      for (final one in finance.categories)
        if (one.id == id ||
            one.parentId == id ||
            (!archived && one.id == category.parentId))
          one.copyWith(
            archived: archived,
            mergedIntoId: archived ? const Value.absent() : const Value(null),
          )
        else
          one,
    ];
  }

  @override
  Future<void> mergeCategories({
    required String from,
    required String into,
  }) async {
    await _check();
    for (final line in finance.lines.values.toList()) {
      if (line.categoryId != from) continue;
      finance.lines[line.id] = line.copyWith(
        categoryId: Value(into),
        updatedAt: _later(),
      );
    }
    finance.categories = [
      for (final one in finance.categories)
        if (one.id == from)
          one.copyWith(archived: true, mergedIntoId: Value(into))
        else
          one,
    ];
  }

  bool _tagTaken(CachedTag tag) =>
      tag.scope == 'shared' &&
      !tag.archived &&
      finance.tags.any(
        (other) =>
            other.id != tag.id &&
            other.scope == 'shared' &&
            !other.archived &&
            other.name.toLowerCase() == tag.name.toLowerCase(),
      );

  @override
  Future<void> updateTag(
    String id, {
    String? name,
    bool? archived,
    bool share = false,
  }) async {
    await _check();
    final index = finance.tags.indexWhere((one) => one.id == id);
    final after = finance.tags[index].copyWith(
      name: name,
      archived: archived,
      scope: share ? 'shared' : null,
      ownerMemberId: share ? const Value(null) : const Value.absent(),
    );
    if (_tagTaken(after)) throw const DuplicateNameException();
    finance.tags = [...finance.tags]..[index] = after;
  }

  @override
  Future<void> mergeTags({required String from, required String into}) async {
    await _check();
    final lines = {
      for (final tag in finance.lineTags)
        if (tag.tagId == from || tag.tagId == into) tag.lineId,
    };
    finance.lineTags
      ..removeWhere((tag) => tag.tagId == from || tag.tagId == into)
      ..addAll([
        for (final line in lines) CachedLineTag(lineId: line, tagId: into),
      ]);
    finance.tags = [
      for (final one in finance.tags)
        if (one.id == from) one.copyWith(archived: true) else one,
    ];
  }

  @override
  Future<void> insertTag({
    required String id,
    required String householdId,
    required String name,
    required String scope,
    String? ownerMemberId,
  }) async {
    await _check();
    if (scope == 'shared' &&
        _taken(
          name,
          (lower) => finance.tags.any(
            (tag) => tag.scope == 'shared' && tag.name.toLowerCase() == lower,
          ),
        )) {
      throw const DuplicateNameException();
    }
    finance.tags = [...finance.tags, tagOf(id, name, owner: ownerMemberId)];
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
