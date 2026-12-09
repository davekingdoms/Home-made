import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hub_controller.g.dart';

/// How fresh the numbers of the hub are.
enum HubFreshness {
  /// The first read has not ended yet.
  loading,

  /// The last read went well.
  fresh,

  /// No network: the numbers are the ones of the last read.
  offline,

  /// Supabase answered with an error, or there is no number to show.
  notUpdated,
}

/// The numbers of the hub and how fresh they are.
@immutable
class HubState {
  const new({
    this.freshness = HubFreshness.loading,
    this.data,
    this.readAt,
    this.deviceSecure,
  });

  final HubFreshness freshness;

  /// The last numbers read; null when none were.
  final HubData? data;

  /// When [data] was read, by the clock of the device.
  final DateTime? readAt;

  /// Whether the device has a secure screen lock, as the last check said;
  /// null before the first answer.
  final bool? deviceSecure;
}

/// Reads the numbers of the hub, and checks the screen lock of the device,
/// when the hub opens or another screen gives way to it ([refresh]), and
/// when the app comes back to the foreground; never at intervals.
///
/// The last numbers read are saved as a snapshot in the cache of the
/// finances of the account (`docs/spec/movimenti.md`, section 1): without
/// network and without numbers in memory the hub shows the snapshot.
@Riverpod(keepAlive: true)
class HubController extends _$HubController {
  /// Longest wait for the numbers, as for the state of the account.
  static const readTimeout = Duration(seconds: 8);

  /// Account of the numbers of [state].
  String? _userId;

  /// The last read started: only its failure counts.
  int _read = 0;

  /// The last read whose numbers are shown, or could be: the older ones are
  /// ignored when they end.
  int _shown = 0;

  /// The last check of the screen lock: the older ones are ignored.
  int _lockCheck = 0;

  @override
  HubState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) _forget();
    }

    auth.hasSession.addListener(onSession);
    final lifecycle = AppLifecycleListener(onShow: () => unawaited(refresh()));
    ref.onDispose(() {
      auth.hasSession.removeListener(onSession);
      lifecycle.dispose();
      _shown = ++_read;
      _lockCheck++;
    });
    return const HubState();
  }

  /// Reads the numbers and checks the screen lock again. What [state] has
  /// stays until then.
  Future<void> refresh() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (userId != _userId) _forget();
    _userId = userId;
    unawaited(_checkLock());
    final read = ++_read;
    final now = ref.read(wallClockProvider);
    try {
      final data = await ref
          .read(hubRepositoryProvider)
          .readHub(now())
          .timeout(readTimeout);
      if (read <= _shown) return;
      _shown = read;
      final readAt = now();
      state = HubState(
        freshness: HubFreshness.fresh,
        data: data,
        readAt: readAt,
        deviceSecure: state.deviceSecure,
      );
      unawaited(_saveSnapshot(data, readAt));
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'hub');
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
      state = HubState(
        freshness: data == null || answered
            ? HubFreshness.notUpdated
            : HubFreshness.offline,
        data: data,
        readAt: readAt,
        deviceSecure: state.deviceSecure,
      );
    }
  }

  /// Saves [data] in the cache of the finances; a failure only goes to the
  /// log.
  Future<void> _saveSnapshot(HubData data, DateTime readAt) async {
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .saveHub(
            jsonEncode({
              'read_at': readAt.toIso8601String(),
              'data': data.toJson(),
            }),
            unclassified: data.unclassified,
          );
    } on Object catch (error) {
      developer.log('save failed: ${error.runtimeType}', name: 'hub');
    }
  }

  /// The snapshot saved in the cache of the finances, with its time; null
  /// without one.
  Future<(HubData, DateTime)?> _readSnapshot() async {
    try {
      final json = await ref.read(financeControllerProvider.notifier).readHub();
      if (json == null) return null;
      final saved = jsonDecode(json) as Map<String, Object?>;
      return (
        HubData.fromJson(saved['data']! as Map<String, Object?>),
        DateTime.parse(saved['read_at']! as String),
      );
    } on Object catch (error) {
      developer.log('snapshot failed: ${error.runtimeType}', name: 'hub');
      return null;
    }
  }

  Future<void> _checkLock() async {
    final check = ++_lockCheck;
    final secure = await ref.read(deviceLockProvider).isSecure();
    if (check != _lockCheck || secure == state.deviceSecure) return;
    state = HubState(
      freshness: state.freshness,
      data: state.data,
      readAt: state.readAt,
      deviceSecure: secure,
    );
  }

  /// Drops the numbers of the account.
  void _forget() {
    _shown = ++_read;
    _lockCheck++;
    _userId = null;
    state = const HubState();
  }
}
