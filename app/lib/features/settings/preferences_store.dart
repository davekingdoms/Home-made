import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/features/device/device_registry.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_repository.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'preferences_store.g.dart';

/// The preferences of the signed-in user (`docs/spec/schema.md`): the ones
/// of the account with the ones of this device over them.
///
/// A choice holds at once, in memory and in the copy of the account on this
/// device, then goes to the account. Without an answer it stays in the copy
/// and is sent again when the app comes back and at the next start: the last
/// choice on this device wins. Nothing here throws, and the logs carry only
/// the step and the code.
class PreferencesStore extends ChangeNotifier
    implements ValueListenable<Preferences> {
  new({required this._remote, required this._store, required this._devices});

  /// Longest wait for an answer, as for the state of the account.
  static const timeout = Duration(seconds: 8);

  /// Key of the copy of the account [userId] in the [LocalStore].
  static String storeKey(String userId) => 'preferences.account.$userId';

  final PreferencesRepository _remote;
  final LocalStore _store;
  final DeviceRegistry _devices;

  /// Account of the preferences; null without a session.
  String? _userId;

  /// The values read, with the ones of the device over the account.
  Map<String, String> _values = const {};

  /// The choices not sent yet.
  Map<String, String> _pending = const {};

  /// Whether the copy of [_userId] is read.
  bool _restored = false;

  /// Grows at every choice and every account: a read that started before it
  /// is dropped.
  int _changes = 0;

  bool _sending = false;
  bool _disposed = false;

  Preferences _value = const Preferences();

  @override
  Preferences get value => _value;

  /// Applies the copy of [userId] on this device, if it is not yet: at a
  /// cold start it comes before the first frame.
  Future<void> restore(String userId) async {
    if (userId == _userId && _restored) return;
    if (userId != _userId) _clear(userId);
    var values = const <String, String>{};
    var pending = const <String, String>{};
    try {
      final saved = await _store.read(storeKey(userId));
      if (saved != null) {
        if (jsonDecode(saved) case {
          'values': final Map<String, Object?> savedValues,
          'pending': final Map<String, Object?> savedPending,
        }) {
          values = _known(savedValues);
          pending = _known(savedPending);
        }
      }
    } on Object catch (error) {
      _log('restore', error);
    }
    if (userId != _userId || _restored) return;
    _restored = true;
    // A choice made in the meantime is newer.
    _values = {...values, ..._values};
    _pending = {...pending, ..._pending};
    _publish();
  }

  /// The preferences of [userId]: the copy at once, then the ones of the
  /// server. It ends when they are read, or could not be.
  Future<void> load(String userId) async {
    await restore(userId);
    if (userId != _userId) return;
    final changes = _changes;
    final pending = _pending;
    // Not waited for: the choices left hold over what is read.
    unawaited(send());
    try {
      final (account, device) = await (
        _remote.readAccount(userId),
        _readDevice(userId),
      ).wait.timeout(timeout);
      if (changes != _changes) return;
      _values = _known({...?account?.values, ...device, ...pending});
      _publish();
      await _save();
    } on Object catch (error) {
      _log('read', error);
    }
  }

  /// Without a session the preferences are the default ones. The copy of the
  /// account stays.
  void forget() => _clear(null);

  void chooseHubLabels(HubHouseLabels labels) =>
      _choose(PreferenceKeys.hubLabels, labels.name);

  void choosePalette(AppPalette palette) =>
      _choose(PreferenceKeys.palette, palette.name);

  void chooseThemeMode(ThemeMode themeMode) =>
      _choose(PreferenceKeys.theme, themeMode.name);

  void chooseCategoryChart(CategoryChartKind kind) =>
      _choose(PreferenceKeys.categoryChart, kind.name);

  void chooseNotifications(NotificationGroup group, {required bool on}) =>
      _choose(group.key, on ? 'on' : 'off');

  /// Hides the item [item] of "Per iniziare" for the user.
  void dismissOnboarding(String item) {
    final items = {..._value.onboardingDismissed, item}.toList()..sort();
    _choose(PreferenceKeys.onboardingDismissed, items.join(','));
  }

  /// Sends the choices not sent yet, if any.
  Future<void> send() async {
    if (_sending) return;
    _sending = true;
    try {
      while (_pending.isNotEmpty) {
        final userId = _userId;
        if (userId == null) return;
        final sent = _pending;
        if (!await _write(userId, sent)) return;
        // Of another account now: the copy of the first one keeps the
        // choices, and they are sent again, with no harm.
        if (userId != _userId) continue;
        // The ones chosen in the meantime stay.
        _pending = {
          for (final MapEntry(:key, :value) in _pending.entries)
            if (sent[key] != value) key: value,
        };
        await _save();
      }
    } on Object catch (error) {
      _log('write', error);
    } finally {
      _sending = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _choose(String key, String value) {
    if (_userId == null) return;
    _changes++;
    _values = {..._values, key: value};
    _pending = {..._pending, key: value};
    _publish();
    unawaited(_save().then((_) => send()));
  }

  /// Puts [choices] over the preferences of the account, whose other keys
  /// stay. When the row changed in the meantime it tries once more.
  Future<bool> _write(String userId, Map<String, String> choices) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final account = await _remote.readAccount(userId).timeout(timeout);
      if (account == null) return false;
      final written = await _remote
          .writeAccount(userId, {
            ...account.values,
            ...choices,
          }, version: account.version)
          .timeout(timeout);
      if (written) return true;
    }
    developer.log('write failed: version', name: 'preferences');
    return false;
  }

  Future<Map<String, Object?>> _readDevice(String userId) async {
    final identity = await _devices.identity();
    if (identity == null || identity.userId != userId) return const {};
    return await _remote.readDevice(identity.id);
  }

  void _clear(String? userId) {
    _userId = userId;
    _values = const {};
    _pending = const {};
    _restored = false;
    _changes++;
    _publish();
  }

  Future<void> _save() async {
    final userId = _userId;
    if (userId == null || !_restored) return;
    try {
      await _store.write(
        storeKey(userId),
        jsonEncode({'values': _values, 'pending': _pending}),
      );
    } on Object catch (error) {
      _log('save', error);
    }
  }

  void _publish() {
    final value = Preferences.fromValues({..._values, ..._pending});
    if (value == _value || _disposed) return;
    _value = value;
    notifyListeners();
  }

  /// The keys of [values] the app knows, with their texts.
  static Map<String, String> _known(Map<String, Object?> values) => {
    for (final key in PreferenceKeys.all)
      if (values[key] case final String value) key: value,
  };

  static void _log(String step, Object error) => developer.log(
    '$step failed: ${remoteErrorCode(error)}',
    name: 'preferences',
  );
}

/// The preferences of the app. The choices not sent yet go when it comes
/// back to the foreground.
@Riverpod(keepAlive: true)
PreferencesStore preferencesStore(Ref ref) {
  final store = PreferencesStore(
    remote: ref.watch(preferencesRepositoryProvider),
    store: ref.watch(localStoreProvider),
    devices: ref.watch(deviceRegistryProvider),
  );
  final lifecycle = AppLifecycleListener(onShow: () => unawaited(store.send()));
  ref.onDispose(() {
    lifecycle.dispose();
    store.dispose();
  });
  return store;
}

/// How the rooms of the house of the hub are labelled.
@Riverpod(keepAlive: true)
class HubLabels extends _$HubLabels {
  @override
  HubHouseLabels build() {
    final store = ref.watch(preferencesStoreProvider);
    void follow() => state = store.value.hubLabels;
    store.addListener(follow);
    ref.onDispose(() => store.removeListener(follow));
    return store.value.hubLabels;
  }

  void choose(HubHouseLabels labels) =>
      ref.read(preferencesStoreProvider).chooseHubLabels(labels);
}
