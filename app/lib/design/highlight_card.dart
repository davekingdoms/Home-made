import 'dart:math' as math;

import 'package:homemade/design/diagonal_band.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// A band of a highlighted card, in dp, in place of the default ones: a pill
/// of [size] at [offset] from the top left corner of the card, turned by 45°
/// around its centre.
@immutable
class HighlightBand {
  const new({required this.offset, required this.size});

  /// On the right, for the number at the top of a page: Analisi, the balance
  /// among the members, Conti.
  static const end = HighlightBand(
    offset: Offset(236, -110),
    size: Size(92, 360),
  );

  final Offset offset;
  final Size size;
}

/// Inside a [HighlightCard], the theme for the components made for the plain
/// cards: `onSurface`, `credito` and `debito` are white and
/// `onSurfaceVariant` is `suPrimarioTenue`, the only two readable over the
/// card and its band, and so are the buttons. The sign and the text say what
/// the colour does elsewhere.
class OnHighlight extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final white = scheme.onPrimaryContainer;
    final faint = context.appColors.suPrimarioTenue;
    final colors = context.appColors.copyWith(credito: white, debito: white);
    final buttons = context.buttonStyles.copyWith(
      tonal: FilledButton.styleFrom(
        backgroundColor: faint,
        foregroundColor: scheme.primaryContainer,
      ),
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: scheme.copyWith(onSurface: white, onSurfaceVariant: faint),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: faint)
              .merge(theme.textButtonTheme.style),
        ),
        extensions: {
          ...theme.extensions,
          AppColors: colors,
          AppButtonStyles: buttons,
        }.values,
      ),
      child: child,
    );
  }
}

/// Highlighted card: `primaryContainer` with the diagonal band (sections 2.2
/// and 8 of `docs/spec/stile.md`).
///
/// Inside [child] the texts and the text styles of the theme are white; use
/// `AppColors.suPrimarioTenue` for the subdued ones. Both stay readable over
/// the band.
class HighlightCard extends StatelessWidget {
  const new({
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.padding = const EdgeInsets.all(AppSpacing.cardPadding),
    this.radius = AppRadii.card,
    this.band,
    super.key,
  });

  final VoidCallback? onTap;

  /// Read by the screen reader in place of the texts of [child].
  final String? semanticLabel;

  final EdgeInsetsGeometry padding;

  /// 28, or 32 in the hub.
  final double radius;

  /// The band of the card; the two of [DiagonalBand] by default.
  final HighlightBand? band;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final band = this.band;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return Pressable(
      onTap: onTap,
      shape: shape,
      color: scheme.primaryContainer,
      semanticLabel: semanticLabel,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: shape),
              child: band == null
                  ? DiagonalBand(color: context.appColors.banda)
                  : CustomPaint(
                      painter: _BandPainter(band, context.appColors.banda),
                    ),
            ),
          ),
          Padding(
            padding: padding,
            // Inside the card the text styles of the theme are white too.
            child: Theme(
              data: theme.copyWith(
                textTheme: theme.textTheme.apply(
                  bodyColor: scheme.onPrimaryContainer,
                  displayColor: scheme.onPrimaryContainer,
                ),
              ),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: scheme.onPrimaryContainer),
                child: IconTheme.merge(
                  data: IconThemeData(color: scheme.onPrimaryContainer),
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BandPainter extends CustomPainter {
  const new(this.band, this.color);

  final HighlightBand band;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = band.offset & band.size;
    canvas
      ..translate(rect.center.dx, rect.center.dy)
      ..rotate(math.pi / 4)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: rect.width,
            height: rect.height,
          ),
          Radius.circular(rect.width / 2),
        ),
        Paint()..color = color,
      );
  }

  @override
  bool shouldRepaint(_BandPainter oldDelegate) =>
      oldDelegate.band != band || oldDelegate.color != color;
}
