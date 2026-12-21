import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:homemade/design/hub_house_scene.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// How the rooms of the hub house are labelled.
enum HubHouseLabels {
  /// A round placeholder with the icon of the section.
  icons,

  /// A pill with the name of the section.
  text,
}

/// The house of the hub (B1, `docs/spec/hub.md`): a doll's house under the
/// sky of [time] and [weather], in the light theme too, with the studio lit
/// for Finance and the other rooms dark and empty. The house is still; only
/// the weather moves, at 24 frames a second, and never stops while it shows.
///
/// The sky follows the real hour, not the theme of the app
/// (`docs/spec/stile.md`, section 9.4).
///
/// It fills the box it is given, which must be bounded; under [minHeight] it
/// draws nothing.
class HubHouse extends StatelessWidget {
  const new({
    this.unclassified = 0,
    this.labels = HubHouseLabels.icons,
    this.largeLabel = false,
    this.onOpenFinance,
    this.time = CasaTime.night,
    this.weather = CasaWeather.clear,
    super.key,
  });

  /// The time of the day of the sky.
  final CasaTime time;

  /// The weather of the sky.
  final CasaWeather weather;

  /// Transactions to classify, on the badge; hidden at 0.
  final int unclassified;

  final HubHouseLabels labels;

  /// Whether the placeholder is the one of an expanded window.
  final bool largeLabel;

  /// Opens Finance. Without it nothing reacts and there is no button.
  final VoidCallback? onOpenFinance;

  /// Under this height the house is not drawn, nor read.
  static const double minHeight = 180;

  static const String imageLabel =
      'Casa: lo studio acceso è Finanze, le altre stanze sono vuote';

