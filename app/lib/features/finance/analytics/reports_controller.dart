import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_controller.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reports_controller.g.dart';

/// What the reports show (`docs/spec/analisi.md`, G2) and how fresh it is.
@immutable
class ReportsState {
  const new({
    this.freshness = HubFreshness.loading,
    this.tags,
    this.deductions = const {},
  });

  /// [HubFreshness.offline] without network, [HubFreshness.notUpdated] after
  /// an error of the server, with or without numbers to show.
  final HubFreshness freshness;

  /// Null until they are read.
  final List<TagSpending>? tags;

  /// The expenses for the 730 by year; a year never read is not there.
  final Map<int, List<Deduction>> deductions;

  /// The tag of an id; null when it is not known.
  TagSpending? tag(String id) =>
      tags?.where((tag) => tag.tagId == id).firstOrNull;
}

/// Reads the reports when one of their screens opens. What was read stays in
/// memory and, as a snapshot, in the cache of the finances of the account.
@Riverpod(keepAlive: true)
class ReportsController extends _$ReportsController {
  static const Duration readTimeout = AnalysisController.readTimeout;

  String? _userId;
  int _read = 0;

  /// The snapshot is read once for each account.
  Future<ReportsState?>? _restored;

  @override
  ReportsState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) _forget();
    }

    auth.hasSession.addListener(onSession);
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      _read++;
    });
    return const ReportsState();
  }

  /// Reads the tags and the expenses for the 730 of [year]. What [state] has
  /// stays until then.
  Future<void> read(int year) async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (_userId != null && userId != _userId) _forget();
    _userId = userId;
    final read = ++_read;
    // The members, for who paid.
    final members = ref
        .read(analysisControllerProvider.notifier)
        .ensureOverview();
    final repository = ref.read(reportsRepositoryProvider);
    try {
      final (tags, deductions) = await (
        repository.readTags(),
        repository.readDeductions(year),
      ).wait.timeout(readTimeout);
      await members;
      // The years of the last time stay, under the ones read now.
      final saved = await (_restored ??= _saved());
      if (userId != _userId) return;
      // A year asked for in the meantime is still on its way.
      state = ReportsState(
        freshness: read == _read ? HubFreshness.fresh : state.freshness,
        tags: tags,
        deductions: {
          ...?saved?.deductions,
          ...state.deductions,
          year: deductions,
        },
      );
      unawaited(_save());
    } on Object catch (error) {
      final cause = causeOfParallel(error);
      developer.log('read failed: ${remoteErrorCode(cause)}', name: 'reports');
      if (read != _read) return;
      final saved = await (_restored ??= _saved());
      if (read != _read) return;
      state = ReportsState(
        freshness:
            cause is Error || RemoteFailure.of(cause) == RemoteFailure.server
            ? HubFreshness.notUpdated
            : HubFreshness.offline,
        tags: state.tags ?? saved?.tags,
        deductions: {...?saved?.deductions, ...state.deductions},
      );
    }
  }

  Future<void> _save() async {
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .saveReports(
            jsonEncode({
              'tags': [for (final tag in state.tags!) tag.toJson()],
              'deductions': {
                for (final MapEntry(:key, :value) in state.deductions.entries)
                  '$key': [for (final row in value) row.toJson()],
              },
            }),
          );
    } on Object catch (error) {
      developer.log('save failed: ${error.runtimeType}', name: 'reports');
    }
  }

  Future<ReportsState?> _saved() async {
    try {
      final json = await ref
          .read(financeControllerProvider.notifier)
          .readReports();
      if (json == null) return null;
      final saved = jsonDecode(json) as Map<String, Object?>;
      return ReportsState(
        tags: [
          for (final tag in saved['tags']! as List<Object?>)
            TagSpending.fromJson(tag! as Map<String, Object?>),
        ],
        deductions: {
          for (final MapEntry(:key, :value)
              in (saved['deductions']! as Map<String, Object?>).entries)
            int.parse(key): [
              for (final row in value! as List<Object?>)
                Deduction.fromJson(row! as Map<String, Object?>),
            ],
        },
      );
    } on Object catch (error) {
      developer.log('snapshot failed: ${error.runtimeType}', name: 'reports');
      return null;
    }
  }

  void _forget() {
    _read++;
    _userId = null;
    _restored = null;
    state = const ReportsState();
  }
}
