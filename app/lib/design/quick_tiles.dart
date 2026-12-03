import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/fitted_line.dart';
import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// Quick tile with a number on a cookie and what it counts (section 8 of
/// `docs/spec/stile.md`): for example 8 transactions to classify. The cookie
/// is the largest that fits in the cell.
class CookieTile extends StatelessWidget {
  const new({
    required this.value,
    required this.label,
    required this.semanticLabel,
    this.large = false,
    this.onTap,
    super.key,
  });

  /// The number, ready to show; null while it loads.
  final String? value;

  /// Short text under the number, such as "da classificare".
  final String label;

  /// The whole sentence for the screen reader, such as
  /// "8 transazioni da classificare".
  final String semanticLabel;

  /// Whether it has the sizes of an expanded window.
  final bool large;

  final VoidCallback? onTap;

  /// Under this size the cookie shows the number only: the text would be
  /// too small to read.
  static const double minLabelSize = 80;

  static const double _padding = 14;

  /// Room left on each side of a label on two lines, as part of the cookie.
  static const double _secondLineInset = 0.08;

  /// [label] on one line if it fits, otherwise with its last word on a line
  /// of its own: a word is never broken.
  List<String> _lines(BuildContext context, TextStyle style, double width) {
    final split = label.lastIndexOf(' ');
    if (split < 0) return [label];
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final fits = painter.width <= width;
    painter.dispose();
    return fits
        ? [label]
        : [label.substring(0, split), label.substring(split + 1)];
  }

  @override
  Widget build(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: 1,
      child: Pressable(
        onTap: onTap,
        shape: const CookieBorder(),
        color: Theme.of(context).colorScheme.tertiary,
        semanticLabel: semanticLabel,
        child: LayoutBuilder(
          builder: (context, constraints) => AppTextScale.clamp(
            maxScaleFactor: AppTextScale.hubMax,
            child: Builder(
              builder: (context) =>
                  _content(context, constraints.biggest.shortestSide),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _content(BuildContext context, double size) {
    final textTheme = Theme.of(context).textTheme;
    final color = Theme.of(context).colorScheme.onTertiary;
    final value = this.value;
    if (value == null) {
      return Center(
        child: SizedBox(
          width: size / 2,
          child: HubLoadingShape(widthFactor: 1, height: size / 5),
        ),
      );
    }
    final numberStyle = withWeight(
      (large ? textTheme.headlineLarge! : textTheme.headlineMedium!).amount,
      FontWeight.w600,
    ).copyWith(color: color, height: 1.1);
    final labelStyle = withWeight(
      large ? textTheme.labelMedium! : textTheme.labelSmall!,
      FontWeight.w600,
    ).copyWith(color: color, height: 1.2);
    final lines = _lines(context, labelStyle, size - 2 * _padding);
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: size - 2 * _padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FittedLine(
                value,
                textAlign: TextAlign.center,
                style: numberStyle,
              ),
              if (size >= minLabelSize)
                Padding(
                  // The second line is where the cookie is narrower.
                  padding: EdgeInsets.symmetric(
                    horizontal: lines.length > 1 ? size * _secondLineInset : 0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final line in lines)
                        FittedLine(
                          line,
                          textAlign: TextAlign.center,
                          style: labelStyle,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick tile with a caption, a value and a short text in a pill (section
/// 8): for example a balance, already formatted. It fills its cell.
class PillTile extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.caption,
    this.valueColor,
    this.semanticLabel,
    this.large = false,
    this.onTap,
    super.key,
  });

  final String label;

  /// The value, ready to show; null while it loads.
  final String? value;

  /// Text under the value, such as "Devi".
  final String? caption;

  /// Colour of [value]: `onSurface` by default. Never the only signal.
  final Color? valueColor;

  /// Read by the screen reader in place of label, value and caption.
  final String? semanticLabel;

  /// Whether it has the sizes of an expanded window.
  final bool large;

  final VoidCallback? onTap;

  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    final caption = this.caption;
    return SizedBox.expand(
      child: Pressable(
        onTap: onTap,
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        semanticLabel:
            semanticLabel ??
            '$label: $value${caption == null ? '' : ', $caption'}',
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: value == null
              ? const _PillLoading()
              : AppTextScale.clamp(
                  maxScaleFactor: AppTextScale.hubMax,
                  child: Builder(
                    builder: (context) => _content(context, value),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, String value) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final caption = this.caption;
    // Never the tertiary text over this surface (section 2.2).
    final labelStyle = textTheme.labelSmall!.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final valueSize = large ? 20.0 : 17.0;
    final valueStyle =
        withWeight(textTheme.titleMedium!.amount, FontWeight.w600).copyWith(
          color: valueColor ?? scheme.onSurface,
          fontSize: valueSize,
          height: 22 / valueSize,
        );
    final captionStyle = withWeight(textTheme.labelSmall!, FontWeight.w500)
        .copyWith(
          color: scheme.onSurfaceVariant,
          height: 14 / textTheme.labelSmall!.fontSize!,
        );
    return FittedBlock(
      naturalHeight:
          lineHeightOf(context, labelStyle) +
          _gap +
          lineHeightOf(context, valueStyle) +
          (caption == null ? 0 : _gap + lineHeightOf(context, captionStyle)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          FittedLine(label, style: labelStyle, textAlign: TextAlign.center),
          FittedLine(value, style: valueStyle, textAlign: TextAlign.center),
          if (caption != null)
            FittedLine(
              caption,
              style: captionStyle,
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }
}

class _PillLoading extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: AppSpacing.xs,
    children: [
      HubLoadingShape(widthFactor: 0.5, height: 8),
      HubLoadingShape(widthFactor: 0.7, height: 14),
    ],
  );
}
