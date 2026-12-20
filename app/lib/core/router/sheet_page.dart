import 'package:material_ui/material_ui.dart';

/// A sheet from the bottom with a route (C5, C6: `docs/spec/navigazione.md`),
/// above the screen it opens from, as wide as the theme allows (640 dp at
/// most in the extended class). Back and a swipe down close it.
class SheetPage<T> extends Page<T> {
  const new({required this.child, super.key, super.name, super.arguments});

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => ModalBottomSheetRoute<T>(
    settings: this,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => child,
  );
}