  String get _buttonLabel =>
      unclassified > 0 ? 'Finanze, $unclassified da classificare' : 'Finanze';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxHeight < minHeight) return const SizedBox.shrink();
      final size = constraints.biggest;
      assert(size.isFinite, 'The house needs a bounded box');
      return SizedBox.fromSize(
        size: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.hubCard),
          child: AppTextScale.clamp(
            maxScaleFactor: AppTextScale.hubMax,
            child: _buildCard(context, HubHouseScene.of(size)),
          ),
        ),
      );
    },
  );

  Widget _buildCard(BuildContext context, HubHouseScene scene) {
    final scheme = Theme.of(context).colorScheme;
    final zone = scene.studioZone;
    final icons = labels == HubHouseLabels.icons;

    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            container: true,
            image: true,
            label: imageLabel,
            child: RepaintBoundary(
              child: _HouseCanvas(
                scene: scene,
                colors: context.casaColors.at(time, weather),
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: Rect.fromCenter(
            center: zone.center,
            width: math.max(zone.width, AppSizes.minTouchTarget),
            height: math.max(zone.height, AppSizes.minTouchTarget),
          ),
          child: _NightStates(
            color: scheme.tertiary,
            child: Pressable(
              onTap: onOpenFinance,
              semanticLabel: _buttonLabel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.textField),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        // The studio has its button: the label repeats it for the finger.
        Positioned.fill(
          child: ExcludeSemantics(
            child: CustomSingleChildLayout(
              delegate: _LabelLayout(
                anchor: scene.studioLabelAnchor,
                // The placeholder is centred in its touch target.
                inset: icons
                    ? (AppSizes.minTouchTarget -
                              _Placeholder.diameter(large: largeLabel)) /
                          2
                    : 0,
              ),
              child: _NightStates(
                color: scheme.onTertiary,
                child: Pressable(
                  onTap: onOpenFinance,
                  child: Align(
                    alignment: icons ? Alignment.center : Alignment.centerRight,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: icons
                        ? _Placeholder(
                            large: largeLabel,
                            count: unclassified,
                            ring: context.casaColors.at(time, weather).sky.top,
                          )
                        : _Pill(count: unclassified),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The painting of the house, with a ticker while the weather moves. The
/// ticker follows [TickerMode]: it stops when the hub is covered by another
/// screen, and the system stops it when the app is in the background.
class _HouseCanvas extends StatefulWidget {
  const new({required this.scene, required this.colors});

  final HubHouseScene scene;
  final CasaColors colors;

  @override
  State<_HouseCanvas> createState() => _HouseCanvasState();
}

class _HouseCanvasState extends State<_HouseCanvas>
    with SingleTickerProviderStateMixin {
  /// The frame of the motion: it changes 24 times a second.
  final ValueNotifier<int> _frames = ValueNotifier(0);
  Ticker? _ticker;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(_HouseCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    final moves = widget.colors.weather.moves;
    if (moves && _ticker == null) {
      _ticker = createTicker((elapsed) {
        _frames.value =
            elapsed.inMicroseconds *
            HubHousePainter.framesPerSecond ~/
            Duration.microsecondsPerSecond;
      })..start();
    } else if (!moves && _ticker != null) {
      _ticker!.dispose();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: HubHousePainter(
      widget.scene,
      widget.colors,
      frames: widget.colors.weather.moves ? _frames : null,
    ),
  );
}

/// The states of what can be tapped on the house, which is always dark: the
/// layer in [color] and the focus ring in the accent, in the light theme
/// too.
class _NightStates extends StatelessWidget {
  const new({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layer = color.withValues(alpha: AppOpacities.stateLayer);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          secondary: theme.colorScheme.tertiary,
        ),
        highlightColor: layer,
        splashColor: layer,
        focusColor: layer,
        hoverColor: layer,
      ),
      child: child,
    );
  }
}

/// Puts the label with its right side on [anchor] and centred on its height,
/// unless it would come too close to the left side of the card: then it
/// moves right, over the wall.
class _LabelLayout extends SingleChildLayoutDelegate {
  const new({required this.anchor, required this.inset});

  final Offset anchor;

  /// Space of the touch target around the visible label, on each side.
  final double inset;

  static const double _margin = AppSpacing.xs;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    math.max(_margin - inset, anchor.dx + inset - childSize.width),
    anchor.dy - childSize.height / 2,
  );

  @override
  bool shouldRelayout(_LabelLayout oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.inset != inset;
}

/// The round label, with its badge on a corner.
class _Placeholder extends StatelessWidget {
  const new({required this.large, required this.count, required this.ring});

  final bool large;
  final int count;

  /// The colour of the ring that detaches it from the sky.
  final Color ring;

  /// Its size does not follow the text.
  static double diameter({required bool large}) => large ? 40 : 36;

  static const double _border = 2;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;
    final side = BorderSide(color: ring, width: _border);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // On the surface, so that the state layer shows above it.
        Ink(
          width: diameter(large: large),
          height: diameter(large: large),
          decoration: ShapeDecoration(
            color: scheme.tertiary,
            shape: CircleBorder(side: side),
          ),
          child: Center(
            child: Icon(
              Symbols.account_balance_wallet_rounded,
              size: large ? AppSizes.iconSmall : AppSizes.iconHouse,
              color: scheme.onTertiary,
            ),
          ),
        ),
        if (count > 0)
          Positioned(
            // Measured from the inner side of the border of the label.
            top: _border - 7,
            right: _border - 9,
            child: _Badge(
              count: count,
              height: 18,
              fontSize: 10,
              padding: 5,
              color: colors.badge,
              onColor: colors.onBadge,
              side: side,
            ),
          ),
      ],
    );
  }
}

/// The label with the name of the section, and its badge after it.
class _Pill extends StatelessWidget {
  const new({required this.count});

  final int count;

  /// Height with the text at 100%; it grows with the text.
  static const double _height = 20;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.appColors;
    final style = theme.textTheme.labelSmall!;
    return Ink(
      height: _scaled(context, _height, style.fontSize!),
      // The badge comes closer to the end than the text.
      padding: EdgeInsets.only(left: 8, right: count > 0 ? 3 : 8),
      decoration: ShapeDecoration(
        color: scheme.tertiary,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xxs,
        children: [
          Text(
            'Finanze',
            maxLines: 1,
            softWrap: false,
            style: style.copyWith(color: scheme.onTertiary, height: 1),
          ),
          if (count > 0)
            _Badge(
              count: count,
              height: 14,
              fontSize: 9,
              padding: 4,
              color: colors.badge,
              onColor: colors.onBadge,
            ),
        ],
      ),
    );
  }
}

/// The number of transactions to classify, up to 99. It grows with the text.
class _Badge extends StatelessWidget {
  const new({
    required this.count,
    required this.height,
    required this.fontSize,
    required this.padding,
    required this.color,
    required this.onColor,
    this.side = BorderSide.none,
  });

  final int count;

  /// Height with the text at 100%, and width at least.
  final double height;
  final double fontSize;
  final double padding;
  final Color color;
  final Color onColor;
  final BorderSide side;

  @override
  Widget build(BuildContext context) {
    final scaledHeight = _scaled(context, height, fontSize);
    return Container(
      height: scaledHeight,
      constraints: BoxConstraints(minWidth: scaledHeight),
      padding: EdgeInsets.symmetric(horizontal: padding),
      decoration: ShapeDecoration(
        color: color,
        shape: StadiumBorder(side: side),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          count > 99 ? '99+' : '$count',
          maxLines: 1,
          softWrap: false,
          style: Theme.of(context).textTheme.labelSmall!.amount
              .copyWith(color: onColor, fontSize: fontSize, height: 1),
        ),
      ),
    );
  }
}

/// [length] grown as the text of [fontSize] does.
double _scaled(BuildContext context, double length, double fontSize) =>
    length * MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
