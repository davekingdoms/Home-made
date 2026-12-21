import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_house_model.dart';
import 'package:homemade/design/hub_house_scene.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';

const _phone = Size(358, 406);
const _expanded = Size(664, 752);

/// Pumps [house] on a card of the size [card], at the top left corner.
Future<void> _pump(
  WidgetTester tester,
  HubHouse house, {
  Size card = _phone,
  double textScale = 1,
  Brightness brightness = Brightness.dark,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(AppPalette.teal, brightness),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(size: card, child: house),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The round placeholder, or the pill: what is painted of the label.
Finder get _label =>
    find.descendant(of: find.byType(HubHouse), matching: find.byType(Ink));

Finder get _painting => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is HubHousePainter,
);

/// The pixels of the house, drawn by its painter alone.
Future<List<int>> _pixels(WidgetTester tester) async {
  final painter =
      tester.widget<CustomPaint>(_painting).painter! as HubHousePainter;
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), _phone);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    _phone.width.round(),
    _phone.height.round(),
  );
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

/// Whether the surface of the studio paints something while it is pressed.
Future<bool> _pressedPaints(WidgetTester tester) async {
  final touch = await tester.startGesture(
    HubHouseScene.of(_phone).studioZone.center,
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 200));
  final material =
      Material.of(tester.element(find.byType(InkWell).first)) as RenderBox;
  final anything = (paints..something((_, _) => true)) as Matcher;
  final painted = anything.matches(material, <dynamic, dynamic>{});
  await touch.up();
  await tester.pumpAndSettle();
  return painted;
}

