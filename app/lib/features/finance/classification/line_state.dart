import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/split_cents.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';

/// The choice of the shares of a line (`docs/spec/schema.md`, section 5,
/// "Scelta delle quote").
@immutable
sealed class ShareChoice {
  const new();

  /// From the JSON of [toJson].
  factory fromJson(Map<String, Object?> json) => switch (json) {
    {'mode': 'payer_only'} => const PayerOnlyShares(),
    {'mode': 'household_default'} => const DefaultShares(),
    {'mode': 'custom', 'weights': final List<Object?> weights} => CustomShares({
      for (final item in weights.cast<Map<String, Object?>>())
        item['member_id']! as String: '${item['weight']}',
    }),
    _ => throw FormatException('Not a choice of shares', json),
  };

  Map<String, Object?> toJson();
}

/// "Mia": only who paid, weight 1.
class PayerOnlyShares extends ShareChoice {
  const new();

  @override
  Map<String, Object?> toJson() => const {'mode': 'payer_only'};

  @override
  bool operator ==(Object other) => other is PayerOnlyShares;

  @override
  int get hashCode => 1;
}

/// "Con tutti": the default shares at the date of the line.
class DefaultShares extends ShareChoice {
  const new();

  @override
  Map<String, Object?> toJson() => const {'mode': 'household_default'};

  @override
  bool operator ==(Object other) => other is DefaultShares;

  @override
  int get hashCode => 2;
}

/// Weights by member, as `numeric` writes them: the cents of the shares
/// written in E3, or the weights read again from Supabase.
class CustomShares extends ShareChoice {
  const new(this.weights);

  final Map<String, String> weights;

