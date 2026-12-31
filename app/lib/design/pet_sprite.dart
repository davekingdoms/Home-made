import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:homemade/design/hub_house_model.dart';

/// A pose of an animal in the hub house, its walk or its sleep
/// (`docs/spec/animali.md`, section 3): one image with the [frameCount]
/// frames of a cycle, in [columns], the animal facing right with its feet on
/// the bottom edge of the frame.
/// The images are written by `tools/animali/sprite.py`.
enum PetSprite {
  /// The yellow Labrador ("Miele").
  labradorYellow(
    'assets/pets/labrador_yellow_walk.webp',
    frameCount: 26,
    stride: 0.0327,
  ),

  /// The black Labrador ("Nero").
  labradorBlack(
    'assets/pets/labrador_black_walk.webp',
    frameCount: 26,
    stride: 0.0327,
  ),

  /// The chocolate Labrador ("Marrone").
  labradorChocolate(
    'assets/pets/labrador_chocolate_walk.webp',
    frameCount: 26,
    stride: 0.0327,
  ),

  /// The yellow Labrador with its soft toy.
  labradorYellowToy(
    'assets/pets/labrador_toy_yellow_walk.webp',
    frameCount: 33,
    stride: 0.02,
  ),

  /// The black Labrador with its soft toy.
  labradorBlackToy(
    'assets/pets/labrador_toy_black_walk.webp',
    frameCount: 33,
    stride: 0.02,
  ),

  /// The chocolate Labrador with its soft toy.
  labradorChocolateToy(
    'assets/pets/labrador_toy_chocolate_walk.webp',
    frameCount: 33,
    stride: 0.02,
  ),

  /// The yellow Labrador asleep: one breath, 60 frames.
  labradorYellowAsleep(
    'assets/pets/labrador_yellow_sleep.webp',
    frameCount: 60,
    stride: 0,
    height: 14.6,
  ),

  /// The black Labrador asleep: one breath, 60 frames.
  labradorBlackAsleep(
    'assets/pets/labrador_black_sleep.webp',
    frameCount: 60,
    stride: 0,
    height: 14.6,
  ),

  /// The chocolate Labrador asleep: one breath, 60 frames.
  labradorChocolateAsleep(
    'assets/pets/labrador_chocolate_sleep.webp',
    frameCount: 60,
    stride: 0,
    height: 14.6,
  );

  new(
    this.asset, {
    required this.frameCount,
    required this.stride,
    this.height = HubHouseModel.dogHeight,
  });

  /// The image in the assets of the app.
  final String asset;

  /// The frames of one walk cycle.
  final int frameCount;

  /// How far the animal goes at each frame, in heights of the frame: as much
  /// as the feet on the ground go back in the frames, so they do not slip.
  final double stride;

  /// Height of a frame in the hub house, in units of its model.
  final double height;

  /// Whether the animal sleeps: it stays in one place.
  bool get sleeps => stride == 0;

  /// The same animal asleep, always without its toy.
  PetSprite get asleep => switch (this) {
    labradorYellow ||
    labradorYellowToy ||
    labradorYellowAsleep => labradorYellowAsleep,
    labradorBlack ||
    labradorBlackToy ||
    labradorBlackAsleep => labradorBlackAsleep,
    labradorChocolate ||
    labradorChocolateToy ||
    labradorChocolateAsleep => labradorChocolateAsleep,
  };

  static const int columns = 8;

  int get _rows => (frameCount + columns - 1) ~/ columns;

  /// The frames change 24 times a second, as the weather: one walk cycle
  /// lasts a little more than a second.
  static const int framesPerSecond = 24;

  static final Map<PetSprite, ui.Image> _images = {};
  static final Map<PetSprite, Future<ui.Image>> _loading = {};

  /// The image, once [load] has finished.
  ui.Image? get image => _images[this];

  /// Reads and decodes the image, once.
  Future<ui.Image> load() => _loading.putIfAbsent(this, () async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return _images[this] = frame.image;
  });

  /// Where the frame [index] is in [image], one of this walk.
  Rect frameRect(ui.Image image, int index) {
    final width = image.width / columns;
    final height = image.height / _rows;
    final i = index % frameCount;
    return Rect.fromLTWH(
      i % columns * width,
      i ~/ columns * height,
      width,
      height,
    );
  }

  /// Width of a frame for a height of 1.
  double aspectOf(ui.Image image) =>
      image.width / columns / (image.height / _rows);
}
