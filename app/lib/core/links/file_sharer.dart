import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:share_plus/share_plus.dart';

part 'file_sharer.g.dart';

/// A file made by the app, to hand to the share sheet of the system.
@immutable
class SharedFile {
  const new({required this.name, required this.mimeType, required this.bytes});

  final String name;
  final String mimeType;
  final Uint8List bytes;
}

/// Hands a file to the share sheet of the system. The file lives in the
/// private cache of the app only as long as it takes.
class FileSharer {
  const new();

  /// The folder of the files to share, and the one where `share_plus` keeps
  /// its copy for the app that receives it, until the next one.
  static const _own = 'exports';
  static const _plugin = 'share_plus';

  /// Opens the share sheet with [file]; false when it could not. It never
  /// throws: a failure is logged with its type only.
  Future<bool> share(SharedFile file) async {
    try {
      final folder = Directory('${(await getTemporaryDirectory()).path}/$_own');
      try {
        await folder.create(recursive: true);
        final path = '${folder.path}/${file.name}';
        await File(path).writeAsBytes(file.bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(files: [XFile(path, mimeType: file.mimeType)]),
        );
      } finally {
        await _delete(folder);
      }
      return true;
    } on Object catch (error) {
      developer.log('share failed: ${error.runtimeType}', name: 'links');
      return false;
    }
  }

  /// Deletes what the last sharing left, when the user leaves the account.
  Future<void> clear() async {
    try {
      final cache = (await getTemporaryDirectory()).path;
      await _delete(Directory('$cache/$_own'));
      await _delete(Directory('$cache/$_plugin'));
    } on Object catch (error) {
      developer.log('clear failed: ${error.runtimeType}', name: 'links');
    }
  }

  static Future<void> _delete(Directory folder) async {
    if (folder.existsSync()) await folder.delete(recursive: true);
  }
}

/// How the app shares a file; tests override it.
@Riverpod(keepAlive: true)
FileSharer fileSharer(Ref ref) => const FileSharer();
