import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Side of the photo saved, in pixels.
const croppedPhotoSide = 512;

/// Longest side a photo is decoded at: more would only fill the memory.
const _decodeLimit = 2048;

const _jpegQuality = 85;

/// Decodes [bytes], upright as its EXIF data say, at most [_decodeLimit] on
/// the longest side. It throws when they are not a picture.
Future<ui.Image> decodePhoto(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final ratio = _decodeLimit / math.max(width, height);
      return ratio >= 1
          ? const ui.TargetImageSize()
          : ui.TargetImageSize(
              width: math.max(1, (width * ratio).round()),
              height: math.max(1, (height * ratio).round()),
            );
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Where a photo stands under the circle of "Ritaglia": the circle always
/// stays inside the photo.
@immutable
class CropFrame {
  /// A photo of [image] pixels, centred, as large as the circle of
  /// [diameter] needs.
  const new({
    required this.image,
    required this.diameter,
    this.zoom = 1,
    this.offset = ui.Offset.zero,
  });

  static const double maxZoom = 5;

  final ui.Size image;
  final double diameter;

  /// 1 with the short side of the photo as long as the circle.
  final double zoom;

  /// From the centre of the circle to the centre of the photo.
  final ui.Offset offset;

  /// Points of the screen for each pixel of the photo.
  double get scale => diameter / image.shortestSide * zoom;

  /// The photo on the screen, from the centre of the circle.
  ui.Rect get photoRect => ui.Rect.fromCenter(
    center: offset,
    width: image.width * scale,
    height: image.height * scale,
  );

  /// The square of the photo around the circle, in its pixels.
  ui.Rect get source => ui.Rect.fromCenter(
    center: image.center(ui.Offset.zero) - offset / scale,
    width: diameter / scale,
    height: diameter / scale,
  );

  /// The photo moved by [delta] and [ratio] times as large, with the point
  /// under [focal] still under it.
  CropFrame transformed({
    ui.Offset focal = ui.Offset.zero,
    ui.Offset delta = ui.Offset.zero,
    double ratio = 1,
  }) {
    final next = (zoom * ratio).clamp(1.0, maxZoom);
    final moved = focal - (focal - offset) * (next / zoom) + delta;
    return _with(next, moved);
  }

  /// The same crop on a circle of another size, after a rotation.
  CropFrame resized(double diameter) => diameter == this.diameter
      ? this
      : CropFrame(
          image: image,
          diameter: diameter,
          zoom: zoom,
          offset: offset * (diameter / this.diameter),
        );

  CropFrame _with(double zoom, ui.Offset offset) {
    final scale = diameter / image.shortestSide * zoom;
    final freeX = math.max(0, image.width * scale - diameter) / 2;
    final freeY = math.max(0, image.height * scale - diameter) / 2;
    return CropFrame(
      image: image,
      diameter: diameter,
      zoom: zoom,
      offset: ui.Offset(
        offset.dx.clamp(-freeX, freeX),
        offset.dy.clamp(-freeY, freeY),
      ),
    );
  }
}

/// The square [source] of [photo] as a JPEG of [croppedPhotoSide]: only the
/// pixels, none of the data of the original file (place, date, device).
Future<Uint8List> cropPhoto(ui.Image photo, ui.Rect source) async {
  const side = croppedPhotoSide;
  final target = ui.Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble());
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    // JPEG has no transparency.
    ..drawColor(const ui.Color.fromRGBO(255, 255, 255, 1), ui.BlendMode.src)
    ..drawImageRect(
      photo,
      source,
      target,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final picture = recorder.endRecording();
  final cropped = await picture.toImage(side, side);
  picture.dispose();
  final data = await cropped.toByteData();
  cropped.dispose();
  if (data == null) throw StateError('no pixels');
  return img.encodeJpg(
    img.Image.fromBytes(
      width: side,
      height: side,
      bytes: data.buffer,
      numChannels: 4,
    ),
    quality: _jpegQuality,
  );
}
