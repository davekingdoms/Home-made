import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'system_settings.g.dart';

/// The settings of the system, and what the app asks Android about itself.
abstract interface class SystemSettings {
  /// Opens the security settings of Android, or its settings when there are
  /// none. It never throws: a failure does nothing.
  Future<void> openSecuritySettings();

  /// Opens the settings of Android for the notifications of the app. It
  /// never throws: a failure does nothing.
  Future<void> openNotificationSettings();

  /// Adds the channel [id] of the notifications to the ones of the app, or
  /// takes it away: for a group that does not always show. Android keeps
  /// what the user chose for it. It never throws.
  Future<void> setNotificationChannel(
    String id,
    String name, {
    required bool on,
  });

  /// The version name of the installed app ("1.0.0"); null when it cannot
  /// be read. It never throws.
  Future<String?> appVersion();

  /// The build number of the installed app; null when it cannot be read.
  /// It never throws.
  Future<int?> appBuild();

  /// Whether the system can cover the app in the recent apps without
  /// blocking screenshots: Android 13 and later. It never throws.
  Future<bool> canHideRecents();

  /// Covers the app in the recent apps, or shows it again. Below Android 13
  /// it does nothing. It never throws.
  Future<void> setHideRecents({required bool hide});
}

/// [SystemSettings] on a channel of the app (`MainActivity.kt`).
class ChannelSystemSettings implements SystemSettings {
  const new();

  static const channel = MethodChannel(
    'io.github.davekingdoms.homemade/settings',
  );

  @override
  Future<void> openSecuritySettings() =>
      _call<void>('openSecuritySettings', null);

  @override
  Future<void> openNotificationSettings() =>
      _call<void>('openNotificationSettings', null);

  @override
  Future<void> setNotificationChannel(
    String id,
    String name, {
    required bool on,
  }) =>
      _call<void>('setNotificationChannel', {'id': id, 'name': name, 'on': on});

  @override
  Future<int?> appBuild() => _call<int>('appBuild', null);

  @override
  Future<String?> appVersion() => _call<String>('appVersion', null);

  @override
  Future<bool> canHideRecents() async =>
      await _call<bool>('canHideRecents', null) ?? false;

  @override
  Future<void> setHideRecents({required bool hide}) =>
      _call<void>('setHideRecents', hide);

  static Future<T?> _call<T>(String method, Object? argument) async {
    try {
      return await channel.invokeMethod<T>(method, argument);
    } on PlatformException catch (error) {
      _log(method, error.code);
    } on MissingPluginException {
      _log(method, 'missing');
    }
    return null;
  }

  static void _log(String method, String code) =>
      developer.log('$method failed: $code', name: 'system');
}

/// The settings of the system. Tests override it with a fake.
@Riverpod(keepAlive: true)
SystemSettings systemSettings(Ref ref) => const ChannelSystemSettings();
