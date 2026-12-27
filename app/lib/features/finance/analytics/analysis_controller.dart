import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
// The AsyncError here is the one of dart:async, of the parallel reads.
import 'package:riverpod_annotation/riverpod_annotation.dart' hide AsyncError;

part 'analysis_controller.g.dart';

/// "Comune" or "Personale" (`docs/spec/analisi.md`, G1).
enum AnalysisView { shared, personal }

/// "Importo intero" or "La mia parte", only in "Comune" (G1.3).
enum AnalysisPart { whole, own }

/// What the Analysis shows and how fresh it is.
@immutable
class AnalysisState {
  const new({
    required this.period,
    this.view = AnalysisView.shared,
    this.part = AnalysisPart.whole,
    this.freshness = HubFreshness.loading,
    this.overview,
    this.numbers,
  });

  final AnalysisPeriod period;

  /// The view chosen; with one member [shownView] is always "Personale".
  final AnalysisView view;
  final AnalysisPart part;

  /// [HubFreshness.offline] without network, [HubFreshness.notUpdated] after
  /// an error of the server, with or without numbers to show.
  final HubFreshness freshness;

  /// Null until it is read.
  final AnalysisOverview? overview;

  /// The numbers of [period]; null when it was never read.
  final AnalysisNumbers? numbers;

  AnalysisView get shownView =>
      (overview?.alone ?? false) ? AnalysisView.personal : view;

  /// The spending of the view and of the part chosen.
  AnalysisSpending? get spending => switch ((shownView, part)) {
    (AnalysisView.personal, _) => numbers?.personal,
    (AnalysisView.shared, AnalysisPart.whole) => numbers?.whole,
    (AnalysisView.shared, AnalysisPart.own) => numbers?.own,
  };

  /// Whether the amounts are the own part: always in "Personale".
  bool get ownPart =>
      shownView == AnalysisView.personal || part == AnalysisPart.own;

  AnalysisState copyWith({
    AnalysisPeriod? period,
    AnalysisView? view,
    AnalysisPart? part,
    HubFreshness? freshness,
    AnalysisOverview? overview,
    AnalysisNumbers? Function()? numbers,
  }) => AnalysisState(
    period: period ?? this.period,
    view: view ?? this.view,
    part: part ?? this.part,
    freshness: freshness ?? this.freshness,
    overview: overview ?? this.overview,
    numbers: numbers == null ? this.numbers : numbers(),
  );
}

/// The failure behind an [error] of two parallel reads.
Object causeOfParallel(Object error) => error is ParallelWaitError
    ? switch (error.errors) {
        (final AsyncError first, _) => first.error,
        (_, final AsyncError second) => second.error,
        _ => error,
      }
    : error;

/// Reads the numbers of the Analysis when it opens or comes back on top
/// ([refresh]), when the period changes, after a manual sync and when the
/// app comes back to the foreground; never at intervals.
///
/// The periods read stay in memory and, as a snapshot, in the cache of the
/// finances of the account: without network a period already opened shows
/// its last numbers.
@Riverpod(keepAlive: true)
class AnalysisController extends _$AnalysisController {
  /// Longest wait for the numbers, as for the hub.
  static const Duration readTimeout = HubController.readTimeout;

  /// Periods kept in the snapshot, the last ones read.
  static const maxPeriods = 24;

  /// Key of the part chosen, on the device: `whole` or `own`.
  static const partKey = 'analysis.part';

  /// The numbers of the periods read, by [AnalysisPeriod.key], the last one
  /// read at the end.
  final _periods = <String, AnalysisNumbers>{};

  String? _userId;
  int _read = 0;

  /// Whether the screen was opened: only then the numbers are worth a read
  /// when the app comes back.
  bool _opened = false;

  /// The snapshot is read once for each account.
  Future<AnalysisOverview?>? _restored;

