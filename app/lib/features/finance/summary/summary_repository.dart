import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/summary/payment_plan.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'summary_repository.g.dart';

/// A member of the household as the Summary and the Balances show it.
@immutable
class SummaryMember {
  const new({
    required this.id,
    required this.active,
    this.name,
    this.avatarUrl,
    this.paypalMe,
    this.startDate,
  });

  factory fromJson(Map<String, Object?> json) => SummaryMember(
    id: json['id']! as String,
    active: json['active']! as bool,
    name: json['name'] as String?,
    avatarUrl: json['avatar_url'] as String?,
    paypalMe: json['paypal_me'] as String?,
    startDate: switch (json['start_date']) {
      final String date => DateTime.parse(date),
      _ => null,
    },
  );

  final String id;

  /// Whether the member has not left the household.
  final bool active;

  /// Null when the profile cannot be read: a member who left.
  final String? name;
  final String? avatarUrl;

  /// The PayPal.Me name, without the address; null without one.
  final String? paypalMe;

  /// The start date of the member, a local date at midnight; null in a
  /// snapshot saved before it was read.
  final DateTime? startDate;

  Map<String, Object?> toJson() => {
    'id': id,
    'active': active,
    'name': name,
    'avatar_url': avatarUrl,
    'paypal_me': paypalMe,
    'start_date': startDate?.toIso8601String(),
  };
}

/// A settlement of the own member, not deleted (`docs/spec/schema.md`,
/// section 10). Amounts are EUR cents.
@immutable
class SummarySettlement {
  const new({
    required this.id,
    required this.payerId,
    required this.payeeId,
    required this.cents,
    required this.settledOn,
    required this.linked,
    this.version = 1,
    this.expenseLineId,
  });

  factory fromJson(Map<String, Object?> json) => SummarySettlement(
    id: json['id']! as String,
    payerId: json['payer_id']! as String,
    payeeId: json['payee_id']! as String,
    cents: json['cents']! as int,
    settledOn: DateTime.parse(json['settled_on']! as String),
    linked: json['linked']! as bool,
    version: json['version'] as int? ?? 1,
    expenseLineId: json['expense_line_id'] as String?,
  );

  final String id;
  final String payerId;
  final String payeeId;

  /// Always positive.
  final int cents;

  /// A local date at midnight.
  final DateTime settledOn;

  /// Whether a side is linked to a movement: "Collegato al movimento",
  /// otherwise "Segnato a mano".
  final bool linked;

  /// The version of the row, for the changes of C5.
  final int version;

  /// The expense line the settlement refers to (it6-8); only informative.
  final String? expenseLineId;

  /// The other member of the settlement, seen by [memberId].
  String otherThan(String memberId) => payerId == memberId ? payeeId : payerId;

  Map<String, Object?> toJson() => {
    'id': id,
    'payer_id': payerId,
    'payee_id': payeeId,
    'cents': cents,
    'settled_on': settledOn.toIso8601String(),
    'linked': linked,
    'version': version,
    'expense_line_id': expenseLineId,
  };
}

/// What the card "I tuoi conti" shows (`docs/spec/riepilogo-saldi.md`,
/// C1.6), with the same rules as H1.
@immutable
class SummaryAccounts {
  const new({
    required this.totalCents,
    required this.hasAccounts,
    required this.hasBank,
    required this.notUpdated,
    this.lastSuccessAt,
    this.cashAccountId,
    this.cashOpeningSet = false,
  });

  factory fromJson(Map<String, Object?> json) => SummaryAccounts(
    totalCents: json['total_cents']! as int,
    hasAccounts: json['has_accounts']! as bool,
    hasBank: json['has_bank']! as bool,
    notUpdated: json['not_updated']! as int,
    lastSuccessAt: switch (json['last_success_at']) {
      final String time => DateTime.parse(time),
      _ => null,
    },
    cashAccountId: json['cash_account_id'] as String?,
    cashOpeningSet: json['cash_opening_set']! as bool,
  );

  /// `my_accounts_total()`.
  final int totalCents;

  /// Whether there is an account to add up: of a bank, a manual one, or the
  /// cash with its opening balance.
  final bool hasAccounts;

  /// Whether there is an own account of a bank, not archived.
  final bool hasBank;

  /// The own accounts of a bank that are not up to date.
  final int notUpdated;

  /// The last sync that went well of the own banks.
  final DateTime? lastSuccessAt;

  /// The own cash account, for "Contanti nel portafoglio".
  final String? cashAccountId;

  /// Whether the opening balance of the cash is known.
  final bool cashOpeningSet;

  Map<String, Object?> toJson() => {
    'total_cents': totalCents,
    'has_accounts': hasAccounts,
    'has_bank': hasBank,
    'not_updated': notUpdated,
    'last_success_at': lastSuccessAt?.toIso8601String(),
    'cash_account_id': cashAccountId,
    'cash_opening_set': cashOpeningSet,
  };
}

/// What Riepilogo (C1), Saldi (C2) and the member detail (C3) show, as read
/// once from Supabase (`docs/spec/riepilogo-saldi.md`). Amounts are EUR
/// cents.
@immutable
class SummaryData {
  const new({
    required this.today,
    required this.memberId,
    required this.householdStartDate,
    required this.memberStartDate,
    required this.members,
    required this.balances,
    required this.settlements,
    required this.initialBalances,
    required this.sharedCents,
    required this.personalCents,
    required this.incomeCents,
    required this.accounts,
    required this.unclassified,
    this.bankProblems = const [],
  });

