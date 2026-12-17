import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/core/shortcuts/app_shortcuts.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The shortcuts of the icon (`docs/spec/inserimento.md`, "Scorciatoie
/// dell'icona"): "Spesa in contanti" and "Entrata", each with F2 on its
/// kind.
const movementShortcuts = [
  AppShortcut(
    type: 'new_expense',
    title: 'Spesa in contanti',
    icon: 'ic_shortcut_expense',
  ),
  AppShortcut(type: 'new_income', title: 'Entrata', icon: 'ic_shortcut_income'),
];

/// The path of F2 that the shortcut [type] opens; null for a type the app
/// does not know.
String? shortcutPath(String type) => switch (type) {
  'new_expense' => newMovementPath(MovementKind.expense),
  'new_income' => newMovementPath(MovementKind.income),
  _ => null,
};

/// Sets the shortcuts of the icon and opens F2 when one is chosen, always
/// through the router: its redirect sends to the startup step still
/// missing (sign-in, household) and keeps F2 as the screen asked for; the
/// unlock (A1) covers it like every other screen.
class MovementShortcutsHost extends ConsumerStatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<MovementShortcutsHost> createState() =>
      _MovementShortcutsHostState();
}

class _MovementShortcutsHostState extends ConsumerState<MovementShortcutsHost> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(appShortcutsProvider).start(movementShortcuts, _open));
  }

  void _open(String type) {
    final path = shortcutPath(type);
    if (path == null || !mounted) return;
    ref.read(appRouterProvider).go(path);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
