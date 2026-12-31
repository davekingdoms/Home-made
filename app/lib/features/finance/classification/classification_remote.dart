import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'classification_remote.g.dart';

/// The outcome of an operation on one line (`docs/spec/schema.md`, section
/// 5, "Esito comune").
@immutable
class OpResult {
  const new({required this.status, this.error, this.version});

  /// From an item of the answer of Supabase.
  factory fromJson(Map<String, Object?> json) => OpResult(
    status: json['status']! as String,
    error: json['error'] as String?,
    version: json['version'] as int?,
  );

  /// `ok`, `unchanged`, `conflict` or `error`.
  final String status;

  /// The key of the error.
  final String? error;

  /// The version of the line after the operation.
  final int? version;

  bool get saved => status == 'ok' || status == 'unchanged';

  @override
  bool operator ==(Object other) =>
      other is OpResult &&
      other.status == status &&
      other.error == error &&
      other.version == version;

  @override
  int get hashCode => Object.hash(status, error, version);

  @override
  String toString() => 'OpResult($status, $error, $version)';
}

/// The outcome of `classify_plan` (E6): the [result], and how many free
/// instalments took the classification of the plan or stayed to classify.
@immutable
class PlanResult {
  const new({
    required this.result,
    this.classified = 0,
    this.notClassified = 0,
    this.notUpdated = 0,
  });

  /// From the answer of Supabase.
  factory fromJson(Map<String, Object?> json) => PlanResult(
    result: OpResult.fromJson(json),
    classified: json['classified'] as int? ?? 0,
    notClassified: json['not_classified'] as int? ?? 0,
    notUpdated: json['not_updated'] as int? ?? 0,
  );

  final OpResult result;
  final int classified;
  final int notClassified;

  /// The instalments already classified that could not take the plan.
  final int notUpdated;

  @override
  bool operator ==(Object other) =>
      other is PlanResult &&
      other.result == result &&
      other.classified == classified &&
      other.notClassified == notClassified &&
      other.notUpdated == notUpdated;

  @override
  int get hashCode =>
      Object.hash(result, classified, notClassified, notUpdated);
}

/// The answer of `convert_paypal_charges`: the charges now transfers, the
/// ones left as they were and why the first of them was refused.
@immutable
class PaypalConversion {
  const new({required this.converted, this.failed = 0, this.error});

  /// From the answer of Supabase.
  factory fromJson(Map<String, Object?> json) => PaypalConversion(
    converted: json['converted']! as int,
    failed: json['failed']! as int,
    error: json['error'] as String?,
  );

  final int converted;
  final int failed;
  final String? error;
}

/// A new line of `split_line`: the `id` made on the device and its cents,
/// with the sign of the line.
typedef LinePart = ({String id, int cents});

/// `classify_lines` refused the shape of the call (`invalid_ops`).
class InvalidOpsException implements Exception {
  const new();

  @override
  String toString() => 'invalid_ops';
}

/// The name of a new category or tag is already used.
class DuplicateNameException implements Exception {
  const new();

  @override
  String toString() => 'duplicate_name';
}

/// The writes of the classification on Supabase, under the policies of the
/// signed-in user. Every method throws when Supabase cannot be reached or
/// answers with an error.
abstract interface class ClassificationRemote {
  /// `classify_lines`: one result for each of [ops], in their order. Throws
  /// [InvalidOpsException] when the shape of the call is refused.
  Future<List<OpResult>> classifyLines(List<Map<String, Object?>> ops);

  /// `set_manual_transfer`.
  Future<OpResult> setManualTransfer({
    required String lineId,
    required int version,
    required String otherAccountId,
    String? otherTransactionId,
    String? fundedTransactionId,
  });

  /// `convert_paypal_charges` (`docs/spec/sincronizzazione.md`, 7.5):
  /// [charges] become transfers, their classification goes to the payments.
  Future<PaypalConversion> convertPaypalCharges(
    List<Map<String, Object?>> charges,
  );

  /// `split_line` (E1.8): new lines [parts] from [lineId]. Its errors come
  /// as outcomes: `invalid_parts`; `not_found` when the line cannot be
  /// split by the caller.
  Future<OpResult> splitLine({
    required String lineId,
    required List<LinePart> parts,
  });

  /// `set_line_amount` (E1.8).
  Future<OpResult> setLineAmount({
    required String lineId,
    required int version,
    required int amountCents,
  });

  /// `delete_line` (E1.8).
  Future<OpResult> deleteLine({required String lineId, required int version});

