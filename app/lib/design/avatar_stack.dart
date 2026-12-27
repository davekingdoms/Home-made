import 'package:homemade/design/cookie.dart';
import 'package:material_ui/material_ui.dart';

/// The avatars of a few people, each one partly over the one before
/// (section 8 of `docs/spec/stile.md`); over [max] the rest is a number.
class AvatarStack extends StatelessWidget {
  const new({
    required this.names,
    required this.semanticLabel,
    this.background,
    super.key,
  });

  /// The names whose initials show.
  final List<String> names;
  final String semanticLabel;

  /// The colour behind, for the ring around each one; the one of the cards
  /// by default.
  final Color? background;

  static const max = 4;
  static const size = 28.0;
  static const _ring = 2.0;
  static const _step = 20.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = this.background ?? theme.colorScheme.surfaceContainerLow;
    final many = names.length > max;
    final shown = many ? names.sublist(0, max - 1) : names;
    final style = theme.textTheme.labelSmall;
    Widget ringed(Widget child) => DecoratedBox(
      decoration: ShapeDecoration(
        shape: const CircleBorder(),
        color: background,
      ),
      child: Padding(padding: const EdgeInsets.all(_ring), child: child),
    );
    final avatars = [
      for (final name in shown)
        ringed(CookieAvatar(name: name, size: size - 2 * _ring, style: style)),
      if (many)
        ringed(
          CookieCounter(
            count: names.length - shown.length,
            size: size - 2 * _ring,
            semanticLabel: '',
          ),
        ),
    ];
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox(
        width: size + _step * (avatars.length - 1),
        height: size,
        child: Stack(
          children: [
            for (final (index, avatar) in avatars.indexed)
              PositionedDirectional(start: index * _step, child: avatar),
          ],
        ),
      ),
    );
  }
}
