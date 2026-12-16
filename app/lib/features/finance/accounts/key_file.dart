import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'key_file.g.dart';

/// Largest key file the app reads: the same limit as `eb-credentials`.
const int maxPrivateKeyBytes = 16 * 1024;

final _pemHeader = RegExp('-----BEGIN [A-Z ]*PRIVATE KEY-----');

/// The private key chosen with the file picker, held in memory only until
/// it is sent.
@immutable
class PickedKey {
  const new({required this.fileName, required this.pem});

  /// Name of the file, shown under the button.
  final String fileName;

  /// The text of the key: never in a log, never on disk.
  final String pem;

  /// Never the key: this may end up in a log.
  @override
  String toString() => 'PickedKey()';
}

/// Why a chosen file is not taken.
class KeyFileRejected implements Exception {
  const new();

  @override
  String toString() => 'KeyFileRejected()';
}

/// Asks the person for the key file; null when she closes the picker.
///
/// It throws [KeyFileRejected] when the file is larger than
/// [maxPrivateKeyBytes], is not text or has no `PRIVATE KEY` header.
typedef KeyFilePicker = Future<PickedKey?> Function();

/// The private key in [bytes], or null when they are not one: at most
/// [maxPrivateKeyBytes], UTF-8 text with a `PRIVATE KEY` header.
String? privateKeyOf(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > maxPrivateKeyBytes) return null;
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return null;
  }
  return _pemHeader.hasMatch(text) ? text : null;
}

/// Opens the file picker of the system, with no filter on the type:
/// Android often does not know `.pem` files and would hide them.
Future<PickedKey?> pickKeyFile() async {
  final XFile? file;
  try {
    file = await openFile();
  } on PlatformException catch (error) {
    developer.log('pick key failed: ${error.code}', name: 'banks');
    return null;
  }
  if (file == null) return null;
  try {
    if (await file.length() > maxPrivateKeyBytes) {
      throw const KeyFileRejected();
    }
    final pem = privateKeyOf(await file.readAsBytes());
    if (pem == null) throw const KeyFileRejected();
    return PickedKey(fileName: file.name, pem: pem);
  } finally {
    await _deleteCopy(file.path);
  }
}

/// On Android the picker copies the chosen file into a folder of its own
/// in the cache of the app, and leaves it there: the copy goes at once, so
/// that the key never stays on the disk of the phone.
Future<void> _deleteCopy(String path) async {
  if (!Platform.isAndroid || path.isEmpty) return;
  final copy = File(path);
  final folder = copy.parent;
  if (!folder.path.contains('/cache/')) return;
  try {
    await folder.delete(recursive: true);
  } on FileSystemException catch (error) {
    developer.log(
      'delete key copy failed: ${error.osError?.errorCode}',
      name: 'banks',
    );
  }
}

/// How the app picks the key file; tests override it.
@Riverpod(keepAlive: true)
KeyFilePicker keyFilePicker(Ref ref) => pickKeyFile;
