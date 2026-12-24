import 'dart:async';
import 'dart:developer' as developer;

import 'package:homemade/core/push/push_messaging.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/device/device_registry.dart';
import 'package:homemade/features/device/device_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_registration.g.dart';

/// Keeps the address of this device on the server (`docs/spec/notifiche.md`,
/// section 5): the one of Firebase while Android lets the app show
/// notifications, none otherwise. The state is that permission; null until
/// it is known, and in a build without notifications.
///
/// Nothing here throws, and the logs carry only the step and the code.
@Riverpod(keepAlive: true)
class PushRegistration extends _$PushRegistration {
  /// Key in the [LocalStore]: the permission was asked on its own once.
  static const askedKey = 'notifications.asked';

  /// Key in the [LocalStore]: the registration has still to end after
  /// "Esci", which had no network.
  static const leavingKey = 'notifications.leaving';

  /// The address of this installation, once Firebase gives it.
  String? _address;

  /// What the server has, as sent since the app started: device and address.
  (String, String?)? _sent;

  /// The account whose device is registered; null after "Esci".
  String? _userId;

  /// The end of the registration still running, if any.
  Future<void>? _leaving;

  bool _running = false;
  bool _again = false;

  @override
  bool? build() {
    final push = ref.watch(pushMessagingProvider);
    StreamSubscription<String>? addresses;
    unawaited(
      push.start().then((started) {
        if (started && ref.mounted) {
          unawaited(retryLeave());
          addresses = push.addresses.listen((address) {
            // Without an account it is an old one, given again.
            if (_userId == null) return;
            _address = address;
            unawaited(_sync());
          });
        }
      }),
    );
    ref.onDispose(() => unawaited(addresses?.cancel()));
    return null;
  }

  /// The hub is open with the account [userId]: the permission is asked the
  /// first time, then the address goes to the server. Called again when the
  /// app comes back: the permission may have changed in the settings.
  Future<void> enter(String userId) async {
    if (!await ref.read(pushMessagingProvider).start()) return;
    // The end of a registration must not reach the next one.
    await _leaving;
    final store = ref.read(localStoreProvider);
    await store.remove(leavingKey);
    _userId = userId;
    if (await store.read(askedKey) == null) {
      await store.write(askedKey, 'true');
      await ref.read(pushMessagingProvider).askPermission();
    }
    await _sync();
  }

  /// Asks for the permission again, from I11.
  Future<PushPermission> ask() async {
    final push = ref.read(pushMessagingProvider);
    if (!await push.start()) return PushPermission.denied;
    final permission = await push.askPermission();
    await _sync();
    return permission;
  }

  /// After "Esci": the row of the device is gone, and the registration ends.
  Future<void> leave() async {
    if (_userId == null) return;
    _userId = null;
    _sent = null;
    _address = null;
    await ref.read(localStoreProvider).write(leavingKey, 'true');
    await retryLeave();
  }

  /// Ends the registration left by an "Esci" without network, if any: at
  /// the start and when the app comes back.
  Future<void> retryLeave() =>
      _leaving ??= _endRegistration().whenComplete(() => _leaving = null);

  Future<void> _endRegistration() async {
    final store = ref.read(localStoreProvider);
    if (await store.read(leavingKey) == null) return;
    final push = ref.read(pushMessagingProvider);
    if (!await push.start() || !await push.unregister()) return;
    await store.remove(leavingKey);
  }

  Future<void> _sync() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _send();
      } while (_again);
    } on Object catch (error) {
      // Tried again when the hub opens or the app comes back.
      developer.log(
        'address failed: ${remoteErrorCode(error)}',
        name: 'notifications',
      );
    } finally {
      _running = false;
    }
  }

  Future<void> _send() async {
    final push = ref.read(pushMessagingProvider);
    final allowed = await push.permission() == PushPermission.allowed;
    if (!ref.mounted) return;
    state = allowed;
    final userId = _userId;
    if (userId == null) return;
    final address = allowed ? _address : null;
    if (allowed && address == null) {
      // It comes from the stream, which starts this again.
      await push.register();
      return;
    }
    final devices = ref.read(deviceRegistryProvider);
    await devices.sync(userId);
    final device = await devices.identity();
    if (device == null || !device.registered || device.userId != userId) {
      return;
    }
    if (_sent == (device.id, address) || userId != _userId) return;
    await ref.read(deviceRepositoryProvider).setAddress(device.id, address);
    if (userId == _userId) _sent = (device.id, address);
  }
}
