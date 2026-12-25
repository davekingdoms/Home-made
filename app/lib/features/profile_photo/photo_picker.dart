import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'photo_picker.g.dart';

/// Asks the person for a photo; its bytes, or null when they close the
/// picker. It throws when the photo cannot be read.
typedef PhotoPicker = Future<Uint8List?> Function();

/// Opens the photo picker of the system, which gives the app only the photo
/// chosen: no permission is needed.
Future<Uint8List?> pickPhoto() async {
  // The photo picker of Android in place of the browser of the files.
  if (ImagePickerPlatform.instance case final ImagePickerAndroid android) {
    android.useAndroidPhotoPicker = true;
  }
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  try {
    return await file.readAsBytes();
  } finally {
    await _deleteCopy(file.path);
  }
}

/// On Android the picker copies the photo into the cache of the app and
/// leaves it there: the copy goes at once.
Future<void> _deleteCopy(String path) async {
  if (!Platform.isAndroid || !path.contains('/cache/')) return;
  try {
    await File(path).delete();
  } on FileSystemException catch (error) {
    developer.log(
      'delete photo copy failed: ${error.osError?.errorCode}',
      name: 'photo',
    );
  }
}

/// How the app asks for a photo; tests override it.
@Riverpod(keepAlive: true)
PhotoPicker photoPicker(Ref ref) => pickPhoto;