  /// The date of the expense of a bank movement (E1.7): an update of
  /// `transactions.movement_date` with the filter on [version]. No row
  /// changed: `conflict`. A refusal of the server
  /// (`movement_before_start_date`, `member_not_eligible`) comes as an
  /// outcome; the version is the new one of the transaction.
  Future<OpResult> setMovementDate({
    required String transactionId,
    required int version,
    required String date,
  });

  /// The name of a movement (E1.2): an update of `transactions.custom_name`,
  /// as [setMovementDate]. Null brings back the one of the bank.
  Future<OpResult> setCustomName({
    required String transactionId,
    required int version,
    required String? name,
  });

  /// The time of a movement (E1.7): an update of
  /// `transactions.movement_time` to `HH:MM`, or null, as
  /// [setMovementDate].
  Future<OpResult> setMovementTime({
    required String transactionId,
    required int version,
    required String? time,
  });

  /// The note of the line [lineId] (E1.4), written over the one it has;
  /// null takes it away. The last one wins.
  Future<void> setLineNote(String lineId, String? note);

  /// `save_manual_movement` (F2, `docs/spec/inserimento.md`): [movement]
  /// as `ManualMovement.toJson` writes it. Idempotent for its id: a second
  /// call answers `unchanged`. A refusal comes as an outcome with its key,
  /// also `invalid_movement` when the shape is refused.
  Future<OpResult> saveManualMovement(Map<String, Object?> movement);

  /// `delete_manual_movement` (E1.10): the manual movement [transactionId]
  /// at [version] of its transaction; its transfer is undone.
  Future<OpResult> deleteManualMovement({
    required String transactionId,
    required int version,
  });

  /// `move_manual_to_cash` ("Sposta sui miei Contanti",
  /// `docs/spec/inserimento.md`): the expense without account
  /// [transactionId], paid by the own member, goes on the own cash.
  Future<OpResult> moveManualToCash({
    required String transactionId,
    required int version,
  });

  /// "Annulla" of "Sposta sui miei Contanti": the manual movement
  /// [transactionId], paid by [payerId] and entered by another member,
  /// goes back without account, with an update of `transactions.account_id`
  /// with the filter on [version]. No row changed: `conflict`.
  Future<OpResult> clearManualAccount({
    required String transactionId,
    required int version,
    required String payerId,
  });

  /// `separate_manual_movement` ("Non è la stessa spesa"): the movement of
  /// the bank [transactionId] at [version] gives back the manual movement
  /// merged into it, and goes back to classify.
  Future<OpResult> separateManualMovement({
    required String transactionId,
    required int version,
  });

  /// `set_manual_settlement` (E5.3): the only line [lineId] becomes the
  /// side of a settlement with [otherMemberId], the free side of
  /// [settlementId] or a new one.
  Future<OpResult> setManualSettlement({
    required String lineId,
    required int version,
    required String otherMemberId,
    String? settlementId,
  });

  /// `cancel_settlement` ("Non è un conguaglio", E1.11).
  Future<OpResult> cancelSettlement({
    required String settlementId,
    required int version,
  });

  /// `cancel_transfer` (E1.11).
  Future<OpResult> cancelTransfer({
    required String transferId,
    required int version,
  });

  /// `classify_plan` (E6): the category and the [shares] of the plan, in
  /// the shape of `classify_lines`.
  Future<PlanResult> classifyPlan({
    required String planId,
    required int version,
    required String categoryId,
    required Map<String, Object?> shares,
    bool includeClassified = false,
  });

  /// `cancel_plan` ("Annulla il piano", E6).
  Future<OpResult> cancelPlan({required String planId, required int version});

  /// `restore_plan` ("Ripristina il piano", E6): the free instalments take
  /// the classification of the plan.
  Future<PlanResult> restorePlan({
    required String planId,
    required int version,
  });

  /// The funding account of a PayPal account (I13), or none. A refusal
  /// (`funding_account_not_valid`) comes as an outcome.
  Future<OpResult> setFundingAccount({
    required String accountId,
    String? fundingAccountId,
  });

  /// `save_advance` (E4): [advance] as the function reads it. The version
  /// is the one of the line of the advance.
  Future<OpResult> saveAdvance(Map<String, Object?> advance);

  /// `clear_advance` ("Non rimborsabile", E4).
  Future<OpResult> clearAdvance({required String lineId, required int version});

  /// `link_refund` (E5.3): [amountCents] of the line [lineId] are a refund
  /// of [advanceId]. Less than the line, the refund is the new line
  /// [refundLineId], and [rest] (`category_id`, `shares`, `tag_ids`) makes
  /// what is left an income; without it the rest stays as it was.
  Future<OpResult> linkRefund({
    required String lineId,
    required int version,
    required String advanceId,
    required int amountCents,
    String? refundLineId,
    Map<String, Object?>? rest,
  });

