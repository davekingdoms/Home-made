import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/links/file_sharer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  final file = SharedFile(
    name: 'movimenti-2031-11.csv',
    mimeType: 'text/csv',
    bytes: Uint8List.fromList([1, 2, 3]),
  );
  late Directory cache;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('file_sharer_test');
    addTearDown(() => cache.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => cache.path);
  });

  void onShare(Future<Object?> Function(MethodCall call) handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(share, handler);

  test('hands the file over, then deletes it', () async {
    List<int>? shared;
    onShare((call) async {
      final arguments = call.arguments as Map<Object?, Object?>;
      final path = (arguments['paths']! as List<Object?>).single! as String;
      expect(path, endsWith('/movimenti-2031-11.csv'));
      expect(arguments['mimeTypes'], ['text/csv']);
      shared = File(path).readAsBytesSync();
      return '';
    });
    expect(await const FileSharer().share(file), isTrue);
    expect(shared, [1, 2, 3]);
    expect(cache.listSync(), isEmpty);
  });

  test('a failure leaves nothing behind', () async {
    onShare((_) async => throw PlatformException(code: 'Share callback error'));
    expect(await const FileSharer().share(file), isFalse);
    expect(cache.listSync(), isEmpty);
  });

  test('leaving the account clears the copy of the plugin', () async {
    File('${cache.path}/share_plus/${file.name}').createSync(recursive: true);
    File('${cache.path}/other').createSync();
    await const FileSharer().clear();
    expect(cache.listSync().map((entry) => entry.path), [
      '${cache.path}/other',
    ]);
  });
}
