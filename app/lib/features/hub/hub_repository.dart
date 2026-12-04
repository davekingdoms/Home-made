import 'package:flutter/foundation.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hub_repository.g.dart';

/// Months of the chart of the hub, the one of today included.
const hubMonths = 6;

/// What the hub shows, as read once from Supabase (`docs/spec/hub.md`).
/// Amounts are EUR cents.
@immutable
class HubData {
  const new({
    required this.today,
    required this.householdName,
    required this.householdStartDate,
    required this.memberStartDate,
    required this.activeMembers,
    required this.displayName,
    required this.avatarUrl,
    required this.unclassified,
    required this.spendingByMonth,
    required this.hasBank,
    required this.cashSet,
    this.accountsTotalCents,
    this.netBalanceCents,
    this.bankProblems = const [],
  });

  /// Local date of the device the numbers are of.
  final DateTime today;

  final String householdName;
  final DateTime householdStartDate;

  /// Start date of the own member.
  final DateTime memberStartDate;

  /// Members who have not left.
  final int activeMembers;

  /// Own profile.
  final String displayName;
  final String? avatarUrl;

  /// Items to classify, the exact number.
  final int unclassified;

  /// Own spending of the last [hubMonths] months, from the oldest.
  final List<int> spendingByMonth;

  /// Whether there is an own account of a bank, not archived.
  final bool hasBank;

  /// Whether the opening balance of the own cash is known.
  final bool cashSet;

  /// Total of the own accounts: only with one active member.
  final int? accountsTotalCents;

  /// Own net balance, positive when it is credit: only with two active
  /// members or more.
  final int? netBalanceCents;

  /// The own connections to the banks with a problem.
  final List<BankProblem> bankProblems;

  /// Whether the household has not started yet.
  bool get beforeStart => today.isBefore(householdStartDate);

  /// Whether the own member is alone in the household.
  bool get alone => activeMembers < 2;
}

/// The numbers of the hub on Supabase.
abstract interface class HubRepository {
  /// Everything the hub shows at [now], the time of the device.
  ///
  /// It throws when Supabase cannot be reached or answers with an error.
  Future<HubData> readHub(DateTime now);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
HubRepository hubRepository(Ref ref) =>
    throw StateError('hubRepositoryProvider must be overridden at startup');