  /// `cancel_refund` ("Annulla il rimborso", E1.11).
  Future<OpResult> cancelRefund({required String lineId, required int version});

  /// `save_cash_refund` ("Ricevuto in contanti", C3): the movement [id],
  /// made on the device, on the own cash. The same id twice is one refund.
  Future<OpResult> saveCashRefund({
    required String id,
    required String advanceId,
    required int amountCents,
    required String date,
  });

  /// `write_off_advance` ("Trasforma in spesa", C3): [version] is the one
  /// of the advance; [expenseLineId] the new line when it has refunds.
  Future<OpResult> writeOffAdvance({
    required String advanceId,
    required int version,
    required String categoryId,
    required String expenseLineId,
  });

  /// `set_debt_contact` (E1): another person paid the expense; [version] is
  /// the one of the debt.
  Future<OpResult> setDebtContact({
    required String debtId,
    required int version,
    required String contactId,
  });

  /// `waive_debt` ("Non devo più restituirli", C3): [version] is the one of
  /// the debt.
  Future<OpResult> waiveDebt({required String debtId, required int version});

  /// `link_repayment` (E5.3): [amountCents] of the outflow [lineId] give
  /// money back for [debtId]. Less than the line, the repayment is the new
  /// line [repaymentLineId], and [rest] makes what is left an expense, as in
  /// [linkRefund].
  Future<OpResult> linkRepayment({
    required String lineId,
    required int version,
    required String debtId,
    required int amountCents,
    String? repaymentLineId,
    Map<String, Object?>? rest,
  });

  /// `cancel_repayment` ("Annulla la restituzione", E1.11).
  Future<OpResult> cancelRepayment({
    required String lineId,
    required int version,
  });

  /// `save_cash_repayment` ("Pagato in contanti", C3): the movement [id],
  /// made on the device, on the own cash. The same id twice is one.
  Future<OpResult> saveCashRepayment({
    required String id,
    required String debtId,
    required int amountCents,
    required String date,
  });

  /// `settle_person` ("Pareggia"): [settlement] as the function reads it.
  Future<OpResult> settlePerson(Map<String, Object?> settlement);

  /// `cancel_person_settlement` ("Annulla il pareggio").
  Future<OpResult> cancelPersonSettlement(String settlementId);

  /// `move_debts` (I8): the debts to the person [from] go to [to].
  Future<void> moveDebts({required String from, required String to});

  /// Changes a person of the own address book (I8).
  Future<void> updateContact(String id, {String? name, bool? archived});

  /// The advances of the person [from] go to [to] with its name (I8); the
  /// same person twice updates the name copied on them.
  Future<void> moveAdvances({required String from, required String to});

  /// Inserts a person of the own address book, with the id made on the
  /// device.
  Future<void> insertContact({
    required String id,
    required String householdId,
    required String ownerMemberId,
    required String name,
  });

  /// Inserts a category with the id made on the device. Throws
  /// [DuplicateNameException] when the name is already used.
  Future<void> insertCategory({
    required String id,
    required String householdId,
    required String name,
    required String kind,
    required String scope,
    String? parentId,
    String? ownerMemberId,
  });

  /// Makes a personal category shared. Throws [DuplicateNameException] when
  /// a shared one has the same name.
  Future<void> shareCategory(String id);

  /// Changes a category (I6): its name, its macro, the 730 of the new
  /// classifications, or personal to shared. Throws
  /// [DuplicateNameException] when a shared one has the name.
  Future<void> updateCategory(
    String id, {
    String? name,
    String? parentId,
    bool? deductible,
    bool share = false,
  });

  /// `archive_category` (I6): with its subcategories, or back. Throws
  /// [DuplicateNameException] when a shared one took the name meanwhile.
  Future<void> archiveCategory(String id, {required bool archived});

  /// `merge_categories` (I6): the lines of [from] go to [into], and [from]
  /// is archived.
  Future<void> mergeCategories({required String from, required String into});

  /// Changes a tag (I7): its name, archived or not, or personal to shared.
  /// Throws [DuplicateNameException] when a shared one has the name.
  Future<void> updateTag(
    String id, {
    String? name,
    bool? archived,
    bool share = false,
  });

  /// `merge_tags` (I7): the lines of [from] take [into], and [from] is
  /// archived.
  Future<void> mergeTags({required String from, required String into});

  /// Inserts a tag with the id made on the device. Throws
  /// [DuplicateNameException] when the name is already used.
  Future<void> insertTag({
    required String id,
    required String householdId,
    required String name,
    required String scope,
    String? ownerMemberId,
  });
}

/// The writes of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
ClassificationRemote classificationRemote(Ref ref) => throw StateError(
  'classificationRemoteProvider must be overridden at startup',
);
