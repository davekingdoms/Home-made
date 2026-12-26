import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A category of [CategoryChart], with every text ready.
@immutable
class CategoryChartEntry {
  const new({
    required this.name,
    required this.value,
    required this.text,
    required this.semanticLabel,
    this.note,
    this.onTap,
  });

  final String name;

  /// How long its bar or how wide its slice is.
  final int value;

  /// The amount, or the percentage in the donut.
  final String text;

  /// "60 € più della media", when it is over its average.
  final String? note;

  /// "Cibo, 386,40 €, 32%".
  final String semanticLabel;

  final VoidCallback? onTap;
}

/// The spending by category (`docs/spec/stile.md`, section 8;
/// `docs/spec/analisi.md`, G1.4): bars, or a [donut] with its list.
///
/// The first [collapsed] entries show; the others are behind "Altre N
/// categorie" with their sum [othersText], unless there is only one of them.
class CategoryChart extends StatefulWidget {
  const new({
    required this.entries,
    this.donut = false,
    this.othersText,
    super.key,
  });

  /// From the largest.
  final List<CategoryChartEntry> entries;
  final bool donut;

  /// The sum of the entries after the first [collapsed].
  final String? othersText;

  static const collapsed = 5;

  /// Whether the [count] entries do not all show at first: with six of them
  /// a row "Altre" would take the place of one.
  static bool hasOthers(int count) => count > collapsed + 1;

  @override
  State<CategoryChart> createState() => _CategoryChartState();
}

class _CategoryChartState extends State<CategoryChart> {
  bool _open = false;

  /// Under this width, or with a large text, the list goes under the donut.
  static const _narrow = 360.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entries = widget.entries;
    final others = CategoryChart.hasOthers(entries.length);
    final shown = others && !_open
        ? entries.take(CategoryChart.collapsed).toList()
        : entries;
    final colors = context.appColors.ciambella;
    Color colorOf(int index) =>
        index < colors.length ? colors[index] : scheme.outline;

    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.donut)
          for (final (index, entry) in shown.indexed)
            _LegendRow(entry: entry, color: colorOf(index))
        else
          for (final entry in shown)
            _BarRow(
              entry: entry,
              fraction: entries.first.value <= 0
                  ? 0
                  : (entry.value / entries.first.value).clamp(0, 1),
            ),
      ],
    );
    final Widget chart;
    if (widget.donut) {
      final donut = _Donut(
        slices: [
          for (final (index, entry)
              in entries.take(CategoryChart.collapsed).indexed)
            (value: entry.value, color: colorOf(index)),
          (
            value: entries
                .skip(CategoryChart.collapsed)
                .fold(0, (sum, entry) => sum + math.max(0, entry.value)),
            color: scheme.outline,
          ),
        ],
      );
      final stacked =
          MediaQuery.sizeOf(context).width < _narrow ||
          MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
      chart = stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.xs,
              children: [
                Center(child: donut),
                list,
              ],
            )
          : Row(
              spacing: AppSpacing.md,
              children: [
                donut,
                Expanded(child: list),
              ],
            );
    } else {
      chart = list;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chart,
        if (others) ...[
          const SizedBox(height: AppSpacing.xxs),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          _OthersRow(
            label: _open
                ? 'Mostra meno'
                : 'Altre ${entries.length - CategoryChart.collapsed} categorie',
            text: _open ? null : widget.othersText,
            open: _open,
            onTap: () => setState(() => _open = !_open),
          ),
        ],
      ],
    );
  }
}

/// A category as a bar.
class _BarRow extends StatelessWidget {
  const new({required this.entry, required this.fraction});

  final CategoryChartEntry entry;
  final double fraction;

