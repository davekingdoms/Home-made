import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/features/finance/history/history_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'history_controller.g.dart';

/// The lines read in this session and the period the charts show.
@immutable
class HistoryState {
  const new({this.lines = const {}, this.period = HistoryPeriod.quarter});

  final Map<HistoryKey, HistoryLine> lines;
  final HistoryPeriod period;

  /// The line of [kind], and of [id], when it is long enough for a chart.
  HistoryLine? chart(HistoryKind kind, [String? id]) =>
      switch (lines[(kind: kind, id: id)]) {
        final line? when line.enough => line,
        _ => null,
      };
}

/// Reads the lines when the screens read their numbers. They stay in memory
/// only: without network there is the last one read, or no chart. A line
/// that cannot be read is never an error of its screen.
@Riverpod(keepAlive: true)
class HistoryController extends _$HistoryController {
  /// Longest wait, as for the hub.
  static const Duration readTimeout = HubController.readTimeout;

  /// Key of the period chosen, on the device: the name of a [HistoryPeriod].
  static const periodKey = 'history.period';

  /// Grows at each read of a line, or of the totals (null): an older answer
  /// never replaces a newer one.
  final _reads = <HistoryKey?, int>{};
  int _session = 0;
  bool _chosen = false;

  @override
  HistoryState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (auth.hasSession.value) return;
      _session++;
      state = HistoryState(period: state.period);
    }

    auth.hasSession.addListener(onSession);
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      _session++;
    });
    unawaited(_readPeriod());
    return const HistoryState();
  }

  Future<void> _readPeriod() async {
    final session = _session;
    try {
      final name = await ref.read(localStoreProvider).read(periodKey);
      final period = HistoryPeriod.values.asNameMap()[name];
      if (period == null || _chosen || session != _session) return;
      state = HistoryState(lines: state.lines, period: period);
    } on Object catch (error) {
      developer.log('period: ${error.runtimeType}', name: 'history');
    }
  }

  /// Chooses the period of every chart, and keeps it on the device.
  Future<void> choosePeriod(HistoryPeriod period) async {
    _chosen = true;
    state = HistoryState(lines: state.lines, period: period);
    try {
      await ref.read(localStoreProvider).write(periodKey, period.name);
    } on Object catch (error) {
      developer.log('period: ${error.runtimeType}', name: 'history');
    }
  }

  /// Reads the three totals of H1.
  Future<void> refreshTotals() => _refresh(null, (repository, today) async {
    final totals = await repository.readTotals(today);
    return {
      for (final kind in HistoryKind.values)
        if (kind.total != null) (kind: kind, id: null): totals[kind],
    };
  });

  /// Reads the line of an account, an investment or a piggy bank.
  Future<void> refresh(HistoryKind kind, String id) {
    final key = (kind: kind, id: id);
    return _refresh(
      key,
      (repository, today) async => {
        key: await repository.read(kind, id, today),
      },
    );
  }

  Future<void> _refresh(
    HistoryKey? key,
    Future<Map<HistoryKey, HistoryLine?>> Function(
      HistoryRepository repository,
      DateTime today,
    )
    read,
  ) async {
    final session = _session;
    final number = _reads.update(key, (count) => count + 1, ifAbsent: () => 1);
    try {
      final today = dateOnly(ref.read(wallClockProvider)());
      final found = await read(
        ref.read(historyRepositoryProvider),
        today,
      ).timeout(readTimeout);
      if (session != _session || _reads[key] != number) return;
      state = HistoryState(
        period: state.period,
        lines: {
          for (final MapEntry(:key, :value) in state.lines.entries)
            if (!found.containsKey(key)) key: value,
          for (final MapEntry(:key, :value) in found.entries) key: ?value,
        },
      );
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'history');
    }
  }
}