  @override
  AnalysisState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) _forget();
    }

    auth.hasSession.addListener(onSession);
    final lifecycle = AppLifecycleListener(
      onShow: () {
        if (_opened) unawaited(refresh());
      },
    );
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      lifecycle.dispose();
      _read++;
    });
    unawaited(_readPart());
    return AnalysisState(period: _currentMonth());
  }

  AnalysisPeriod _currentMonth() =>
      AnalysisPeriod.month(ref.read(wallClockProvider)());

  /// The screen opens: on the month of [day], when it is over, or on the
  /// current one.
  Future<void> open([DateTime? day]) {
    _opened = true;
    final current = _currentMonth();
    final month = day == null ? current : AnalysisPeriod.month(day);
    return choosePeriod(month.from.isAfter(current.from) ? current : month);
  }

  Future<void> choosePeriod(AnalysisPeriod period) {
    final numbers = _periods[period.key];
    state = state.copyWith(
      period: period,
      numbers: () => numbers,
      freshness: numbers == null ? HubFreshness.loading : state.freshness,
    );
    return refresh();
  }

  void chooseView(AnalysisView view) => state = state.copyWith(view: view);

  /// Chooses the part, and keeps it on the device.
  void choosePart(AnalysisPart part) {
    state = state.copyWith(part: part);
    unawaited(_writePart(part));
  }

  /// Reads the numbers again. What [state] has stays until then.
  Future<void> refresh() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (_userId != null && userId != _userId) _forget();
    _userId = userId;
    final read = ++_read;
    final period = state.period;
    final repository = ref.read(analysisRepositoryProvider);
    final now = ref.read(wallClockProvider)();
    try {
      final (overview, numbers) = await (
        repository.readOverview(now),
        repository.readNumbers(period.from, period.to, now),
      ).wait.timeout(readTimeout);
      if (userId != _userId) return;
      _keep(period.key, numbers);
      unawaited(_saveSnapshot(overview));
      if (read != _read) return;
      state = state.copyWith(
        freshness: HubFreshness.fresh,
        overview: overview,
        numbers: () => numbers,
      );
    } on Object catch (error) {
      final cause = causeOfParallel(error);
      developer.log('read failed: ${remoteErrorCode(cause)}', name: 'analysis');
      if (read != _read) return;
      final saved = await (_restored ??= _readSnapshot());
      if (read != _read) return;
      // A wrong answer is an answer: only a missing one is "offline".
      final answered =
          cause is Error || RemoteFailure.of(cause) == RemoteFailure.server;
      state = state.copyWith(
        freshness: answered ? HubFreshness.notUpdated : HubFreshness.offline,
        overview: state.overview ?? saved,
        numbers: () => _periods[period.key],
      );
    }
  }

  /// The overview for who does not open the Analysis, as the menu of E1: the
  /// saved one, or a read. Without either it stays null.
  Future<void> ensureOverview() async {
    if (state.overview != null) return;
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (_userId != null && userId != _userId) _forget();
    _userId = userId;
    try {
      final overview =
          await (_restored ??= _readSnapshot()) ??
          await ref
              .read(analysisRepositoryProvider)
              .readOverview(ref.read(wallClockProvider)())
              .timeout(readTimeout);
      if (userId != _userId || state.overview != null) return;
      state = state.copyWith(overview: overview);
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'analysis');
    }
  }

  /// What the member said of [counterparty]; null when they said nothing.
  bool? choiceOf(String counterparty) =>
      state.overview?.choices[counterpartyKey(counterparty)];

  /// Says whether [counterparty] is recurring; null goes back to the
  /// automatic rule. It throws when it is not saved.
  Future<void> setRecurring(
    String counterparty, {
    required bool? recurring,
  }) async {
    await ref
        .read(analysisRepositoryProvider)
        .setRecurring(counterparty, recurring: recurring)
        .timeout(readTimeout);
    if (state.overview != null) await refresh();
  }

  void _keep(String key, AnalysisNumbers numbers) {
    _periods
      ..remove(key)
      ..[key] = numbers;
    while (_periods.length > maxPeriods) {
      _periods.remove(_periods.keys.first);
    }
  }

  Future<void> _saveSnapshot(AnalysisOverview overview) async {
    try {
      // The periods of the last time stay, under the ones read now.
      await (_restored ??= _readSnapshot());
      await ref
          .read(financeControllerProvider.notifier)
          .saveAnalysis(
            jsonEncode({
              'overview': overview.toJson(),
              'periods': {
                for (final MapEntry(:key, :value) in _periods.entries)
                  key: value.toJson(),
              },
            }),
          );
    } on Object catch (error) {
      developer.log('save failed: ${error.runtimeType}', name: 'analysis');
    }
  }

  /// Puts the periods of the snapshot under the ones read, and returns its
  /// overview.
  Future<AnalysisOverview?> _readSnapshot() async {
    final userId = _userId;
    try {
      final json = await ref
          .read(financeControllerProvider.notifier)
          .readAnalysis();
      if (json == null || userId != _userId) return null;
      final saved = jsonDecode(json) as Map<String, Object?>;
      final overview = AnalysisOverview.fromJson(
        saved['overview']! as Map<String, Object?>,
      );
      final read = {..._periods};
      _periods.clear();
      for (final MapEntry(:key, :value)
          in (saved['periods']! as Map<String, Object?>).entries) {
        _keep(key, AnalysisNumbers.fromJson(value! as Map<String, Object?>));
      }
      read.forEach(_keep);
      return overview;
    } on Object catch (error) {
      developer.log('snapshot failed: ${error.runtimeType}', name: 'analysis');
      return null;
    }
  }

  Future<void> _readPart() async {
    try {
      final saved = await ref.read(localStoreProvider).read(partKey);
      if (saved == AnalysisPart.own.name) {
        state = state.copyWith(part: AnalysisPart.own);
      }
    } on Object catch (error) {
      developer.log('part failed: ${error.runtimeType}', name: 'analysis');
    }
  }

  Future<void> _writePart(AnalysisPart part) async {
    try {
      await ref.read(localStoreProvider).write(partKey, part.name);
    } on Object catch (error) {
      developer.log('part failed: ${error.runtimeType}', name: 'analysis');
    }
  }

  void _forget() {
    _read++;
    _userId = null;
    _restored = null;
    _periods.clear();
    state = AnalysisState(period: _currentMonth(), part: state.part);
  }
}
