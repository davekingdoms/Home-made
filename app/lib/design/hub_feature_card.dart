import 'dart:math' as math;

import 'package:homemade/design/fitted_line.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// What the large card of a section of the hub shows, ready to show.
@immutable
class HubFeature {
  const new({
    required this.label,
    required this.value,
    required this.semanticLabel,
    this.badge,
    this.bars = const [],
  });

  /// Such as "Le tue spese di dicembre".
  final String label;
  final String value;

  /// The whole card for the screen reader.
  final String semanticLabel;

  /// Pill under the name, such as "Per iniziare".
  final String? badge;

  /// Values of the chart, from the oldest: negative ones count as zero, and
  /// the chart hides when they all do.
  final List<int> bars;
}

/// Large card of a section of the hub (`docs/spec/hub.md`): the highlighted
/// card with a value and a bar chart. It fills the room it is given.
class HubFeatureCard extends StatelessWidget {
  const new({
    required this.name,
    this.feature,
    this.large = false,
    this.showChart = true,
    this.onTap,
    super.key,
  });

  final String name;

  /// Null while it loads: shapes in place of the texts.
  final HubFeature? feature;

  /// Whether it has the sizes of an expanded window.
  final bool large;

  final bool showChart;
  final VoidCallback? onTap;

  /// Under this height the chart says nothing: it goes.
  static const double _minChartHeight = 20;

  /// In a tall card the chart grows, once it has [_chartGap] over the value
  /// and as much under the name.
  static const double _chartHeight = 44;
  static const double _maxChartHeight = 120;
  static const double _chartGap = 38;
  static const double _badgeHeight = 22;
  static const double _gap = 2;

  static const _band = HighlightBand(
    offset: Offset(90, -60),
    size: Size(90, 320),
  );
  static const _largeBand = HighlightBand(
    offset: Offset(150, -80),
    size: Size(110, 420),
  );

  @override
  Widget build(BuildContext context) {
    final feature = this.feature;
    return HighlightCard(
      onTap: onTap,
      radius: AppRadii.hubCard,
      band: large ? _largeBand : _band,
      padding: large
          ? const EdgeInsets.symmetric(horizontal: 22, vertical: 20)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      semanticLabel: feature?.semanticLabel ?? '$name, caricamento',
      child: feature == null
          ? _Loading(large: large, showChart: showChart)
          // Inside the card the text styles are the white ones.
          : AppTextScale.clamp(
              maxScaleFactor: AppTextScale.hubMax,
              child: Builder(builder: (context) => _build(context, feature)),
            ),
    );
  }

  Widget _build(BuildContext context, HubFeature feature) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final soft = context.appColors.suPrimarioTenue;
    final nameStyle = textTheme.titleLarge!;
    final valueStyle =
        (large ? textTheme.headlineLarge! : textTheme.headlineMedium!).amount;
    final labelStyle = textTheme.bodySmall!.copyWith(color: soft);
    final badge = feature.badge;
    final badgeStyle = withWeight(
      textTheme.labelMedium!,
      FontWeight.w600,
    ).copyWith(color: scheme.primaryContainer);
    // The pill grows with its text.
    final badgeHeight =
        _badgeHeight *
        MediaQuery.textScalerOf(context).scale(badgeStyle.fontSize!) /
        badgeStyle.fontSize!;
    final texts =
        lineHeightOf(context, nameStyle) +
        (badge == null ? 0 : _gap + badgeHeight) +
        lineHeightOf(context, labelStyle) +
        _gap +
        lineHeightOf(context, valueStyle);

    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxHeight - texts;
        final chartHeight = math.min<double>(
          large
              ? 64
              : (room - 2 * _chartGap).clamp(_chartHeight, _maxChartHeight),
          room - 2 * _gap,
        );
        final hasChart =
            showChart &&
            chartHeight >= _minChartHeight &&
            feature.bars.any((value) => value > 0);
        return FittedBlock(
          naturalHeight: texts,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                spacing: AppSpacing.xs,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedLine(name, style: nameStyle),
                        if (badge != null)
                          Container(
                            height: badgeHeight,
                            margin: const EdgeInsets.only(top: _gap),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: ShapeDecoration(
                              color: soft,
                              shape: const StadiumBorder(),
                            ),
                            child: Center(
                              widthFactor: 1,
                              child: FittedLine(badge, style: badgeStyle),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Symbols.arrow_outward_rounded, size: 22),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: _gap,
                children: [
                  FittedLine(feature.label, style: labelStyle),
                  FittedLine(feature.value, style: valueStyle),
                ],
              ),
              if (hasChart)
                SizedBox(
                  height: chartHeight,
                  child: HubBars(values: feature.bars, gap: large ? 10 : 8),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Bars of [values], the tallest as high as the room; the last one, of the
/// current month, in the accent.
class HubBars extends StatelessWidget {
  const new({required this.values, required this.gap, super.key});

  final List<int> values;
  final double gap;

  /// Height of the shortest bar.
  static const double minHeight = 6;

  /// Height of the bar of [value] in [room], with [max] the largest value.
  static double heightOf(int value, {required int max, required double room}) =>
      math.max(minHeight, max <= 0 ? 0 : room * math.max(value, 0) / max);

  @override
  Widget build(BuildContext context) {
    final max = values.fold(0, math.max);
    final color = context.appColors.banda;
    final accent = Theme.of(context).colorScheme.tertiary;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: gap,
        children: [
          for (final (index, value) in values.indexed)
            Expanded(
              child: Container(
                height: heightOf(value, max: max, room: constraints.maxHeight),
                decoration: BoxDecoration(
                  color: index == values.length - 1 ? accent : color,
                  borderRadius: BorderRadius.circular(AppRadii.small),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shapes in place of the texts while the numbers load.
class _Loading extends StatelessWidget {
  const new({required this.large, required this.showChart});

  final bool large;
  final bool showChart;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          HubLoadingShape(widthFactor: 0.45, height: math.min(22, room / 6)),
          HubLoadingShape(widthFactor: 0.8, height: math.min(36, room / 4)),
          if (showChart)
            HubLoadingShape(
              widthFactor: 1,
              height: math.min(large ? 64 : 44, room / 4),
            ),
        ],
      );
    },
  );
}

/// A filled shape in place of a text, as wide as [widthFactor] of its room.
class HubLoadingShape extends StatelessWidget {
  const new({required this.widthFactor, required this.height, super.key});

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: widthFactor,
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
    ),
  );
}
