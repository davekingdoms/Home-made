import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// The walk of an animal in the hub house (`docs/spec/animali.md`, section
/// 3): one image with 12 frames of a walk cycle, in 4 columns and 3 rows,
/// the animal facing right with its feet on the bottom edge of the frame.
/// The images are written by `tools/animali/sprite.py`.
enum PetSprite {
  /// The yellow Labrador ("Miele").
  labradorYellow('assets/pets/labrador_yellow_walk.webp');

  new(this.asset);

  /// The image in the assets of the app.
  final String asset;

  static const int columns = 4;
  static const int rows = 3;
  static const int frameCount = columns * rows;

  /// The frames change 12 times a second: one walk cycle a second.
  static const int framesPerSecond = 12;

  /// How far the animal goes at each frame, in heights of the frame: its
  /// feet slip a little on the ground, as little as the frames allow.
  static const double stride = 0.04;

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
