import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/classification/line_state.dart';

/// The kinds of F2 (`docs/spec/inserimento.md`), as the route and
/// `save_manual_movement` write them.
enum MovementKind {
  expense('expense', 'Spesa'),
  income('income', 'Entrata'),
  transfer('transfer', 'Giroconto');

  new(this.key, this.label);

  /// The key of the route and of `save_manual_movement`.
  final String key;

  /// The segment of F2.
  final String label;

  /// The kind of [key]; expense for any other key.
  static MovementKind of(String? key) =>
      values.where((kind) => kind.key == key).firstOrNull ?? expense;
}

/// A new manual movement (`docs/spec/inserimento.md`): what
/// `save_manual_movement` receives, with the [id] made on the device, so a
/// second sending of the queue does not make a copy. Always a positive
/// amount: the sign comes from the kind.
@immutable
class ManualMovement {
  new({
    required this.id,
    required this.kind,
    required this.cents,
    required this.date,
    required this.accountId,
    this.time,
    this.toAccountId,
    this.pairId,
    this.paidBy,
    this.creditorId,
    this.categoryId,
    this.shares,
    Iterable<String> tagIds = const [],
    this.counterparty,
  }) : tagIds = (tagIds.toSet().toList()..sort());

  /// From the JSON of [toJson].
  factory fromJson(Map<String, Object?> json) {
    final kind = MovementKind.of(json['kind'] as String?);
    return ManualMovement(
      id: json['id']! as String,
      kind: kind,
      cents: json['amount_cents']! as int,
      date: json['movement_date']! as String,
      time: json['movement_time'] as String?,
      accountId: json['account_id'] as String?,
      toAccountId: json['to_account_id'] as String?,
      pairId: json['pair_id'] as String?,
      paidBy: json['paid_by_member_id'] as String?,
      creditorId: json['creditor_contact_id'] as String?,
      categoryId: json['category_id'] as String?,
      shares: switch (json['shares']) {
        final Map<String, Object?> shares => ShareChoice.fromJson(shares),
        _ => null,
      },
      tagIds: (json['tag_ids'] as List<Object?>? ?? const []).cast<String>(),
      counterparty: json['counterparty'] as String?,
    );
  }

  /// From the JSON text of a pending operation.
  factory decode(String text) =>
      ManualMovement.fromJson(jsonDecode(text) as Map<String, Object?>);

  /// The id of the transaction; of the outgoing movement of a transfer.
  final String id;
  final MovementKind kind;

  /// Positive.
  final int cents;

  /// `YYYY-MM-DD`.
  final String date;

  /// `HH:MM`; null without one.
  final String? time;

  /// The own cash or manual account; null for an expense paid by another
  /// member or by a person outside the household; the account From of a
  /// transfer.
  final String? accountId;

  /// Transfer only: the account To, and the id of the incoming movement
  /// when both accounts are cash or manual.
  final String? toAccountId;
  final String? pairId;

  /// Who paid, when another member did; null for the own member.
  final String? paidBy;

  /// The person of the own address book who paid for the own member, who
  /// owes them the money (`docs/spec/debiti.md`).
  final String? creditorId;
  final String? categoryId;
  final ShareChoice? shares;

  /// Sorted, without repetitions.
  final List<String> tagIds;

  /// The description, null without one.
  final String? counterparty;

  bool get isTransfer => kind == MovementKind.transfer;

  /// The ids of the transactions it makes on the own accounts, as far as
  /// the device knows: the movement, and the other side of a transfer
  /// between two cash or manual accounts.
  List<String> get transactionIds => [id, ?pairId];

  /// The argument of `save_manual_movement`.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.key,
    'amount_cents': cents,
    'movement_date': date,
    'movement_time': ?time,
    'account_id': accountId,
    if (isTransfer) ...{
      'to_account_id': toAccountId,
      'pair_id': pairId,
    } else ...{
      'paid_by_member_id': paidBy,
      'creditor_contact_id': ?creditorId,
      'category_id': categoryId,
      'shares': (shares ?? const PayerOnlyShares()).toJson(),
      'tag_ids': tagIds,
      'counterparty': counterparty,
    },
  };

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is ManualMovement && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}
