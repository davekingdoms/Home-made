import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Pages side by side that follow the finger, as tall as the tallest one
/// (a `PageView` needs a height). The dots are [PageDots].
class SwipePages extends StatefulWidget {
  const new({
    required this.page,
    required this.onPage,
    required this.children,
    super.key,
  });

  final int page;
  final ValueChanged<int> onPage;
  final List<Widget> children;

  @override
  State<SwipePages> createState() => _SwipePagesState();
}

class _SwipePagesState extends State<SwipePages>
    with SingleTickerProviderStateMixin {
  /// Speed that changes the page, in dp a second.
  static const _flingSpeed = 300.0;

  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.page.toDouble(),
  );

  int get _last => widget.children.length - 1;

  @override
  void didUpdateWidget(SwipePages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) _settle(widget.page);
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _settle(int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = page.toDouble();
      return;
    }
    _position.animateTo(
      page.toDouble(),
      duration: AppDurations.medium,
      curve: AppCurves.enter,
    );
  }

  void _end(double speed) {
    final position = _position.value;
    final page = switch (speed) {
      < -_flingSpeed => position.floor() + 1,
      > _flingSpeed => position.ceil() - 1,
      _ => position.round(),
    }.clamp(0, _last);
    if (page == widget.page) {
      _settle(page);
    } else {
      widget.onPage(page);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _last == 0
          ? null
          : (details) => _position.value =
                (_position.value - details.delta.dx / constraints.maxWidth)
                    .clamp(0, _last.toDouble()),
      onHorizontalDragEnd: _last == 0
          ? null
          : (details) => _end(details.velocity.pixelsPerSecond.dx),
      onHorizontalDragCancel: _last == 0 ? null : () => _settle(widget.page),
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _position,
          builder: (context, _) => Stack(
            children: [
              for (final (index, child) in widget.children.indexed)
                // Drawn only while in view, but always measured.
                Visibility(
                  key: ValueKey(index),
                  visible: (_position.value - index).abs() < 1,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: FractionalTranslation(
                    translation: Offset(index - _position.value, 0),
                    child: SizedBox(width: constraints.maxWidth, child: child),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The dots of a [SwipePages]: a tap opens the page.
class PageDots extends StatelessWidget {
  const new({
    required this.labels,
    required this.page,
    required this.onPage,
    super.key,
  });

  /// One for each page, for the screen reader.
  final List<String> labels;
  final int page;
  final ValueChanged<int> onPage;

  static const _dot = 8.0;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final (index, label) in labels.indexed)
          Semantics(
            label: label,
            button: true,
            selected: index == page,
            inMutuallyExclusiveGroup: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onPage(index),
              child: SizedBox(
                width: AppSizes.minTouchTarget / 2,
                height: AppSizes.minTouchTarget,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: index == page
                          ? color
                          : color.withValues(
                              alpha: AppOpacities.disabledContent,
                            ),
                    ),
                    child: const SizedBox.square(dimension: _dot),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
