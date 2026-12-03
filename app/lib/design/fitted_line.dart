import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// One line of text that adapts to its width, for the hub, which does not
/// scroll (`docs/spec/hub.md`): first the letters get narrower, down to 85%,
/// then smaller, down to [minSize], then the line is cut with dots.
///
/// It needs a bounded width; its height is always the one of [style].
class FittedLine extends StatelessWidget {
  const new(this.text, {required this.style, this.textAlign, super.key});

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  /// Smallest size of the letters, in dp, as drawn.
  static const double minSize = 10;

  /// Widths of the letters, on the `wdth` axis, from the normal one.
  static const List<double> widths = [100, 95, 90, 85];

  static const double _sizeStep = 0.5;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return SizedBox(
      height: lineHeightOf(context, style),
      child: LayoutBuilder(
        builder: (context, constraints) => Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: fit(
            text,
            style,
            maxWidth: constraints.maxWidth,
            scaler: scaler,
            direction: direction,
          ),
        ),
      ),
    );
  }

  /// [style] narrowed, then made smaller, as little as needed for [text] to
  /// fit in [maxWidth].
  static TextStyle fit(
    String text,
    TextStyle style, {
    required double maxWidth,
    required TextScaler scaler,
    required TextDirection direction,
  }) {
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    );
    bool fits(TextStyle candidate) {
      painter
        ..text = TextSpan(text: text, style: candidate)
        ..layout();
      return painter.width <= maxWidth;
    }

    try {
      var fitted = style;
      for (final width in widths) {
        if (width < widths.first) fitted = _narrowed(style, width);
        if (fits(fitted)) return fitted;
      }
      final size = style.fontSize!;
      final smallest = math.min(minSize, scaler.scale(size));
      for (
        var smaller = size - _sizeStep;
        scaler.scale(smaller) >= smallest;
        smaller -= _sizeStep
      ) {
        // The line keeps its height.
        fitted = fitted.copyWith(
          fontSize: smaller,
          height: (style.height ?? 1) * size / smaller,
        );
        if (fits(fitted)) return fitted;
      }
      return fitted;
    } finally {
      painter.dispose();
    }
  }

  static TextStyle _narrowed(TextStyle style, double width) => style.copyWith(
    fontVariations: [...?style.fontVariations, FontVariation('wdth', width)],
  );
}

/// [child], which needs [naturalHeight], in the room it is given: it fills
/// it when it fits, otherwise it shrinks as a whole.
class FittedBlock extends StatelessWidget {
  const new({required this.naturalHeight, required this.child, super.key});

  final double naturalHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.biggest;
      if (room.height >= naturalHeight) return child;
      return FittedBox(
        child: SizedBox(width: room.width, height: naturalHeight, child: child),
      );
    },
  );
}

/// Height of one line of [style] with the text size of [context].
double lineHeightOf(BuildContext context, TextStyle style) =>
    MediaQuery.textScalerOf(context).scale(style.fontSize!) *
    (style.height ?? 1);
