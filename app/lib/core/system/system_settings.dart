import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'system_settings.g.dart';

/// The settings of the system.
abstract interface class SystemSettings {
  /// Opens the security settings of Android, or its settings when there are
  /// none. It never throws: a failure does nothing.
  Future<void> openSecuritySettings();
}

/// [SystemSettings] on a channel of the app (`MainActivity.kt`).
class ChannelSystemSettings implements SystemSettings {
  const new();

  static const channel = MethodChannel(
    'io.github.davekingdoms.homemade/settings',
  );

  @override
  Future<void> openSecuritySettings() async {
    try {
      await channel.invokeMethod<void>('openSecuritySettings');
    } on PlatformException catch (error) {
      _log(error.code);
    } on MissingPluginException {
      _log('missing');
    }
  }

  static void _log(String code) =>
      developer.log('open settings failed: $code', name: 'system');
}

/// The settings of the system. Tests override it with a fake.
@Riverpod(keepAlive: true)
SystemSettings systemSettings(Ref ref) => const ChannelSystemSettings();
