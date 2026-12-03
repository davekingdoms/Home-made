import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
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
  const new({this.freshness = HubFreshness.loading, this.data, this.readAt});

  final HubFreshness freshness;

  /// The last numbers read; null when none were.
  final HubData? data;

  /// When [data] was read, by the clock of the device.
  final DateTime? readAt;
}

/// Reads the numbers of the hub when it opens or another screen gives way
/// to it ([refresh]), and when the app comes back to the foreground; never
/// at intervals.
///
/// The last numbers stay in memory only, for the account they are of:
/// nothing about the finances is saved on the device.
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
    });
    return const HubState();
  }

  /// Reads the numbers again. The ones of [state] stay until then.
  Future<void> refresh() async {
    final userId = ref.read(authRepositoryProvider).currentUser?.id;
    if (userId == null) return;
    if (userId != _userId) _forget();
    _userId = userId;
    final read = ++_read;
    final now = ref.read(wallClockProvider);
    try {
      final data = await ref
          .read(hubRepositoryProvider)
          .readHub(dateOnly(now()))
          .timeout(readTimeout);
      if (read <= _shown) return;
      _shown = read;
      state = HubState(
        freshness: HubFreshness.fresh,
        data: data,
        readAt: now(),
      );
    } on Object catch (error) {
      developer.log('read failed: ${remoteErrorCode(error)}', name: 'hub');
      if (read != _read) return;
      final data = state.data;
      // A wrong answer is an answer: only a missing one is "offline".
      final answered =
          error is Error || RemoteFailure.of(error) == RemoteFailure.server;
      state = HubState(
        freshness: data == null || answered
            ? HubFreshness.notUpdated
            : HubFreshness.offline,
        data: data,
        readAt: state.readAt,
      );
    }
  }

  /// Drops the numbers of the account.
  void _forget() {
    _shown = ++_read;
    _userId = null;
    state = const HubState();
  }
}
