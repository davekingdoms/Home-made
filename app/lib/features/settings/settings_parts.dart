import 'package:homemade/design/content_column.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// A screen of the settings: its title and [children] in the centred column,
/// which scrolls.
class SettingsPage extends StatelessWidget {
  const new({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenMargin,
          AppSpacing.xs,
          AppSpacing.screenMargin,
          AppSpacing.xxl,
        ),
        child: ContentColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}

/// The title of a group of settings.
class SettingsGroupTitle extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxs,
        AppSpacing.sectionGap,
        AppSpacing.xxs,
        AppSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A note under a group of settings.
class SettingsNote extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.xs,
      AppSpacing.md,
      AppSpacing.xs,
      0,
    ),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: context.appColors.testoTerziario),
    ),
  );
}

/// What a choice looks like, [height] high: it does not react, and the screen
/// reader does not find it. Its text does not grow, as its height is fixed.
class SettingsPreview extends StatelessWidget {
  const new({
    required this.height,
    required this.padding,
    required this.child,
    super.key,
  });

  final double height;
  final double padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ExcludeFocus(
      child: IgnorePointer(
        child: MediaQuery.withNoTextScaling(
          child: Container(
            height: height,
            padding: EdgeInsets.all(padding),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadii.hubCard),
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// One choice of [values], as wide as the column; with large text the
/// segments go one under the other when they are more than two. The tick of
/// the chosen one goes when a label would not fit on one line with it: the
/// filled segment still tells it.
class SettingsSegments<T extends Object> extends StatelessWidget {
  const new({
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<T> values;
  final String Function(T value) labelOf;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final stacked =
        values.length > 2 &&
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    return LayoutBuilder(
      builder: (context, constraints) => SegmentedButton<T>(
        showSelectedIcon:
            stacked || _labelsFitWithTick(context, constraints.maxWidth),
        // Vertical ones would be as tall as the page.
        expandedInsets: stacked ? null : EdgeInsets.zero,
        direction: stacked ? Axis.vertical : Axis.horizontal,
        style: stacked
            ? SegmentedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.choiceRow),
                ),
              )
            : null,
        segments: [
          for (final value in values)
            ButtonSegment(value: value, label: Text(labelOf(value))),
        ],
        selected: {selected},
        onSelectionChanged: (selection) => onSelected(selection.single),
      ),
    );
  }

  /// Room a segment of Material takes around its label with the tick: the
  /// padding, the icon and the gap, and the border.
  static const double _tickRoom = 12 + 16 + 18 + 8 + 2;

  bool _labelsFitWithTick(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge;
    final room = width / values.length - _tickRoom;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      return values.every((value) {
        painter
          ..text = TextSpan(text: labelOf(value), style: style)
          ..layout();
        return painter.width <= room;
      });
    } finally {
      painter.dispose();
    }
  }
}
