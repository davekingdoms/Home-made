import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// The vertical scale of a [TrendChart]: from [low] to [high], with round
/// values in [ticks].
@immutable
class TrendScale {
  const new _(this.low, this.high, this.ticks);

  /// The scale of values from [min] to [max] cents. It does not start from
  /// zero, but spans at least a fifth of the largest value (and 5 €): a
  /// small change stays small. From two to four ticks.
  factory of(int min, int max) {
    final span = math.max(
      max - min,
      math.max((math.max(max.abs(), min.abs()) * _minSpan).round(), 500),
    );
    final middle = (min + max) / 2;
    var low = (middle - span / 2).floor();
    var high = low + span;
    // The rounding never leaves a value out.
    if (low > min) low = min;
    if (high < max) high = max;
    var step = 100;
    // 1, 2, 2,5, 5 and 10 times a power of ten, in whole euros.
    for (var power = 100; ; power *= 10) {
      var found = false;
      for (final times in power >= 1000 ? [10, 20, 25, 50] : [10, 20, 50]) {
        step = power * times ~/ 10;
        if (_count(low, high, step) <= 4) {
          found = true;
          break;
        }
      }
      if (found) break;
    }
    var first = (low / step).ceil() * step;
    if (first + step > high) {
      first -= step;
      low = math.min(low, first);
    }
    return TrendScale._(low, high, [
      for (var tick = first; tick <= high; tick += step) tick,
    ]);
  }

  static const _minSpan = 0.2;

  static int _count(int low, int high, int step) =>
      (high / step).floor() - (low / step).ceil() + 1;

  final int low;
  final int high;
  final List<int> ticks;
}

/// A line over time with the area under it faded
/// (`docs/spec/stile.md`, section 8; `docs/spec/grafici.md`, section 3): one
/// value for each day, the last one with a dot, round amounts on the left.
/// A finger on it reads a day.
class TrendChart extends StatefulWidget {
  const new({
    required this.values,
    required this.startLabel,
    required this.endLabel,
    required this.dayLabelOf,
    required this.semanticLabel,
    this.secondValues,
    this.valueName = '',
    this.secondName = '',
    this.estimated = 0,
    this.highlighted = false,
    this.dragReads = true,
    super.key,
  }) : assert(values.length > 1, 'A line needs two values');

  /// In cents, one for each day.
  final List<int> values;

  /// A second line, dashed and without the area, with a legend.
  final List<int>? secondValues;
  final String valueName;
  final String secondName;

  /// How many values at the start are estimated: dotted.
  final int estimated;

  /// Under the first and the last day.
  final String startLabel;
  final String endLabel;

  /// The day of a value, under the finger.
  final String Function(int index) dayLabelOf;

  /// Read by the screen reader in place of the chart.
  final String semanticLabel;

  /// Inside a `HighlightCard`.
  final bool highlighted;

  /// Whether a horizontal drag reads the days; a long press always does.
  final bool dragReads;

  static const height = 168.0;

  /// Width of the line.
  static const stroke = 2.5;

