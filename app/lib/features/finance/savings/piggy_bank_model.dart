import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/household/household_dates.dart';

/// Money put in a piggy bank, or taken out when [cents] is negative.
@immutable
class PiggyBankEntry {
  const new({
    required this.id,
    required this.memberId,
    required this.real,
    required this.cents,
    required this.date,
    required this.version,
    this.accountId,
    this.transactionId,
    this.lineId,
  });

  factory fromJson(Map<String, Object?> json) => PiggyBankEntry(
    id: json['id']! as String,
    memberId: json['member_id']! as String,
    real: json['kind'] == 'real',
    cents: json['amount_cents']! as int,
    date: DateTime.parse(json['entry_date']! as String),
    version: json['version']! as int,
    accountId: json['account_id'] as String?,
    transactionId: json['transaction_id'] as String?,
    lineId: json['line_id'] as String?,
  );

  final String id;
  final String memberId;

  /// A movement of kind saving; otherwise money set aside on its account.
  final bool real;
  final int cents;
  final DateTime date;
  final int version;

  /// Only on the own entries, as the two after it.
  final String? accountId;
  final String? transactionId;

  /// The line of the movement of a [real] one.
  final String? lineId;
}

/// A piggy bank with its numbers, as `my_piggy_banks()` gives them
/// (`docs/spec/schema.md`, section 11).
@immutable
class PiggyBank {
  const new({
    required this.id,
    required this.name,
    required this.archived,
    required this.version,
    required this.memberIds,
    required this.totalCents,
    required this.byMember,
    required this.entries,
    required this.months,
    this.targetCents,
  });

  factory fromJson(Map<String, Object?> json) {
    List<Map<String, Object?>> rows(String key) =>
        (json[key]! as List<Object?>).cast<Map<String, Object?>>();
    return PiggyBank(
      id: json['id']! as String,
      name: json['name']! as String,
      targetCents: json['target_cents'] as int?,
      archived: json['archived']! as bool,
      version: json['version']! as int,
      memberIds: (json['members']! as List<Object?>).cast<String>(),
      totalCents: json['total_cents']! as int,
      byMember: [
        for (final row in rows('by_member'))
          (memberId: row['member_id']! as String, cents: row['cents']! as int),
      ],
      entries: [
        for (final row in rows('entries')) PiggyBankEntry.fromJson(row),
      ],
      months: [
        for (final row in rows('months'))
          (
            month: DateTime.parse(row['month']! as String),
            cents: row['cents']! as int,
          ),
      ],
    );
  }

  final String id;
  final String name;
  final int? targetCents;
  final bool archived;
  final int version;

  /// The members, without who left the household.
  final List<String> memberIds;
  final int totalCents;

  /// How much each one put in, the most first.
  final List<({String memberId, int cents})> byMember;

  /// The newest first.
  final List<PiggyBankEntry> entries;

  /// The total at the end of each month, from the first entry to today.
  final List<({DateTime month, int cents})> months;

  bool get shared => memberIds.length > 1;

  /// What [memberId] put in, less what they took out.
  int centsOf(String memberId) =>
      byMember.where((one) => one.memberId == memberId).firstOrNull?.cents ?? 0;

  /// The [months] so far of the quarter of [end], for G1.
  List<({DateTime month, int cents})> quarterOf(DateTime end) {
    // Before its first entry there is nothing to show; a year still going on
    // ends after the last month.
    final last = months.where((one) => !one.month.isAfter(end)).lastOrNull;
    if (last == null) return const [];
    final quarter = AnalysisPeriod.quarter(last.month);
    return [
      for (final one in months)
        if (!one.month.isBefore(quarter.from) && !one.month.isAfter(quarter.to))
          one,
    ];
  }
}

/// All the own piggy banks, the most recent activity first.
@immutable
class PiggyBanksData {
  new(this.rows)
    : banks = [
        for (final row in rows)
          PiggyBank.fromJson((row! as Map).cast<String, Object?>()),
      ];

  /// As Supabase answered: what the snapshot of the device keeps.
  final List<Object?> rows;
  final List<PiggyBank> banks;

  List<PiggyBank> get active => [
    for (final bank in banks)
      if (!bank.archived) bank,
  ];

  List<PiggyBank> get archived => [
    for (final bank in banks)
      if (bank.archived) bank,
  ];

  PiggyBank? bank(String id) =>
      banks.where((bank) => bank.id == id).firstOrNull;

  /// The piggy bank the saving [lineId] is in.
  PiggyBank? bankOfLine(String lineId) => banks
      .where((bank) => bank.entries.any((entry) => entry.lineId == lineId))
      .firstOrNull;
}

/// Money to put aside or, negative, to take out: a new entry, or one to
/// change at its [version].
@immutable
class PiggyBankEntryDraft {
  const new({
    required this.id,
    required this.bankId,
    required this.accountId,
    required this.cents,
    required this.date,
    this.version,
  });

  final String id;
  final String bankId;
  final String accountId;
  final int cents;
  final DateTime date;

  /// Null for a new one.
  final int? version;

  Map<String, Object?> toParams() => {
    'entry_id': id,
    'version': version,
    'piggy_bank_id': bankId,
    'account_id': accountId,
    'amount_cents': cents,
    'entry_date': isoDate(date),
  };
}
