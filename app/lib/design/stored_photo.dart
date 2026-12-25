import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Reads the file of a photo, by its path.
typedef StoredPhotoLoader = Future<Uint8List> Function(String path);

/// Start of the address of a photo kept by the app, before the path of its
/// file: these files are private, and only [StoredPhotos] reads them.
const storedPhotoScheme = 'avatar:';

/// How the photos under it read the files of [storedPhotoScheme].
class StoredPhotos extends InheritedWidget {
  const new({required this.load, required super.child, super.key});

  final StoredPhotoLoader load;

  /// The loader above [context], if any.
  static StoredPhotoLoader? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoredPhotos>()?.load;

  @override
  bool updateShouldNotify(StoredPhotos oldWidget) => oldWidget.load != load;
}

/// The photo in the file at [path]. A file never changes, a new photo has a
/// new name: the image cache of Flutter keeps it by its path.
@immutable
class StoredPhoto extends ImageProvider<StoredPhoto> {
  const new(this.path, this.load);

  final String path;
  final StoredPhotoLoader load;

  @override
  Future<StoredPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    StoredPhoto key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _codec(key, decode),
    scale: 1,
    debugLabel: 'StoredPhoto',
  );

  static Future<ui.Codec> _codec(
    StoredPhoto key,
    ImageDecoderCallback decode,
  ) async {
    try {
      final bytes = await key.load(key.path);
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } on Object {
      // A failure is not kept: the next time the photo is read again.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is StoredPhoto && other.path == path;

  @override
  int get hashCode => path.hashCode;
}