  factory fromJson(Map<String, Object?> json) => SummaryData(
    today: DateTime.parse(json['today']! as String),
    memberId: json['member_id']! as String,
    householdStartDate: DateTime.parse(json['household_start_date']! as String),
    memberStartDate: DateTime.parse(json['member_start_date']! as String),
    members: [
      for (final member in json['members']! as List<Object?>)
        SummaryMember.fromJson(member! as Map<String, Object?>),
    ],
    balances: (json['balances']! as Map<String, Object?>).cast<String, int>(),
    settlements: [
      for (final settlement in json['settlements']! as List<Object?>)
        SummarySettlement.fromJson(settlement! as Map<String, Object?>),
    ],
    initialBalances: switch (json['initial_balances']) {
      final Map<String, Object?> rows => rows.cast<String, int>(),
      _ => null,
    },
    sharedCents: json['shared_cents']! as int,
    personalCents: json['personal_cents']! as int,
    // Not in the snapshots of the versions before 0.8.0.
    incomeCents: json['income_cents'] as int?,
    accounts: SummaryAccounts.fromJson(
      json['accounts']! as Map<String, Object?>,
    ),
    unclassified: json['unclassified']! as int,
    bankProblems: [
      for (final problem in json['bank_problems']! as List<Object?>)
        ?BankProblem.fromJson(problem),
    ],
  );

  /// Local date of the device the numbers are of.
  final DateTime today;

  /// The own member.
  final String memberId;

  final DateTime householdStartDate;
  final DateTime memberStartDate;

  /// Every member of the household, the ones who left too.
  final List<SummaryMember> members;

  /// `member_balances()`: the net balance of every member, positive when it
  /// is credit; their sum is zero.
  final Map<String, int> balances;

  /// The own settlements, not deleted, the most recent first.
  final List<SummarySettlement> settlements;

  /// The opening balance among the members, by member; null until it is
  /// set ("Nessun saldo da riportare" sets it to zero).
  final Map<String, int>? initialBalances;

  /// Own spending of the current month: own share of the shared lines, and
  /// the personal lines (`my_spending_by_month`).
  final int sharedCents;
  final int personalCents;

  /// Own incomes of the current month, the number of the Analysis
  /// (`my_analysis`); null when the snapshot does not have it.
  final int? incomeCents;

  final SummaryAccounts accounts;

  /// Items to classify, the exact number.
  final int unclassified;

  /// The own connections to the banks with a problem.
  final List<BankProblem> bankProblems;

  /// The members who have not left.
  List<SummaryMember> get activeMembers => [
    for (final member in members)
      if (member.active) member,
  ];

  /// Whether the own member is alone in the household.
  bool get alone => activeMembers.length < 2;

  /// Whether the household has not started yet.
  bool get beforeStart => today.isBefore(householdStartDate);

  /// The own net balance.
  int get ownBalance => balances[memberId] ?? 0;

  /// The member [id]; null when it is not known.
  SummaryMember? member(String id) {
    for (final member in members) {
      if (member.id == id) return member;
    }
    return null;
  }

  /// The plan of the payments of the household.
  List<PlannedPayment> get plan => paymentPlan(balances);

  /// The payments of the plan the own member makes or receives.
  List<PlannedPayment> get ownPayments => [
    for (final payment in plan)
      if (payment.payerId == memberId || payment.payeeId == memberId) payment,
  ];

  Map<String, Object?> toJson() => {
    'today': today.toIso8601String(),
    'member_id': memberId,
    'household_start_date': householdStartDate.toIso8601String(),
    'member_start_date': memberStartDate.toIso8601String(),
    'members': [for (final member in members) member.toJson()],
    'balances': balances,
    'settlements': [for (final one in settlements) one.toJson()],
    'initial_balances': initialBalances,
    'shared_cents': sharedCents,
    'personal_cents': personalCents,
    'income_cents': incomeCents,
    'accounts': accounts.toJson(),
    'unclassified': unclassified,
    'bank_problems': [for (final problem in bankProblems) problem.toJson()],
  };
}

/// An opening balance among the members as saved (C6): with its version,
/// for the rule of the conflicts.
typedef InitialBalance = ({int cents, int version});

/// The numbers of the Summary on Supabase, and the writes of C5 and C6.
/// Every method throws when Supabase cannot be reached or answers with an
/// error without a key; a refusal with a key comes as an [OpResult].
abstract interface class SummaryRepository {
  /// Everything C1, C2 and C3 show at [now], the time of the device.
  Future<SummaryData> readSummary(DateTime now);

  /// The own settlement [id], not deleted; null when it is not there.
  Future<SummarySettlement?> readSettlement(String id);

  /// "Segna come pagato" or "Segna come ricevuto" (C5): a `manual`
  /// settlement with the [id] made on the device, so that one more try
  /// does not make a second one (`unchanged`).
  Future<OpResult> markSettlement({
    required String id,
    required String payerId,
    required String payeeId,
    required int cents,
    required DateTime settledOn,
    String? expenseLineId,
  });

  /// Amount, date and expense of the settlement [id] at [version] (C5):
  /// `conflict` when another member changed it; `settlement_linked` when
  /// amount or date change once a side is linked; `expense_not_valid` for
  /// an expense that is not of the two members.
  Future<OpResult> updateSettlement({
    required String id,
    required int version,
    required int cents,
    required DateTime settledOn,
    String? expenseLineId,
  });

  /// "Elimina" of C5 and "Non è un conguaglio": `cancel_settlement`.
  Future<OpResult> cancelSettlement({required String id, required int version});

  /// The opening balances among the members by member, with their
  /// versions; empty until they are set.
  Future<Map<String, InitialBalance>> readInitialBalances();

  /// `set_initial_balances` with [balances] by member (C6).
  Future<OpResult> setInitialBalances(Map<String, int> balances);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
SummaryRepository summaryRepository(Ref ref) =>
    throw StateError('summaryRepositoryProvider must be overridden at startup');
