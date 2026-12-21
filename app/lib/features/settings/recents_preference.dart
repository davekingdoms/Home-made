import 'dart:developer' as developer;

import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'recents_preference.g.dart';

/// "Nascondi il contenuto tra le app recenti" (I9) on this device.
typedef RecentsPreference = ({bool supported, bool hide});

/// Key of the choice in the `LocalStore`: a value of the device, not of the
/// account, so "Esci" keeps it.
const hideRecentsKey = 'security.hideRecents';

/// "Nascondi il contenuto tra le app recenti" (I9): on by default, saved on
/// the device, and given to the system at the start of the app and at each
/// change. Below Android 13 `supported` is false and I9
/// does not show it.
@Riverpod(keepAlive: true)
class RecentsController extends _$RecentsController {
  @override
  Future<RecentsPreference> build() async {
    final system = ref.watch(systemSettingsProvider);
    final supported = await system.canHideRecents();
    var hide = true;
    try {
      hide = await ref.read(localStoreProvider).read(hideRecentsKey) != 'off';
    } on Object catch (error) {
      _log('read', error);
    }
    // The activity covers itself at its start: only "off" changes it.
    if (supported && !hide) await system.setHideRecents(hide: false);
    return (supported: supported, hide: hide);
  }

  /// The switch is now [hide]: it holds at once and is saved on the device;
  /// a failed save holds for this run. It never throws.
  Future<void> choose({required bool hide}) async {
    final current = await future;
    state = AsyncData((supported: current.supported, hide: hide));
    await ref.read(systemSettingsProvider).setHideRecents(hide: hide);
    try {
      await ref
          .read(localStoreProvider)
          .write(hideRecentsKey, hide ? 'on' : 'off');
    } on Object catch (error) {
      _log('save', error);
    }
  }

  static void _log(String what, Object error) =>
      developer.log('$what failed: ${error.runtimeType}', name: 'settings');
}
