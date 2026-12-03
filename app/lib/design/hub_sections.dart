import 'dart:math' as math;

import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_section_card.dart';
import 'package:homemade/design/quick_tiles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// The tile of a section with a number on a cookie.
@immutable
class HubCookie {
  const new({
    required this.value,
    required this.label,
    required this.semanticLabel,
    this.onTap,
  });

  /// Null while it loads.
  final String? value;
  final String label;
  final String semanticLabel;
  final VoidCallback? onTap;
}

/// The tile of a section with a value in a pill.
@immutable
class HubPill {
  const new({
    required this.label,
    required this.value,
    this.caption,
    this.valueColor,
    this.semanticLabel,
    this.onTap,
  });

  final String label;

  /// Null while it loads.
  final String? value;
  final String? caption;
  final Color? valueColor;
  final String? semanticLabel;
  final VoidCallback? onTap;
}

/// A section at the bottom of the hub, with what it shows in each layout,
/// ready to show.
@immutable
class HubSection {
  const new({
    required this.id,
    required this.icon,
    required this.name,
    required this.cookie,
    required this.pill,
    this.feature,
    this.facts = const [],
    this.onTap,
  });

  /// In English, such as `finance`.
  final String id;
  final IconData icon;
  final String name;

  /// The large card, with one or two sections; null while it loads.
  final HubFeature? feature;

  /// The two tiles, with one or two sections.
  final HubCookie cookie;
  final HubPill pill;

  /// The two quick facts, with three or four sections.
  final List<HubQuickFact> facts;

  final VoidCallback? onTap;
}

/// The sections of the hub in the layout for how many they are, from 1 to 4
/// (`docs/spec/hub.md`).
class HubSections extends StatelessWidget {
  const new({
    required this.sections,
    required this.rowHeight,
    this.large = false,
    super.key,
  }) : assert(
         sections.length >= 1 && sections.length <= 4,
         'From one to four sections',
       );

  final List<HubSection> sections;

  /// Height of a row of the grid: see [rowHeightFor].
  final double rowHeight;

  /// Whether they have the sizes of an expanded window.
  final bool large;

  static const double gap = AppSpacing.cardGap;

  /// How far the rows can shrink when there is no room, from the base.
  static const double minRowFactor = 0.75;

  static const double _maxRowFactor = 1.2;

  /// Height of the hub the base rows are for.
  static const double _reference = 844;
  static const double _largeReference = 800;

  /// Height of a row at the reference height of the hub: of a tile with one
  /// section or two, of a card with more.
  static double baseRowHeight(int count, {required bool large}) =>
      switch (count) {
        1 => large ? 150 : 111,
        2 => large ? 97 : 72,
        _ => large ? 211 : 156,
      };

  /// Height of a row in a hub [available] high.
  static double rowHeightFor(
    int count, {
    required double available,
    required bool large,
  }) {
    final base = baseRowHeight(count, large: large);
    final reference = large ? _largeReference : _reference;
    return (base * available / reference).clamp(base, base * _maxRowFactor);
  }

  static int _rowsOf(int count) => count == 2 ? 4 : 2;

  /// Height of the sections with rows of [rowHeight].
  static double heightOf(int count, double rowHeight) =>
      _rowsOf(count) * (rowHeight + gap) - gap;

  /// The rows with which the sections are [height] high.
  static double rowHeightIn(int count, double height) =>
      (height + gap) / _rowsOf(count) - gap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: heightOf(sections.length, rowHeight),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return sections.length > 2 ? _grid(width) : _features(width);
      },
    ),
  );

  /// Each section with its large card and its two tiles on the right.
  Widget _features(double width) {
    final column = math.max<double>(0, (width - 2 * gap) / 3);
    final height = 2 * rowHeight + gap;
    return Column(
      spacing: gap,
      children: [
        for (final section in sections)
          SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                SizedBox(
                  width: 2 * column + gap,
                  child: HubFeatureCard(
                    name: section.name,
                    feature: section.feature,
                    large: large,
                    showChart: sections.length == 1,
                    onTap: section.onTap,
                  ),
                ),
                SizedBox(
                  width: column,
                  child: Column(
                    spacing: gap,
                    children: [
                      Expanded(child: _cookie(section.cookie)),
                      Expanded(child: _pill(section.pill)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cookie(HubCookie cookie) => CookieTile(
    value: cookie.value,
    label: cookie.label,
    semanticLabel: cookie.semanticLabel,
    large: large,
    onTap: cookie.onTap,
  );

  Widget _pill(HubPill pill) => PillTile(
    label: pill.label,
    value: pill.value,
    caption: pill.caption,
    valueColor: pill.valueColor,
    semanticLabel: pill.semanticLabel,
    large: large,
    onTap: pill.onTap,
  );

  /// Two cards on a row; the third of three is centred.
  Widget _grid(double width) {
    final column = math.max<double>(0, (width - gap) / 2);
    return Column(
      spacing: gap,
      children: [
        for (var first = 0; first < sections.length; first += 2)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: gap,
            children: [
              for (final section in sections.skip(first).take(2))
                SizedBox(
                  width: column,
                  height: rowHeight,
                  child: HubSectionCard(
                    icon: section.icon,
                    name: section.name,
                    facts: section.facts,
                    fitted: true,
                    onTap: section.onTap,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
