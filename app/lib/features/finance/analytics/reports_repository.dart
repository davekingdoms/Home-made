import 'package:flutter/foundation.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reports_repository.g.dart';

List<T> _list<T>(Object? json, T Function(Map<String, Object?> row) read) => [
  for (final row in json! as List<Object?>) read(row! as Map<String, Object?>),
];

/// A macro category of a tag.
typedef TagCategory = ({String? id, String? name, int cents, int ownCents});

/// What was spent with a tag, on every day (`my_tag_spending`,
/// `docs/spec/analisi.md`, G2.1). EUR cents.
@immutable
class TagSpending {
  const new({
    required this.tagId,
    required this.name,
    required this.firstDate,
    required this.lastDate,
    required this.cents,
    required this.ownCents,
    required this.categories,
  });

  factory fromJson(Map<String, Object?> json) => TagSpending(
    tagId: json['tag_id']! as String,
    name: json['name']! as String,
    firstDate: DateTime.parse(json['first_date']! as String),
    lastDate: DateTime.parse(json['last_date']! as String),
    cents: json['cents']! as int,
    ownCents: json['own_cents']! as int,
    categories: _list(
      json['categories'],
      (row) => (
        id: row['id'] as String?,
        name: row['name'] as String?,
        cents: row['cents']! as int,
        ownCents: row['own_cents']! as int,
      ),
    ),
  );

  final String tagId;
  final String name;

  /// First and last day with an expense.
  final DateTime firstDate;
  final DateTime lastDate;

  /// The whole of its expenses, and the own share of them.
  final int cents;
  final int ownCents;

  /// From the largest whole amount.
  final List<TagCategory> categories;

  Map<String, Object?> toJson() => {
    'tag_id': tagId,
    'name': name,
    'first_date': isoDate(firstDate),
    'last_date': isoDate(lastDate),
    'cents': cents,
    'own_cents': ownCents,
    'categories': [
      for (final (:id, :name, :cents, :ownCents) in categories)
        {'id': id, 'name': name, 'cents': cents, 'own_cents': ownCents},
    ],
  };
}

/// The expenses for the 730 of a payer in a category (`my_deductions`, G2.2),
/// at their whole amount.
@immutable
class Deduction {
  const new({
    required this.paidByMemberId,
    required this.categoryId,
    required this.category,
    required this.parent,
    required this.expenses,
    required this.cents,
  });

  factory fromJson(Map<String, Object?> json) => Deduction(
    paidByMemberId: json['paid_by_member_id']! as String,
    categoryId: json['category_id'] as String?,
    category: json['category'] as String?,
    parent: json['parent'] as String?,
    expenses: json['expenses']! as int,
    cents: json['cents']! as int,
  );

  final String paidByMemberId;

  /// A macro that is all deductible, or a subcategory; null without one.
  final String? categoryId;
  final String? category;

  /// The name of the macro of a subcategory.
  final String? parent;

  /// How many expenses.
  final int expenses;
  final int cents;

  Map<String, Object?> toJson() => {
    'paid_by_member_id': paidByMemberId,
    'category_id': categoryId,
    'category': category,
    'parent': parent,
    'expenses': expenses,
    'cents': cents,
  };
}

/// The expenses for the 730 of a payer, the own ones first.
typedef PayerDeductions = ({String memberId, int cents, List<Deduction> rows});

/// [rows] by payer, in their order.
List<PayerDeductions> deductionsByPayer(List<Deduction> rows) {
  final byPayer = <String, List<Deduction>>{};
  for (final row in rows) {
    (byPayer[row.paidByMemberId] ??= []).add(row);
  }
  return [
    for (final MapEntry(:key, :value) in byPayer.entries)
      (memberId: key, cents: deductionsTotal(value), rows: value),
  ];
}

/// The sum of [rows].
int deductionsTotal(List<Deduction> rows) =>
    rows.fold(0, (sum, row) => sum + row.cents);

/// The reports on Supabase (`docs/spec/schema.md`, section 10). Every method
/// throws when Supabase cannot be reached or answers with an error.
abstract interface class ReportsRepository {
  /// The tags with an expense, the last used first.
  Future<List<TagSpending>> readTags();

  /// The expenses for the 730 of [year].
  Future<List<Deduction>> readDeductions(int year);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
ReportsRepository reportsRepository(Ref ref) =>
    throw StateError('reportsRepositoryProvider must be overridden at startup');
