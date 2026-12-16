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

  /// The numbers of [json], written by [toJson].
  factory fromJson(Map<String, Object?> json) => HubData(
    today: DateTime.parse(json['today']! as String),
    householdName: json['household_name']! as String,
    householdStartDate: DateTime.parse(json['household_start_date']! as String),
    memberStartDate: DateTime.parse(json['member_start_date']! as String),
    activeMembers: json['active_members']! as int,
    displayName: json['display_name']! as String,
    avatarUrl: json['avatar_url'] as String?,
    unclassified: json['unclassified']! as int,
    spendingByMonth: (json['spending_by_month']! as List<Object?>).cast<int>(),
    hasBank: json['has_bank']! as bool,
    cashSet: json['cash_set']! as bool,
    accountsTotalCents: json['accounts_total_cents'] as int?,
    netBalanceCents: json['net_balance_cents'] as int?,
    bankProblems: [
      for (final problem in json['bank_problems']! as List<Object?>)
        if (problem case {
          'kind': final String kind,
          'bank_name': final String bankName,
          'days_left': final int? daysLeft,
        })
          BankProblem(
            kind: BankProblemKind.values.byName(kind),
            bankName: bankName,
            daysLeft: daysLeft,
            connectionId: problem['connection_id'] as String?,
          ),
    ],
  );

  /// Whether the own member is alone in the household.
  bool get alone => activeMembers < 2;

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

  /// The same numbers, with [count] to classify: the one of the cache of the
  /// finances, which the badge of Movimenti shows too.
  HubData withUnclassified(int count) => HubData(
    today: today,
    householdName: householdName,
    householdStartDate: householdStartDate,
    memberStartDate: memberStartDate,
    activeMembers: activeMembers,
    displayName: displayName,
    avatarUrl: avatarUrl,
    unclassified: count,
    spendingByMonth: spendingByMonth,
    hasBank: hasBank,
    cashSet: cashSet,
    accountsTotalCents: accountsTotalCents,
    netBalanceCents: netBalanceCents,
    bankProblems: bankProblems,
  );

  /// The numbers as the snapshot in the cache of the finances keeps them.
  Map<String, Object?> toJson() => {
    'today': today.toIso8601String(),
    'household_name': householdName,
    'household_start_date': householdStartDate.toIso8601String(),
    'member_start_date': memberStartDate.toIso8601String(),
    'active_members': activeMembers,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'unclassified': unclassified,
    'spending_by_month': spendingByMonth,
    'has_bank': hasBank,
    'cash_set': cashSet,
    'accounts_total_cents': accountsTotalCents,
    'net_balance_cents': netBalanceCents,
    'bank_problems': [
      for (final problem in bankProblems)
        {
          'kind': problem.kind.name,
          'bank_name': problem.bankName,
          'days_left': problem.daysLeft,
          'connection_id': problem.connectionId,
        },
    ],
  };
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
