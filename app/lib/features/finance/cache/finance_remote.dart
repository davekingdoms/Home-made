import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'finance_remote.g.dart';

/// What the cache reads whole at every update: few rows, which change
/// without a trace in the lines.
@immutable
class FinanceBasics {
  const new({
    required this.memberId,
    required this.householdId,
    required this.householdStartDate,
    required this.members,
    required this.accounts,
    required this.categories,
    required this.tags,
    required this.plans,
    required this.planShares,
    required this.shareSets,
    required this.shareWeights,
    required this.unclassified,
    this.merges = const [],
    this.contacts = const [],
    this.advances = const [],
    this.repayments = const [],
    this.debts = const [],
    this.debtRepayments = const [],
    this.personSettlements = const [],
    this.personSettlementLines = const [],
    this.offsets = const [],
  });

  /// The own active member.
  final String memberId;

  /// The household of the own member: new categories and tags need it.
  final String householdId;

  /// `YYYY-MM-DD`.
  final String householdStartDate;

  /// Every member, also the ones who left.
  final List<CachedMember> members;

  /// The own accounts.
  final List<CachedAccount> accounts;

  final List<CachedCategory> categories;
  final List<CachedTag> tags;

  /// The plans of the own accounts, also the cancelled ones.
  final List<CachedPlan> plans;

  /// The weights of those plans.
  final List<CachedPlanShare> planShares;

  /// The versions of the default shares, with their weights.
  final List<CachedShareSet> shareSets;
  final List<CachedShareWeight> shareWeights;

  /// `unclassified_count()`.
  final int unclassified;

  /// The visible manual movements merged into a movement of the bank.
  final List<CachedMerge> merges;

  /// The own address book.
  final List<CachedContact> contacts;

  /// The advances of the visible lines, with their refunds.
  final List<CachedAdvance> advances;
  final List<CachedRepayment> repayments;

  /// What the own member owes to the people outside the household, what was
  /// given back, and the settlements with them (`docs/spec/debiti.md`).
  final List<CachedDebt> debts;
  final List<CachedDebtRepayment> debtRepayments;
  final List<CachedPersonSettlement> personSettlements;
  final List<CachedPersonSettlementLine> personSettlementLines;
  final List<CachedOffset> offsets;
}

/// A settlement a movement can be linked to by hand: its id and its date,
/// `YYYY-MM-DD`.
typedef OpenSettlement = ({String id, String settledOn});

/// The finances on Supabase, as the cache reads them: always under the
/// policies of the signed-in user. Every method throws when Supabase cannot
/// be reached or answers with an error.
///
/// `from` is the own start date, `YYYY-MM-DD`; `changedSince` an ISO 8601
/// time: only the rows with `updated_at` from then, deleted ones included.
/// Without it, every row that is not deleted.
abstract interface class FinanceRemote {
  Future<FinanceBasics> readBasics();

  Future<List<CachedTransaction>> readTransactions({
    required String from,
    String? changedSince,
  });

  Future<List<CachedLine>> readLines({
    required String from,
    String? changedSince,
  });

  /// The lines with these [ids], if still visible.
  Future<List<CachedLine>> readLinesById(List<String> ids);

  /// The ids of the visible lines from [from], not deleted, alone or with
  /// their movement.
  Future<List<String>> readVisibleLineIds({required String from});

  /// Every visible share.
  Future<List<CachedShare>> readShares();

  /// Every visible tag of a line.
  Future<List<CachedLineTag>> readLineTags();

  /// Every note of the lines the own member is involved in.
  Future<List<CachedLineNote>> readLineNotes();

  /// The shares of the lines [lineIds]: a line read again after a conflict.
  Future<List<CachedShare>> readSharesOf(List<String> lineIds);

  /// The tags of the lines [lineIds].
  Future<List<CachedLineTag>> readLineTagsOf(List<String> lineIds);

  Future<List<CachedTransfer>> readTransfers({String? changedSince});

  Future<List<CachedSettlement>> readSettlements({String? changedSince});

  /// "Collega a un conguaglio segnato a mano" (E5.3): the own settlements
  /// with [otherMemberId], not deleted, in EUR, of [cents], in the direction
  /// of [outgoing] (the own member pays), with the own side free; the most
  /// recent first.
  Future<List<OpenSettlement>> readOpenSettlements({
    required String otherMemberId,
    required bool outgoing,
    required int cents,
  });
}

/// The remote of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
FinanceRemote financeRemote(Ref ref) =>
    throw StateError('financeRemoteProvider must be overridden at startup');
