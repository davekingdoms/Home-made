import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:homemade/design/hub_house_scene.dart';
import 'package:homemade/design/pet_sprite.dart';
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
/// for Finance and the other rooms dark and empty. The house is still; the
/// weather moves, at 24 frames a second, and never stops while it shows.
///
/// The [dog] of the household sleeps in the studio at night. In the other
/// hours it walks on the lawn, under a clear or cloudy sky or in the fog
/// ([poseOf]): across the card from left to right, then off the card for 20
/// to 40 seconds, then back from right to left, and so on.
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
    this.dog,
    this.stillDog,
    this.kennelOpen = false,
    this.petsToDo = 0,
    this.onOpenPets,
    super.key,
  });

  /// Whether the section Animali is there: without the tape in front of the
  /// kennel.
  final bool kennelOpen;

  /// Reminders of the animals to do, for the screen reader.
  final int petsToDo;

  /// Opens Animali from the kennel. Without it the kennel does not react.
  final VoidCallback? onOpenPets;

  /// The walk of the dog of the household, if it has a drawn one.
  final PetSprite? dog;

  /// For the catalog of the components: the [dog] stands still at this
  /// point of its walk, from 0 to 1, in its first frame; asleep, it does not
  /// breathe.
  final double? stillDog;

  /// The pose of [dog] in the house at [time] under [weather]. At night it
  /// sleeps in the studio, whatever the weather. In the other hours it walks
  /// with a clear or cloudy sky or in the fog, which stays behind the house;
  /// in the rain or the snow it is not there.
  static PetSprite? poseOf(PetSprite? dog, CasaTime time, CasaWeather weather) {
    if (time == CasaTime.night) return dog?.asleep;
    return weather.showsSky || weather == CasaWeather.fog ? dog : null;
  }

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

  static const String imageLabelWithPets =
      'Casa: lo studio acceso è Finanze, la cuccia in giardino è Animali, le '
      'altre stanze sono vuote';

  String get _petsLabel =>
      petsToDo > 0 ? 'Animali, $petsToDo da fare' : 'Animali';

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
    final icons = labels == HubHouseLabels.icons;

    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            container: true,
            image: true,
            label: kennelOpen ? imageLabelWithPets : imageLabel,
            child: RepaintBoundary(
              child: _HouseCanvas(
                scene: scene,
                colors: context.casaColors.at(time, weather),
                dog: poseOf(dog, time, weather),
                stillDog: stillDog,
                tape: !kennelOpen,
              ),
            ),
          ),
        ),
        _zone(scene.studioZone, onOpenFinance, _buttonLabel, scheme.tertiary),
        if (onOpenPets != null)
          _zone(scene.kennelZone, onOpenPets, _petsLabel, scheme.tertiary),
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

  /// A button over [zone], as large as a finger needs.
  static Widget _zone(
    Rect zone,
    VoidCallback? onTap,
    String label,
    Color color,
  ) => Positioned.fromRect(
    rect: Rect.fromCenter(
      center: zone.center,
      width: math.max(zone.width, AppSizes.minTouchTarget),
      height: math.max(zone.height, AppSizes.minTouchTarget),
    ),
    child: _NightStates(
      color: color,
      child: Pressable(
        onTap: onTap,
        semanticLabel: label,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.textField),
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

/// The painting of the house, with a ticker while the weather moves or the
/// dog walks. The ticker follows [TickerMode]: it stops when the hub is
/// covered by another screen, and the system stops it when the app is in the
/// background. While the dog is off the card and the weather is still, there
/// is no ticker.
class _HouseCanvas extends StatefulWidget {
  const new({
    required this.scene,
    required this.colors,
    required this.tape,
    this.dog,
    this.stillDog,
  });

  final bool tape;
  final HubHouseScene scene;
  final CasaColors colors;
  final PetSprite? dog;
  final double? stillDog;

  @override
  State<_HouseCanvas> createState() => _HouseCanvasState();
}

class _HouseCanvasState extends State<_HouseCanvas>
    with SingleTickerProviderStateMixin {
  /// The frame of the motion of the weather.
  final ValueNotifier<int> _frames = ValueNotifier(0);

  /// The dog, while it is on the lawn or asleep in the studio.
  final ValueNotifier<HubDogStep?> _dog = ValueNotifier(null);

  late final Ticker _ticker = createTicker(_tick);
  final math.Random _random = math.Random();

  /// The time of the last tick.
  Duration _elapsed = Duration.zero;

  /// How long the dog has walked in this crossing, or slept; null while it
  /// is off the card.
  Duration? _walked;
  bool _leftToRight = true;

  /// A longer step between two ticks is a gap (the hub was covered, the app
  /// was in the background): the dog goes on from where it stopped.
  static const Duration _maxStep = Duration(milliseconds: 100);

  /// Whether the image of the dog is being read.
  bool _loading = false;

  /// The wait off the card before the dog comes back.
  Timer? _pause;

  static const Duration minPause = Duration(seconds: 20);
  static const Duration maxPause = Duration(seconds: 40);

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(_HouseCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dog != widget.dog) _stopDog();
    _update();
  }

  void _update() {
    final dog = widget.dog;
    final image = dog?.image;
    final still = widget.stillDog;
    if (dog != null && image == null && !_loading) {
      _loading = true;
      unawaited(
        dog.load().then((_) {
          _loading = false;
          if (mounted) setState(_update);
        }, onError: (Object _) => _loading = false),
      );
    }
    if (dog == null || image == null) {
      _stopDog();
    } else if (still != null) {
      _stopDog();
      _dog.value = HubDogStep(
        sprite: dog,
        frame: 0,
        position: still,
        leftToRight: true,
      );
    } else if (_walked == null && _pause == null) {
      _startWalk();
    }
    _updateTicker();
  }

  void _updateTicker() {
    final needed = widget.colors.weather.moves || _walked != null;
    if (needed && !_ticker.isActive) {
      _elapsed = Duration.zero;
      _ticker.start();
    } else if (!needed && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final step = elapsed - _elapsed;
    _elapsed = elapsed;
    const fps = HubHousePainter.framesPerSecond;
    if (widget.colors.weather.moves) {
      _frames.value =
          elapsed.inMicroseconds * fps ~/ Duration.microsecondsPerSecond;
    }
    final walked = _walked;
    final dog = widget.dog;
    final image = dog?.image;
    if (walked == null || dog == null || image == null) return;
    final now = walked + (step > _maxStep ? Duration.zero : step);
    _walked = now;
    // The dog moves at the steps of the weather, as its frames.
    final steps = now.inMicroseconds * fps ~/ Duration.microsecondsPerSecond;
    final frame = steps * PetSprite.framesPerSecond ~/ fps;
    if (dog.sleeps) {
      _dog.value = HubDogStep.asleep(
        sprite: dog,
        frame: frame % dog.frameCount,
      );
      return;
    }
    final position =
        steps /
        fps *
        widget.scene.dogSpeed(dog) /
        widget.scene.dogWalk(dog, image);
    if (position >= 1) {
      _endWalk();
      return;
    }
    _dog.value = HubDogStep(
      sprite: dog,
      frame: frame,
      position: position,
      leftToRight: _leftToRight,
    );
  }

  /// The dog starts crossing the card.
  void _startWalk() => _walked = Duration.zero;

  /// The dog has gone out of the card: it comes back from the other side
  /// after a pause.
  void _endWalk() {
    _walked = null;
    _dog.value = null;
    _leftToRight = !_leftToRight;
    final pause = minPause + (maxPause - minPause) * _random.nextDouble();
    _pause = Timer(pause, () {
      _pause = null;
      _startWalk();
      _updateTicker();
    });
    _updateTicker();
  }

  void _stopDog() {
    _pause?.cancel();
    _pause = null;
    _walked = null;
    _leftToRight = true;
    _dog.value = null;
  }

  @override
  void dispose() {
    _pause?.cancel();
    _ticker.dispose();
    _frames.dispose();
    _dog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: HubHousePainter(
      widget.scene,
      widget.colors,
      frames: widget.colors.weather.moves ? _frames : null,
      dog: widget.dog == null ? null : _dog,
      tape: widget.tape,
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