  @override
  State<TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<TrendChart> {
  /// The value under the finger.
  int? _touched;

  @override
  void didUpdateWidget(TrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.values, oldWidget.values)) _touched = null;
  }

  void _clear() {
    if (_touched != null) setState(() => _touched = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.appColors;
    final faint = widget.highlighted
        ? colors.suPrimarioTenue
        : scheme.onSurfaceVariant;
    final line = widget.highlighted ? colors.suPrimarioTenue : scheme.primary;
    final scaler = AppTextScale.hubScalerOf(context);
    final small = theme.textTheme.labelMedium!.amount.copyWith(color: faint);
    final second = widget.secondValues;
    final all = [...widget.values, ...?second];
    final scale = TrendScale.of(all.reduce(math.min), all.reduce(math.max));

    TextPainter paint(InlineSpan text) => TextPainter(
      text: text,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();

    final ticks = [
      for (final tick in scale.ticks)
        paint(TextSpan(text: Money(tick).formatRounded(), style: small)),
    ];
    final left =
        ticks.fold<double>(0, (width, tick) => math.max(width, tick.width)) +
        AppSpacing.xs;
    final touched = _touched;
    TextPainter? reading;
    if (touched != null) {
      final onPill = widget.highlighted
          ? scheme.primaryContainer
          : scheme.onSurface;
      reading = paint(
        TextSpan(
          style: theme.textTheme.bodySmall!.amount.copyWith(color: onPill),
          children: [
            TextSpan(
              text: Money(widget.values[touched]).format(),
              style: theme.textTheme.bodySmall!.listAmount,
            ),
            TextSpan(text: ' · ${widget.dayLabelOf(touched)}'),
            if (second != null)
              TextSpan(
                text:
                    ' · ${widget.secondName.toLowerCase()} '
                    '${Money(second[touched]).format()}',
              ),
          ],
        ),
      );
    }

    final chart = LayoutBuilder(
      builder: (context, constraints) {
        final painter = _TrendPainter(
          values: widget.values,
          second: second,
          estimated: widget.estimated,
          scale: scale,
          ticks: ticks,
          left: left,
          touched: touched,
          reading: reading,
          line: line,
          faint: faint,
          pill: widget.highlighted
              ? colors.suPrimarioTenue
              : scheme.surfaceContainerHighest,
          dot: widget.highlighted ? scheme.primaryContainer : scheme.surface,
        );
        void read(Offset position) {
          final index = painter.indexAt(position.dx, constraints.maxWidth);
          if (index != _touched) setState(() => _touched = index);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => read(details.localPosition),
          onTapUp: (_) => _clear(),
          onTapCancel: _clear,
          onLongPressStart: (details) => read(details.localPosition),
          onLongPressMoveUpdate: (details) => read(details.localPosition),
          onLongPressEnd: (_) => _clear(),
          onLongPressCancel: _clear,
          onHorizontalDragStart: widget.dragReads
              ? (details) => read(details.localPosition)
              : null,
          onHorizontalDragUpdate: widget.dragReads
              ? (details) => read(details.localPosition)
              : null,
          onHorizontalDragEnd: widget.dragReads ? (_) => _clear() : null,
          onHorizontalDragCancel: widget.dragReads ? _clear : null,
          child: CustomPaint(
            size: Size(constraints.maxWidth, TrendChart.height),
            painter: painter,
          ),
        );
      },
    );

    Widget legend(String name, {required bool dashed}) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xxs,
      children: [
        CustomPaint(
          size: const Size(18, 4),
          painter: _KeyPainter(color: dashed ? faint : line, dashed: dashed),
        ),
        Text(name, textScaler: scaler, style: small),
      ],
    );

    return Semantics(
      container: true,
      label: widget.semanticLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xxs,
        children: [
          chart,
          Padding(
            padding: EdgeInsets.only(left: left),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.startLabel, textScaler: scaler, style: small),
                Text(widget.endLabel, textScaler: scaler, style: small),
              ],
            ),
          ),
          if (second != null)
            Padding(
              padding: EdgeInsets.only(left: left),
              child: Wrap(
                spacing: AppSpacing.md,
                children: [
                  legend(widget.valueName, dashed: false),
                  legend(widget.secondName, dashed: true),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// [source] in pieces [on] long, [off] apart.
Path _dashed(Path source, double on, double off) {
  final path = Path();
  for (final metric in source.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += on + off) {
      path.addPath(metric.extractPath(at, at + on), Offset.zero);
    }
  }
  return path;
}

class _TrendPainter extends CustomPainter {
  const new({
    required this.values,
    required this.second,
    required this.estimated,
    required this.scale,
    required this.ticks,
    required this.left,
    required this.touched,
    required this.reading,
    required this.line,
    required this.faint,
    required this.pill,
    required this.dot,
  });

  final List<int> values;
  final List<int>? second;
  final int estimated;
  final TrendScale scale;
  final List<TextPainter> ticks;

  /// Where the line starts, after the amounts.
  final double left;
  final int? touched;
  final TextPainter? reading;
  final Color line;
  final Color faint;
  final Color pill;

  /// Ring of the dot, as the background.
  final Color dot;

  static const _dotRadius = 5.5;
  static const _ring = 2.0;

  /// Over the line there is room for what the finger reads.
  static const _top = 40.0;
  static const _bottom = 12.0;

  double _right(double width) => width - _dotRadius - _ring;

  int indexAt(double dx, double width) =>
      ((dx - left) / (_right(width) - left) * (values.length - 1))
          .round()
          .clamp(0, values.length - 1);

  @override
  void paint(Canvas canvas, Size size) {
    final right = _right(size.width);
    double x(int index) => left + (right - left) * index / (values.length - 1);
    double y(int cents) =>
        _top +
        (size.height - _top - _bottom) *
            (scale.high - cents) /
            (scale.high - scale.low);

    final grid = Paint()
      ..color = faint.withValues(alpha: 0.28)
      ..strokeWidth = 1;
    for (final (index, tick) in scale.ticks.indexed) {
      final label = ticks[index];
      canvas.drawLine(Offset(left, y(tick)), Offset(right, y(tick)), grid);
      label.paint(
        canvas,
        Offset(left - AppSpacing.xs - label.width, y(tick) - label.height / 2),
      );
    }

    final points = [
      for (final (index, cents) in values.indexed) Offset(x(index), y(cents)),
    ];
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = TrendChart.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final area = Rect.fromLTRB(left, _top, right, size.height);
    canvas.drawPath(
      _curve(points)
        ..lineTo(right, size.height)
        ..lineTo(left, size.height)
        ..close(),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: 0.42), line.withValues(alpha: 0)],
        ).createShader(area),
    );
    if (second case final second?) {
      canvas.drawPath(
        _dashed(
          _curve([
            for (final (index, cents) in second.indexed)
              Offset(x(index), y(cents)),
          ]),
          6,
          4,
        ),
        Paint()
          ..color = faint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    // The dotted part joins the first value kept.
    final split = estimated.clamp(0, values.length - 1);
    if (split > 0) {
      canvas.drawPath(
        _dashed(_curve(points.sublist(0, split + 1)), 0.5, 4.5),
        stroke,
      );
    }
    if (split < values.length - 1) {
      canvas.drawPath(_curve(points.sublist(split)), stroke);
    }

    final marked = points[touched ?? values.length - 1];
    if (touched != null) {
      canvas.drawLine(
        Offset(marked.dx, _top - AppSpacing.xxs),
        Offset(marked.dx, size.height),
        Paint()
          ..color = faint
          ..strokeWidth = 1,
      );
    }
    canvas
      ..drawCircle(marked, _dotRadius + _ring, Paint()..color = dot)
      ..drawCircle(marked, _dotRadius, Paint()..color = line);
    if (reading case final reading?) {
      final width = reading.width + AppSpacing.sm * 2;
      final height = reading.height + AppSpacing.xs;
      // Two amounts and a day with its year can be wider than the chart.
      final fit = math.min(1, size.width / width).toDouble();
      final start = (marked.dx - width * fit / 2)
          .clamp(0, size.width - width * fit)
          .toDouble();
      canvas
        ..save()
        ..translate(start, 0)
        ..scale(fit)
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, width, height),
            Radius.circular(height / 2),
          ),
          Paint()..color = pill,
        );
      reading.paint(canvas, const Offset(AppSpacing.sm, AppSpacing.xxs));
      canvas.restore();
    }
  }

  /// A curve through [points] that never goes beyond them (monotone cubic).
  static Path _curve(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    if (points.length < 2) return path;
    final slopes = [
      for (var i = 0; i < points.length - 1; i++)
        (points[i + 1].dy - points[i].dy) / (points[i + 1].dx - points[i].dx),
    ];
    double tangent(int index) {
      if (index == 0) return slopes.first;
      if (index == points.length - 1) return slopes.last;
      final (before, after) = (slopes[index - 1], slopes[index]);
      return before * after <= 0 ? 0 : 2 * before * after / (before + after);
    }

    for (var i = 0; i < points.length - 1; i++) {
      final (from, to) = (points[i], points[i + 1]);
      final third = (to.dx - from.dx) / 3;
      path.cubicTo(
        from.dx + third,
        from.dy + tangent(i) * third,
        to.dx - third,
        to.dy - tangent(i + 1) * third,
        to.dx,
        to.dy,
      );
    }
    return path;
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) => true;
}

/// The key of a line in the legend.
class _KeyPainter extends CustomPainter {
  const new({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height / 2)
      ..lineTo(size.width, size.height / 2);
    canvas.drawPath(
      dashed ? _dashed(path, 6, 4) : path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = dashed ? 1.5 : TrendChart.stroke,
    );
  }

  @override
  bool shouldRepaint(_KeyPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashed != dashed;
}