  @override
  Map<String, Object?> toJson() => {
    'mode': 'custom',
    'weights': [
      for (final MapEntry(:key, :value) in weights.entries)
        {'member_id': key, 'weight': num.parse(value)},
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is CustomShares && mapEquals(other.weights, weights);

  @override
  int get hashCode => Object.hashAllUnordered(
    weights.entries.map((entry) => Object.hash(entry.key, entry.value)),
  );
}

/// The whole state wanted for a line: what `classify_lines` receives, less
/// the line and its version.
@immutable
class LineState {
  new({
    required this.kind,
    required this.shares,
    this.categoryId,
    Iterable<String> tagIds = const [],
    this.deductible730,
    this.excludedFromBudget = false,
  }) : tagIds = (tagIds.toSet().toList()..sort());

  /// From the JSON of [toJson].
  factory fromJson(Map<String, Object?> json) => LineState(
    kind: json['kind']! as String,
    categoryId: json['category_id'] as String?,
    shares: ShareChoice.fromJson(json['shares']! as Map<String, Object?>),
    tagIds: (json['tag_ids']! as List<Object?>).cast<String>(),
    deductible730: json['deductible_730'] as bool?,
    excludedFromBudget: json['excluded_from_budget']! as bool,
  );

  /// From the JSON text of a pending operation.
  factory decode(String text) =>
      LineState.fromJson(jsonDecode(text) as Map<String, Object?>);

  /// `expense`, `income`, `saving`, or `refund` without an advance ("Spesa
  /// prima dell'inizio"); `advance` only to read, never sent from here.
  final String kind;
  final String? categoryId;
  final ShareChoice shares;

  /// Sorted, without repetitions.
  final List<String> tagIds;

  /// Null: the default of the category.
  final bool? deductible730;
  final bool excludedFromBudget;

  LineState copyWith({
    String? kind,
    String? Function()? categoryId,
    ShareChoice? shares,
    List<String>? tagIds,
    bool? Function()? deductible730,
    bool? excludedFromBudget,
  }) => LineState(
    kind: kind ?? this.kind,
    categoryId: categoryId == null ? this.categoryId : categoryId(),
    shares: shares ?? this.shares,
    tagIds: tagIds ?? this.tagIds,
    deductible730: deductible730 == null ? this.deductible730 : deductible730(),
    excludedFromBudget: excludedFromBudget ?? this.excludedFromBudget,
  );

  Map<String, Object?> toJson() => {
    'kind': kind,
    'category_id': categoryId,
    'shares': shares.toJson(),
    'tag_ids': tagIds,
    'deductible_730': deductible730,
    'excluded_from_budget': excludedFromBudget,
  };

  String encode() => jsonEncode(toJson());

  /// An item of `classify_lines`.
  Map<String, Object?> toOp(String lineId, int version) => {
    'line_id': lineId,
    'version': version,
    ...toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is LineState &&
      other.kind == kind &&
      other.categoryId == categoryId &&
      other.shares == shares &&
      listEquals(other.tagIds, tagIds) &&
      other.deductible730 == deductible730 &&
      other.excludedFromBudget == excludedFromBudget;

  @override
  int get hashCode => Object.hash(
    kind,
    categoryId,
    shares,
    Object.hashAll(tagIds),
    deductible730,
    excludedFromBudget,
  );
}

/// The state of [line] as the cache of [snapshot] has it, with its shares
/// as weights; null for a line to classify.
LineState? stateOf(CachedLine line, FinanceSnapshot snapshot) => stateFrom(
  line,
  snapshot.shares[line.id] ?? const [],
  snapshot.lineTags[line.id] ?? const [],
);

/// The state of [line] with its [shares] and [tagIds]; null for a line to
/// classify.
LineState? stateFrom(
  CachedLine line,
  List<CachedShare> shares,
  List<String> tagIds,
) {
  final kind = line.kind;
  if (kind == null) return null;
  return LineState(
    kind: kind,
    categoryId: line.categoryId,
    shares: shares.length == 1 && shares.single.memberId == line.paidByMemberId
        ? const PayerOnlyShares()
        : CustomShares({
            for (final share in shares) share.memberId: share.weight,
          }),
    tagIds: tagIds,
    deductible730: line.deductible730,
    excludedFromBudget: line.excludedFromBudget,
  );
}

/// The weights of the default shares at [date], `YYYY-MM-DD`: the last
/// version valid then, without the members who left or who start later
/// (`default_shares_at`).
Map<String, String> defaultWeightsAt(FinanceSnapshot snapshot, String date) {
  ShareSet? valid;
  for (final set in snapshot.shareSets) {
    if (set.validFrom.compareTo(date) <= 0) valid = set;
  }
  if (valid == null) return const {};
  return {
    for (final MapEntry(:key, :value) in valid.weights.entries)
      if (snapshot.members[key] case final member?
          when member.active && member.startDate.compareTo(date) <= 0)
        key: value,
  };
}

/// The weights [choice] gives to [line].
Map<String, String> weightsOf(
  ShareChoice choice,
  CachedLine line,
  FinanceSnapshot snapshot,
) => switch (choice) {
  PayerOnlyShares() => {line.paidByMemberId: '1'},
  DefaultShares() => defaultWeightsAt(snapshot, line.movementDate),
  CustomShares(:final weights) => weights,
};

/// The shares of [line] with [weights], in cents, as the server would
/// compute them: only a preview.
List<CachedShare> previewShares(
  CachedLine line,
  Map<String, String> weights,
  FinanceSnapshot snapshot,
) {
  final cents = splitCents(line.amountCents, {
    for (final MapEntry(:key, :value) in weights.entries)
      key: (weight: value, joinedAt: joinedAtOf(snapshot, key)),
  }, payer: line.paidByMemberId);
  return [
    for (final MapEntry(:key, :value) in cents.entries)
      CachedShare(
        lineId: line.id,
        memberId: key,
        weight: weights[key]!,
        amountCents: value,
      ),
  ];
}

/// When [memberId] joined; a member the cache does not know comes last.
DateTime joinedAtOf(FinanceSnapshot snapshot, String memberId) =>
    switch (snapshot.members[memberId]?.joinedAt) {
      final String joined => DateTime.parse(joined),
      null => DateTime.utc(9999),
    };