  static const _barHeight = 8.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const radius = BorderRadius.all(Radius.circular(_barHeight / 2));
    return _EntryRow(
      entry: entry,
      minHeight: 52,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: AppSpacing.sm,
            children: [
              Expanded(
                child: Text(entry.name, style: theme.textTheme.bodyLarge),
              ),
              Text(entry.text, style: theme.textTheme.bodyLarge?.listAmount),
            ],
          ),
          SizedBox(
            height: _barHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: radius,
              ),
              child: FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: fraction,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
          ),
          if (entry.note case final note?)
            _OverAverage(note, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// A category of the donut: the dot, the name, the value.
class _LegendRow extends StatelessWidget {
  const new({required this.entry, required this.color});

  final CategoryChartEntry entry;
  final Color color;

  static const _dot = 10.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Side by side, with a large text, the words would break.
    final large =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        ),
        if (entry.note case final note?)
          _OverAverage(
            note,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w400,
            ),
          ),
      ],
    );
    final value = Text(
      entry.text,
      style: theme.textTheme.bodyMedium?.listAmount,
    );
    return _EntryRow(
      entry: entry,
      minHeight: AppSizes.minTouchTarget,
      child: Row(
        spacing: AppSpacing.xs,
        children: [
          SizedBox.square(
            dimension: _dot,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const CircleBorder(),
                color: color,
              ),
            ),
          ),
          if (large)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, value],
              ),
            )
          else ...[
            Expanded(child: name),
            value,
          ],
        ],
      ),
    );
  }
}

/// The room, the tap and the one label of a category.
class _EntryRow extends StatelessWidget {
  const new({
    required this.entry,
    required this.minHeight,
    required this.child,
  });

  final CategoryChartEntry entry;
  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: entry.onTap != null,
    label: entry.semanticLabel,
    onTap: entry.onTap,
    excludeSemantics: true,
    child: InkWell(
      onTap: entry.onTap,
      borderRadius: BorderRadius.circular(AppRadii.small),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: child,
        ),
      ),
    ),
  );
}

/// "60 € più della media", with the arrow.
class _OverAverage extends StatelessWidget {
  const new(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      spacing: 2,
      children: [
        Icon(Symbols.arrow_upward_rounded, size: 16, color: color),
        Flexible(
          child: Text(text, style: style?.amount.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// "Altre 3 categorie 94,90 €", or "Mostra meno".
class _OthersRow extends StatelessWidget {
  const new({
    required this.label,
    required this.text,
    required this.open,
    required this.onTap,
  });

  final String label;
  final String? text;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.small),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minTouchTarget,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: variant,
                        ),
                      ),
                      if (text case final text?)
                        Text(
                          text,
                          style: withWeight(
                            theme.textTheme.bodyLarge!.amount,
                            FontWeight.w500,
                          ).copyWith(color: variant),
                        ),
                    ],
                  ),
                ),
                Icon(
                  open
                      ? Symbols.expand_less_rounded
                      : Symbols.expand_more_rounded,
                  color: variant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Slice = ({int value, Color color});

/// The ring of the donut, 128 dp wide: read by nobody, the list says it all.
class _Donut extends StatelessWidget {
  const new({required this.slices});

  final List<_Slice> slices;

  static const _size = 128.0;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(_size),
    painter: _DonutPainter([
      for (final slice in slices)
        if (slice.value > 0) slice,
    ]),
  );
}

class _DonutPainter extends CustomPainter {
  const new(this.slices);

  final List<_Slice> slices;

  /// On the 128 dp of the drawing.
  static const _outer = 62.0;
  static const _inner = 40.0;

  /// Radians left on each side of a slice.
  static const _gap = 0.02;

  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold(0, (sum, slice) => sum + slice.value);
    if (total == 0) return;
    final centre = size.center(Offset.zero);
    final outer = Rect.fromCircle(center: centre, radius: _outer);
    final inner = Rect.fromCircle(center: centre, radius: _inner);
    if (slices case [final only]) {
      canvas.drawCircle(
        centre,
        (_outer + _inner) / 2,
        Paint()
          ..color = only.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = _outer - _inner,
      );
      return;
    }
    var start = -math.pi / 2;
    for (final slice in slices) {
      final sweep = 2 * math.pi * slice.value / total;
      // A thin slice keeps a mark between the gaps.
      final gap = math.min(_gap, sweep / 4);
      final path = Path()
        ..arcTo(outer, start + gap, sweep - 2 * gap, true)
        ..arcTo(inner, start + sweep - gap, -(sweep - 2 * gap), false)
        ..close();
      canvas.drawPath(path, Paint()..color = slice.color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      !listEquals(oldDelegate.slices, slices);
}
