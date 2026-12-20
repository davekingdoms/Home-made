import 'package:material_ui/material_ui.dart';

/// Marks the screens of a shell (the tabs of Finanze) as covered while a
/// sheet or a dialog of the root navigator is above the shell.
///
/// The predictive back of Android goes to every screen that accepts it: a
/// screen of a nested navigator (E1 above D1) stays the current one of its
/// navigator even under a sheet of the root navigator, so the gesture would
/// close it and leave the sheet. [CoveredBackGuard] refuses the gesture
/// while the shell is covered: the back then goes to the router, which
/// closes the sheet (`docs/spec/navigazione.md`, section 2).
class CoveredShellScope extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  /// Whether something of the root navigator covers the shell above
  /// [context]; false outside a shell.
  static bool coveredOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShellCover>()?.covered ??
      false;

  @override
  Widget build(BuildContext context) => _ShellCover(
    covered: !(ModalRoute.isCurrentOf(context) ?? true),
    child: child,
  );
}

class _ShellCover extends InheritedWidget {
  const new({required this.covered, required super.child});

  final bool covered;

  @override
  bool updateShouldNotify(_ShellCover oldWidget) =>
      covered != oldWidget.covered;
}

/// Wraps a screen pushed inside a nested navigator of a
/// [CoveredShellScope]: while the shell is covered, the screen does not take
/// the back, which closes what covers it.
class CoveredBackGuard extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !CoveredShellScope.coveredOf(context), child: child);
}