void main() {
  setUpAll(loadAppFonts);

  group('model', () {
    test('the bounds are those of its polygons', () {
      final bounds = HubHouseModel.bounds;
      expect(bounds.left, closeTo(-18.72, 0.01));
      expect(bounds.right, closeTo(269.40, 0.01));
      expect(bounds.top, closeTo(-256.86, 0.01));
      expect(bounds.bottom, closeTo(10.76, 0.01));
      expect(HubHouseModel.bodyLeft, closeTo(-14, 0.01));
      expect(HubHouseModel.bodyRight, closeTo(233.04, 0.01));
    });

    test('the rooms fill the front, two by two', () {
      Rect of(HubRoom room) => room.bounds;
      expect(of(HubRoom.studio), const Rect.fromLTRB(-8, -140, 100, -74));
      expect(of(HubRoom.camera), const Rect.fromLTRB(100, -140, 208, -74));
      expect(of(HubRoom.cucina), const Rect.fromLTRB(-8, -66, 100, 0));
      expect(of(HubRoom.ingresso), const Rect.fromLTRB(100, -66, 208, 0));
    });
  });

  group('scene', () {
    for (final (card, scale, anchor, zone, stars, tufts, trees) in [
      (
        _phone,
        0.7691,
        const Offset(80.61, 287.01),
        const Rect.fromLTWH(82.61, 261.63, 89.06, 50.76),
        16,
        7,
        2,
      ),
      (_expanded, 2.0078, const Offset(88.05, 462.92), null, 52, 29, 1),
    ]) {
      test('on ${card.width} × ${card.height}', () {
        final scene = HubHouseScene.of(card);

        expect(scene.scale, closeTo(scale, 0.0001));
        expect(scene.studioLabelAnchor.dx, closeTo(anchor.dx, 0.02));
        expect(scene.studioLabelAnchor.dy, closeTo(anchor.dy, 0.02));
        if (zone != null) {
          expect(scene.studioZone.left, closeTo(zone.left, 0.02));
          expect(scene.studioZone.top, closeTo(zone.top, 0.02));
          expect(scene.studioZone.width, closeTo(zone.width, 0.02));
          expect(scene.studioZone.height, closeTo(zone.height, 0.02));
        }
        expect(scene.stars, hasLength(stars));
        expect(scene.tufts, hasLength(tufts));
        expect(scene.farTrees, hasLength(trees));
      });

      test('keeps its distances on ${card.width} × ${card.height}', () {
        final scene = HubHouseScene.of(card);
        for (final (i, star) in scene.stars.indexed) {
          expect(
            (star.center - scene.moon).distance,
            greaterThanOrEqualTo(scene.moonRadius + 18),
          );
          for (final other in scene.stars.skip(i + 1)) {
            expect(
              (star.center - other.center).distance,
              greaterThanOrEqualTo(30),
            );
          }
        }
        for (final (i, tuft) in scene.tufts.indexed) {
          expect((Offset.zero & card).contains(tuft), isTrue);
          for (final other in scene.tufts.skip(i + 1)) {
            expect((tuft - other).distance, greaterThanOrEqualTo(26));
          }
        }
      });
    }

    test('the same size gives the same scene, another size another one', () {
      final scene = HubHouseScene.of(_phone);
      final again = HubHouseScene.of(_phone);
      expect(again.stars, scene.stars);
      expect(again.tufts, scene.tufts);
      expect(again.farTrees, scene.farTrees);
      expect(HubHouseScene.of(const Size(359, 406)).stars, isNot(scene.stars));
    });

    test('a card without room for the house still has a scene', () {
      for (final card in const [Size(100, 180), Size(168, 400), Size(0, 200)]) {
        expect(HubHouseScene.of(card).scale, 0, reason: '$card');
      }
    });

    testWidgets('two drawings are equal', (tester) async {
      await _pump(tester, const HubHouse());
      await tester.runAsync(() async {
        final first = await _pixels(tester);
        expect(await _pixels(tester), first);
      });
    });
  });

  group('badge', () {
    for (final labels in HubHouseLabels.values) {
      testWidgets('is hidden at 0, and stops at 99 (${labels.name})', (
        tester,
      ) async {
        await _pump(tester, HubHouse(labels: labels));
        expect(find.text('0'), findsNothing);

        for (final (count, text) in [
          (1, '1'),
          (8, '8'),
          (99, '99'),
          (100, '99+'),
          (120, '99+'),
        ]) {
          await _pump(tester, HubHouse(unclassified: count, labels: labels));
          expect(find.text(text), findsOneWidget, reason: '$count');
        }
      });
    }
  });

  group('label', () {
    testWidgets('is left of the house, at the height of the studio', (
      tester,
    ) async {
      for (final (card, large, diameter) in [
        (_phone, false, 36.0),
        (_expanded, true, 40.0),
      ]) {
        final anchor = HubHouseScene.of(card).studioLabelAnchor;
        await _pump(
          tester,
          HubHouse(unclassified: 8, largeLabel: large, onOpenFinance: () {}),
          card: card,
        );
        final rect = tester.getRect(_label);
        expect(rect.size, Size.square(diameter));
        expect(rect.right, closeTo(anchor.dx, 0.01));
        expect(rect.center.dy, closeTo(anchor.dy, 0.01));
        final icon = tester.widget<Icon>(
          find.byIcon(Symbols.account_balance_wallet_rounded),
        );
        expect(icon.size, large ? 20 : 18);
      }
    });

    testWidgets('as text is a pill on the same anchor', (tester) async {
      await _pump(
        tester,
        const HubHouse(unclassified: 8, labels: HubHouseLabels.text),
      );
      final anchor = HubHouseScene.of(_phone).studioLabelAnchor;
      final rect = tester.getRect(_label);
      expect(rect.height, 20);
      expect(rect.right, closeTo(anchor.dx, 0.01));
      expect(rect.center.dy, closeTo(anchor.dy, 0.01));
      expect(find.text('Finanze'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('as text without a badge has 8 at both ends', (tester) async {
      await _pump(tester, const HubHouse(labels: HubHouseLabels.text));
      final anchor = HubHouseScene.of(_phone).studioLabelAnchor;
      final rect = tester.getRect(_label);
      final text = tester.getRect(find.text('Finanze'));
      expect(text.left - rect.left, closeTo(8, 0.01));
      expect(rect.right - text.right, closeTo(8, 0.01));
      expect(rect.right, closeTo(anchor.dx, 0.01));
    });

    testWidgets('never comes closer than 8 to the side of the card', (
      tester,
    ) async {
      for (final labels in HubHouseLabels.values) {
        for (final textScale in [1.0, 1.3, 2.0]) {
          for (final card in const [_phone, Size(300, 406), Size(230, 406)]) {
            await _pump(
              tester,
              HubHouse(unclassified: 120, labels: labels),
              card: card,
              textScale: textScale,
            );
            expect(
              tester.getRect(_label).left,
              greaterThanOrEqualTo(8 - 0.01),
              reason: '${labels.name} $textScale $card',
            );
            expect(tester.takeException(), isNull);
          }
        }
      }
    });

    testWidgets('moves over the wall when it has no room', (tester) async {
      await _pump(
        tester,
        const HubHouse(unclassified: 8, labels: HubHouseLabels.text),
        textScale: 1.3,
      );
      final rect = tester.getRect(_label);
      expect(rect.left, closeTo(8, 0.01));
      expect(
        rect.right,
        greaterThan(HubHouseScene.of(_phone).studioLabelAnchor.dx),
      );
    });

    testWidgets('grows with the text up to 130%, the placeholder does not', (
      tester,
    ) async {
      for (final (textScale, limited) in [(1.3, 1.3), (2.0, 1.3)]) {
        await _pump(
          tester,
          const HubHouse(unclassified: 8, labels: HubHouseLabels.text),
          textScale: textScale,
        );
        expect(tester.getSize(_label).height, closeTo(20 * limited, 0.01));

        await _pump(
          tester,
          const HubHouse(unclassified: 8),
          textScale: textScale,
        );
        expect(tester.getSize(_label), const Size.square(36));
      }
    });
  });

  group('touch', () {
    testWidgets('the studio and the label open Finance, once', (tester) async {
      for (final labels in HubHouseLabels.values) {
        var opened = 0;
        await _pump(
          tester,
          HubHouse(
            unclassified: 8,
            labels: labels,
            onOpenFinance: () => opened++,
          ),
        );
        await tester.tapAt(HubHouseScene.of(_phone).studioZone.center);
        await tester.pumpAndSettle();
        expect(opened, 1);

        await tester.tapAt(tester.getCenter(_label));
        await tester.pumpAndSettle();
        expect(opened, 2);
      }
    });

    testWidgets('both are touch targets, also on a low card', (tester) async {
      for (final card in const [_phone, Size(358, 200)]) {
        await _pump(
          tester,
          HubHouse(unclassified: 8, onOpenFinance: () {}),
          card: card,
        );
        final targets = find.byType(Pressable);
        expect(targets, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          final size = tester.getSize(targets.at(i));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
      }
    });

    testWidgets('nothing else reacts', (tester) async {
      var opened = 0;
      await _pump(
        tester,
        HubHouse(unclassified: 8, onOpenFinance: () => opened++),
      );
      final scene = HubHouseScene.of(_phone);
      final kennel = HubHouseModel.project(
        HubHouseModel.width + 45,
        0,
        HubHouseModel.depth + 14,
      );
      for (final point in [
        scene.place(HubRoom.cucina.bounds.center),
        scene.place(HubRoom.ingresso.bounds.center),
        scene.place(HubRoom.camera.bounds.center),
        scene.place(kennel),
        const Offset(60, 60),
        scene.moon,
        const Offset(200, 400),
      ]) {
        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(opened, 0, reason: '$point');
      }
    });

    testWidgets('without a callback there is no pressed state', (tester) async {
      await _pump(tester, const HubHouse(unclassified: 8));
      for (final well in tester.widgetList<InkWell>(find.byType(InkWell))) {
        expect(well.onTap, isNull);
      }
      expect(await _pressedPaints(tester), isFalse);

      // As a check of the check: with a callback the state shows.
      await _pump(tester, HubHouse(unclassified: 8, onOpenFinance: () {}));
      expect(await _pressedPaints(tester), isTrue);
    });
  });

  group('screen reader', () {
    List<SemanticsNode> nodes(WidgetTester tester, bool Function(String) test) {
      final found = <SemanticsNode>[];
      bool visit(SemanticsNode node) {
        if (test(node.label)) found.add(node);
        node.visitChildren(visit);
        return true;
      }

      visit(tester.getSemantics(find.byType(MaterialApp)));
      return found;
    }

    testWidgets('reads the image and one button', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final labels in HubHouseLabels.values) {
        for (final (count, label) in [
          (0, 'Finanze'),
          (8, 'Finanze, 8 da classificare'),
          (120, 'Finanze, 120 da classificare'),
        ]) {
          await _pump(
            tester,
            HubHouse(unclassified: count, labels: labels, onOpenFinance: () {}),
          );
          expect(
            tester.getSemantics(find.bySemanticsLabel(HubHouse.imageLabel)),
            matchesSemantics(label: HubHouse.imageLabel, isImage: true),
          );
          final all = nodes(tester, (text) => text.startsWith('Finanze'));
          expect(all, hasLength(1));
          expect(all.single.label, label);
          expect(all.single.flagsCollection.isButton, isTrue);
          // The badge and the icon are not read on their own.
          expect(nodes(tester, (text) => text == '$count'), isEmpty);
          expect(nodes(tester, (text) => text == '99+'), isEmpty);
        }
      }
      semantics.dispose();
    });

    testWidgets('the button opens Finance', (tester) async {
      final semantics = tester.ensureSemantics();
      var opened = 0;
      await _pump(tester, HubHouse(onOpenFinance: () => opened++));
      tester.semantics.tap(find.semantics.byLabel('Finanze'));
      expect(opened, 1);
      semantics.dispose();
    });

    testWidgets('without a callback there is no button', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const HubHouse(unclassified: 8));
      expect(
        nodes(tester, (_) => true).where((n) => n.flagsCollection.isButton),
        isEmpty,
      );
      semantics.dispose();
    });
  });

  testWidgets('under 180 nothing is drawn nor read', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final height in [0.0, 170.0, 179.9]) {
      await _pump(
        tester,
        HubHouse(unclassified: 8, onOpenFinance: () {}),
        card: Size(358, height),
      );
      expect(_painting, findsNothing, reason: '$height');
      expect(_label, findsNothing);
      expect(find.byType(Pressable), findsNothing);
      expect(find.bySemanticsLabel(HubHouse.imageLabel), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Finanze')), findsNothing);
    }

    await _pump(
      tester,
      HubHouse(unclassified: 8, onOpenFinance: () {}),
      card: const Size(358, HubHouse.minHeight),
    );
    expect(_painting, findsOneWidget);
    semantics.dispose();
  });

  testWidgets('it is still: no ticker after the first drawing', (tester) async {
    await _pump(tester, HubHouse(unclassified: 8, onOpenFinance: () {}));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the weather moves at 24 frames a second, and stops with the '
      'ticker mode', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget app({
      required bool ticking,
      CasaWeather weather = CasaWeather.rain,
    }) => MaterialApp(
      theme: buildAppTheme(AppPalette.teal, Brightness.dark),
      home: TickerMode(
        enabled: ticking,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: _phone,
            child: HubHouse(time: CasaTime.day, weather: weather),
          ),
        ),
      ),
    );
    HubHousePainter painter() =>
        tester.widget<CustomPaint>(_painting).painter! as HubHousePainter;

    await tester.pumpWidget(app(ticking: true));
    await tester.pump();
    final frames = painter().frames!;
    await tester.pump(const Duration(seconds: 1));
    expect(frames.value, HubHousePainter.framesPerSecond);
    expect(painter().colors.weather, CasaWeather.rain);

    // Covered by another screen: the ticker stops.
    await tester.pumpWidget(app(ticking: false));
    final stopped = frames.value;
    await tester.pump(const Duration(seconds: 2));
    expect(frames.value, stopped);
    expect(tester.binding.transientCallbackCount, 0);

    // A clear sky does not tick at all.
    await tester.pumpWidget(app(ticking: true, weather: CasaWeather.clear));
    await tester.pumpAndSettle();
    expect(painter().frames, isNull);
    expect(tester.binding.transientCallbackCount, 0);
  });

  test('snow settles on the house only when it snows, and the house keeps '
      'its size', () {
    final snowy = CasaColors.of(
      AppPalette.teal,
      CasaTime.day,
      CasaWeather.snow,
    );
    final clear = CasaColors.of(AppPalette.teal, CasaTime.day);
    final snowFills = HubHouseModel.shapes
        .map((shape) => shape.fill?.call(snowy))
        .where((color) => color == snowy.weatherColors.snow);
    expect(snowFills, isNotEmpty);
    for (final shape in HubHouseModel.shapes) {
      final fill = shape.fill?.call(clear);
      expect(fill == clear.weatherColors.snow, isFalse);
    }
    // Snow shapes have no vertices: they never widen the box of the house.
    final snowShapes = HubHouseModel.shapes.where(
      (shape) => shape.fill?.call(clear).a == 0,
    );
    expect(snowShapes, isNotEmpty);
    expect(snowShapes.every((shape) => shape.vertices.isEmpty), isTrue);
  });

  test('drops and flakes: about two hundred on a phone card, the same for '
      'the same card', () {
    final scene = HubHouseScene.of(_phone);
    expect(scene.drops.length, inInclusiveRange(150, 250));
    expect(scene.flakes.length, inInclusiveRange(150, 250));
    expect(HubHouseScene.of(_phone).drops, scene.drops);
    // The weather does not move the stars of the night.
    expect(scene.stars, isNotEmpty);
  });

  testWidgets('in the light theme it is the same night house', (tester) async {
    late List<int> dark;
    await _pump(tester, const HubHouse(unclassified: 8));
    await tester.runAsync(() async => dark = await _pixels(tester));

    await _pump(
      tester,
      const HubHouse(unclassified: 8),
      brightness: Brightness.light,
    );
    await tester.runAsync(() async => expect(await _pixels(tester), dark));
    final painter =
        tester.widget<CustomPaint>(_painting).painter! as HubHousePainter;
    expect(painter.colors.nightSky, casaNightSky[AppPalette.teal]);
    expect(
      painter.colors[CasaRole.tetto],
      CasaColors.of(AppPalette.teal)[CasaRole.tetto],
    );
  });

  testWidgets('the sky follows the time it is given, not the theme', (
    tester,
  ) async {
    await _pump(tester, const HubHouse(unclassified: 8, time: CasaTime.day));
    final painter =
        tester.widget<CustomPaint>(_painting).painter! as HubHousePainter;
    expect(painter.colors.time, CasaTime.day);
    expect(
      painter.colors.sky,
      CasaColors.of(AppPalette.teal, CasaTime.day).sky,
    );
    final ring = tester.widget<Ink>(_label).decoration! as ShapeDecoration;
    expect(
      (ring.shape as CircleBorder).side.color,
      CasaColors.of(AppPalette.teal, CasaTime.day).sky.top,
    );
  });

  test('the sun is above the roof: on the left at dawn, on the right at '
      'sunset, where the moon is by day', () {
    final scene = HubHouseScene.of(_phone);
    final roof = scene.place(HubHouseModel.bounds.topLeft).dy;
    expect(scene.sunAt(CasaTime.day), scene.moon);
    final dawn = scene.sunAt(CasaTime.dawn);
    final sunset = scene.sunAt(CasaTime.sunset);
    expect(dawn.dx, lessThan(_phone.width / 2));
    expect(sunset.dx, greaterThan(_phone.width / 2));
    expect(dawn.dy, sunset.dy);
    expect(dawn.dy + scene.moonRadius * 2.1, lessThanOrEqualTo(roof));
    expect(dawn.dy, greaterThanOrEqualTo(scene.moon.dy));
  });
}
