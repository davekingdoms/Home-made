import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// The walk of an animal in the hub house (`docs/spec/animali.md`, section
/// 3): one image with the [frameCount] frames of a walk cycle, in [columns],
/// the animal facing right with its feet on the bottom edge of the frame.
/// The images are written by `tools/animali/sprite.py`.
enum PetSprite {
  /// The yellow Labrador ("Miele").
  labradorYellow(
    'assets/pets/labrador_yellow_walk.webp',
    nightBrightness: 0.55,
  ),

  /// The black Labrador ("Nero").
  labradorBlack('assets/pets/labrador_black_walk.webp', nightBrightness: 1.45),

  /// The chocolate Labrador ("Marrone").
  labradorChocolate(
    'assets/pets/labrador_chocolate_walk.webp',
    nightBrightness: 1.05,
  );

  new(this.asset, {required this.nightBrightness});

  /// The image in the assets of the app.
  final String asset;

  /// Brightness of the animal at night: a light coat gets darker, a dark one
  /// lighter, or it would be lost against the dark rooms.
  final double nightBrightness;

  static const int columns = 8;
  static const int frameCount = 26;
  static const int rows = (frameCount + columns - 1) ~/ columns;

  /// The frames change 24 times a second, as the weather: one walk cycle
  /// lasts a little more than a second.
  static const int framesPerSecond = 24;

  /// How far the animal goes at each frame, in heights of the frame: as much
  /// as the feet on the ground go back in the frames, so they do not slip.
  static const double stride = 0.0327;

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

  /// Where the frame [index] is in [image].
  static Rect frameRect(ui.Image image, int index) {
    final width = image.width / columns;
    final height = image.height / rows;
    final i = index % frameCount;
    return Rect.fromLTWH(
      i % columns * width,
      i ~/ columns * height,
      width,
      height,
    );
  }

  /// Width of a frame for a height of 1.
  static double aspectOf(ui.Image image) =>
      image.width / columns / (image.height / rows);
}
