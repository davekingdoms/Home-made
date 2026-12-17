import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_shortcuts.g.dart';

/// A shortcut of the icon of the app: the long press on the launcher
/// (App Shortcuts of Android).
@immutable
class AppShortcut {
  const new({required this.type, required this.title, required this.icon});

  /// What the app receives when the shortcut is chosen.
  final String type;

  /// The text shown by the launcher.
  final String title;

  /// The drawable of Android (`res/drawable`) shown beside the title.
  final String icon;
}

/// The shortcuts of the icon, as the system offers them.
abstract interface class AppShortcuts {
  /// Sets [shortcuts] as the shortcuts of the icon and calls [onChosen]
  /// with the type of the one chosen, also the one that started the app.
  /// It never throws: without the system shortcuts nothing happens.
  Future<void> start(
    List<AppShortcut> shortcuts,
    void Function(String type) onChosen,
  );
}

/// [AppShortcuts] with the `quick_actions` package.
class QuickActionsShortcuts implements AppShortcuts {
  new([QuickActions? actions]) : _actions = actions ?? const QuickActions();

  final QuickActions _actions;

  @override
  Future<void> start(
    List<AppShortcut> shortcuts,
    void Function(String type) onChosen,
  ) async {
    try {
      await _actions.initialize(onChosen);
      await _actions.setShortcutItems([
        for (final shortcut in shortcuts)
          ShortcutItem(
            type: shortcut.type,
            localizedTitle: shortcut.title,
            icon: shortcut.icon,
          ),
      ]);
    } on PlatformException catch (error) {
      developer.log('shortcuts failed: ${error.code}', name: 'shortcuts');
    } on MissingPluginException {
      developer.log('shortcuts failed: no plugin', name: 'shortcuts');
    }
  }
}

/// The shortcuts of the icon; tests override it.
@Riverpod(keepAlive: true)
AppShortcuts appShortcuts(Ref ref) => QuickActionsShortcuts();
