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

  /// Inserts a category with the id made on the device. Throws
  /// [DuplicateNameException] when the name is already used.
  Future<void> insertCategory({
    required String id,
    required String householdId,
    required String parentId,
    required String name,
    required String kind,
    required String scope,
    String? ownerMemberId,
  });

  /// Makes a personal category shared. Throws [DuplicateNameException] when
  /// a shared one has the same name.
  Future<void> shareCategory(String id);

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
