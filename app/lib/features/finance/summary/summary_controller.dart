import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'summary_controller.g.dart';

/// The numbers of the Summary and how fresh they are, as for the hub.
@immutable
class SummaryState {
  const new({this.freshness = HubFreshness.loading, this.data, this.readAt});

  final HubFreshness freshness;

  /// The last numbers read; null when none were.
  final SummaryData? data;

  /// When [data] was read, by the clock of the device.
  final DateTime? readAt;

  /// Whether the writes (C5, C6, "Contanti nel portafoglio") can go: not
  /// without network (`docs/spec/riepilogo-saldi.md`, section 0).
  bool get online => freshness != HubFreshness.offline;
}

/// Reads the numbers of Riepilogo, Saldi and the member detail when one of
/// them opens or comes back on top ([refresh]), after a manual sync, and
/// when the app comes back to the foreground; never at intervals.
///
/// The last numbers read are saved as a snapshot in the cache of the
/// finances of the account: without network and without numbers in memory
/// the screens show the snapshot, with the chip "Offline".
@Riverpod(keepAlive: true)
class SummaryController extends _$SummaryController {
  /// Longest wait for the numbers, as for the hub.
  static const Duration readTimeout = HubController.readTimeout;

  String? _userId;
  int _read = 0;
  int _shown = 0;

  @override
  SummaryState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) _forget();
    }

    auth.hasSession.addListener(onSession);
    final lifecycle = AppLifecycleListener(
      onShow: () {
        if (state.data != null) unawaited(refresh());
      },
    );
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      lifecycle.dispose();
      _shown = ++_read;
    });
    return const SummaryState();
  }

  /// Reads the numbers. What [state] has stays until then.
  Future<void> refresh() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (userId != _userId) _forget();
    _userId = userId;
    final read = ++_read;
    final now = ref.read(wallClockProvider);
    try {
      final data = await ref
          .read(summaryRepositoryProvider)
          .readSummary(now())
          .timeout(readTimeout);
      if (read <= _shown) return;
      _shown = read;
      final readAt = now();
      state = SummaryState(
        freshness: HubFreshness.fresh,
        data: data,
        readAt: readAt,
      );
      unawaited(_saveSnapshot(data, readAt));
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'summary');
      if (read != _read) return;
      var data = state.data;
      var readAt = state.readAt;
      if (data == null) {
        final saved = await _readSnapshot();
        if (read != _read) return;
        if (saved != null) (data, readAt) = saved;
      }
      // A wrong answer is an answer: only a missing one is "offline".
      final answered =
          error is Error || RemoteFailure.of(error) == RemoteFailure.server;
      state = SummaryState(
        freshness: data == null || answered
            ? HubFreshness.notUpdated
            : HubFreshness.offline,
        data: data,
        readAt: readAt,
      );
    }
  }

  Future<void> _saveSnapshot(SummaryData data, DateTime readAt) async {
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .saveSummary(
            jsonEncode({
              'read_at': readAt.toIso8601String(),
              'data': data.toJson(),
            }),
            unclassified: data.unclassified,
          );
    } on Object catch (error) {
      developer.log('save failed: ${error.runtimeType}', name: 'summary');
    }
  }

  Future<(SummaryData, DateTime)?> _readSnapshot() async {
    try {
      final json = await ref
          .read(financeControllerProvider.notifier)
          .readSummary();
      if (json == null) return null;
      final saved = jsonDecode(json) as Map<String, Object?>;
      return (
        SummaryData.fromJson(saved['data']! as Map<String, Object?>),
        DateTime.parse(saved['read_at']! as String),
      );
    } on Object catch (error) {
      developer.log('snapshot failed: ${error.runtimeType}', name: 'summary');
      return null;
    }
  }

  void _forget() {
    _shown = ++_read;
    _userId = null;
    state = const SummaryState();
  }
}
