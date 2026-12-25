import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/stored_photo.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/profile_photo/photo_crop.dart';
import 'package:homemade/features/profile_photo/photo_crop_screen.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/profile_photo/profile_photo_picker.dart';
import 'package:homemade/features/profile_photo/supabase_profile_photo_repository.dart';
import 'package:homemade/features/startup/supabase_account_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

const _userId = '00000000-0000-4000-8000-00000000a001';
const _googleUrl = 'https://example.com/anna.png';

/// Anna with a photo of Google, which the tests cannot load: the initial
/// shows in its place.
const _annaWithPhoto = SessionUser(
  id: 'user-anna',
  name: 'Anna',
  email: 'anna@esempio.test',
  avatarUrl: _googleUrl,
);

/// An invented picture: red on the left half, blue on the right one.
Uint8List _picture({int width = 80, int height = 40}) {
  final image = img.Image(width: width, height: height);
  for (final pixel in image) {
    pixel.setRgb(
      pixel.x < width / 2 ? 255 : 0,
      0,
      pixel.x < width / 2 ? 0 : 255,
    );
  }
  return img.encodePng(image);
}

/// Lets the engine decode and draw, which needs the real time.
Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.text(changePhotoLabel));
  await tester.pumpAndSettle();
  expect(find.text(photoSheetTitle), findsOneWidget);
}

/// The tile of the sheet with [title].
Semantics _tile(WidgetTester tester, String title) => tester.widget<Semantics>(
  find
      .ancestor(
        of: find.text(title),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected != null,
        ),
      )
      .first,
);

/// A client signed in as [_userId], whose requests [handler] answers.
Future<SupabaseClient> _client(
  List<http.Request> requests,
  http.Response Function(http.Request request) handler,
) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'placeholder',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      requests.add(request);
      final response = handler(request);
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        headers: response.headers,
        request: request,
      );
    }),
  );
  addTearDown(client.dispose);
  String part(Object? json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  const expiry = 4102444800;
  await client.auth.recoverSession(
    jsonEncode({
      'access_token':
          '${part({'alg': 'none'})}.'
          '${part({'sub': _userId, 'exp': expiry})}.x',
      'token_type': 'bearer',
      'refresh_token': 'placeholder',
      'expires_in': 3600,
      'expires_at': expiry,
      'user': {
        'id': _userId,
        'aud': 'authenticated',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'created_at': '2031-01-01T00:00:00Z',
      },
    }),
  );
  return client;
}

http.Response _json(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// Answers the bucket with the two files in it.
http.Response _server(http.Request request) => switch (request.url.path) {
  '/storage/v1/object/list/avatars' => _json([
    for (final name in ['old.jpg', 'older.jpg'])
      {
        'name': name,
        'id': name,
        'updated_at': '2031-01-01T00:00:00Z',
        'created_at': '2031-01-01T00:00:00Z',
        'last_accessed_at': '2031-01-01T00:00:00Z',
        'metadata': <String, Object?>{},
      },
  ]),
  '/storage/v1/object/avatars' => _json(<Object?>[]),
  '/rest/v1/profiles' => http.Response('', 204),
  '/rest/v1/rpc/delete_my_demo_account' => http.Response('', 204),
  _ => _json({'Key': 'avatars/x', 'Id': 'x'}),
};

void main() {
  group('the photo of a profile', () {
    test('is the one its source tells', () {
      expect(profilePhotoUrl({'avatar_url': _googleUrl}), _googleUrl);
      expect(
        profilePhotoUrl({'avatar_url': _googleUrl, 'avatar_source': 'google'}),
        _googleUrl,
      );
      expect(
        profilePhotoUrl({'avatar_url': null, 'avatar_source': 'google'}),
        isNull,
      );
      expect(
        profilePhotoUrl({'avatar_url': _googleUrl, 'avatar_source': 'initial'}),
        isNull,
      );
      expect(
        profilePhotoUrl({
          'avatar_url': _googleUrl,
          'avatar_source': 'upload',
          'avatar_path': 'a/b.jpg',
        }),
        'avatar:a/b.jpg',
      );
      expect(ProfilePhotoSource.of(null), ProfilePhotoSource.initial);
      expect(ProfilePhotoSource.of(_googleUrl), ProfilePhotoSource.google);
      expect(
        ProfilePhotoSource.of('avatar:a/b.jpg'),
        ProfilePhotoSource.upload,
      );
    });

    testWidgets('comes from the files of the app, or is the initial', (
      tester,
    ) async {
      final asked = <String>[];
      Future<void> pump(String path) => tester.pumpWidget(
        MaterialApp(
          home: StoredPhotos(
            load: (path) async {
              asked.add(path);
              return path == 'a/good.jpg'
                  ? _picture()
                  : throw Exception('not found');
            },
            child: Center(
              child: AccountPhoto(name: 'Anna', url: 'avatar:$path'),
            ),
          ),
        ),
      );

      await pump('a/good.jpg');
      await _settle(
        tester,
        () => tester.any(
          find.byWidgetPredicate(
            (widget) => widget is RawImage && widget.image != null,
          ),
        ),
      );
      expect(asked, ['a/good.jpg']);
      expect(find.byType(CookieAvatar), findsNothing);

      await pump('a/missing.jpg');
      await _settle(tester, () => tester.any(find.byType(CookieAvatar)));
      expect(asked, ['a/good.jpg', 'a/missing.jpg']);
      expect(find.byType(CookieAvatar), findsOneWidget);
    });
  });

  group('the crop', () {
    const frame = CropFrame(image: Size(800, 400), diameter: 200);

    test('starts from the centre, on the whole short side', () {
      expect(frame.source, const Rect.fromLTWH(200, 0, 400, 400));
      expect(frame.photoRect.size, const Size(400, 200));
    });

    test('never leaves the photo', () {
      final right = frame.transformed(delta: const Offset(-999, -999));
      expect(right.source, const Rect.fromLTWH(400, 0, 400, 400));
      final zoomed = frame.transformed(ratio: 2);
      expect(zoomed.source, const Rect.fromLTWH(300, 100, 200, 200));
      expect(
        zoomed.transformed(delta: const Offset(999, 999)).source.topLeft,
        Offset.zero,
      );
    });

    test('zooms between the short side and five times', () {
      expect(frame.transformed(ratio: 0.1).zoom, 1);
      expect(frame.transformed(ratio: 99).zoom, CropFrame.maxZoom);
    });

    test('keeps the point under the fingers', () {
      const focal = Offset(40, 0);
      Offset under(CropFrame frame) =>
          frame.source.center + focal / frame.scale;
      expect(
        under(frame.transformed(focal: focal, ratio: 2)),
        within(distance: 0.001, from: under(frame)),
      );
    });

    test('keeps the same square on a circle of another size', () {
      final moved = frame.transformed(ratio: 2, delta: const Offset(30, 0));
      expect(
        moved.resized(300).source,
        within<Rect>(distance: 0.001, from: moved.source),
      );
    });

    testWidgets('gives a JPEG of 512 without the rest of the photo', (
      tester,
    ) async {
      final jpeg = await tester.runAsync(() async {
        final photo = await decodePhoto(_picture());
        final jpeg = await cropPhoto(photo, const Rect.fromLTWH(40, 0, 40, 40));
        photo.dispose();
        return jpeg;
      });

      final image = img.decodeJpg(jpeg!)!;
      expect((image.width, image.height), (512, 512));
      final pixel = image.getPixel(256, 256);
      expect(pixel.b, greaterThan(200));
      expect(pixel.r, lessThan(60));
      expect(image.exif.isEmpty, isTrue);
    });

    testWidgets('decodes a large photo smaller', (tester) async {
      final size = await tester.runAsync(() async {
        final photo = await decodePhoto(_picture(width: 4096, height: 1024));
        final size = (photo.width, photo.height);
        photo.dispose();
        return size;
      });
      expect(size, (2048, 512));
    });
  });

  group('I2', () {
    testWidgets('has no "Foto di Google" without one, and ticks the initial', (
      tester,
    ) async {
      await pumpApp(tester, location: '/settings/account');
      await _openSheet(tester);

      expect(find.text('Foto di Google'), findsNothing);
      expect(_tile(tester, 'Iniziale').properties.selected, isTrue);
      expect(_tile(tester, 'Foto tua').properties.selected, isFalse);
    });

    testWidgets('goes to the initial and back to Google', (tester) async {
      final photos = FakeProfilePhotoRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        auth: FakeAuthRepository(user: _annaWithPhoto),
        hub: FakeHubRepository(hubData(avatarUrl: _googleUrl)),
        photos: photos,
      );
      await _openSheet(tester);
      expect(_tile(tester, 'Foto di Google').properties.selected, isTrue);

      await tester.tap(find.text('Iniziale'));
      await tester.pumpAndSettle();
      expect(photos.choices.single, isA<InitialPhotoChoice>());
      expect(find.text('Foto salvata'), findsOneWidget);
      expect(tester.widget<AccountPhoto>(_photo).url, isNull);

      await _openSheet(tester);
      expect(_tile(tester, 'Iniziale').properties.selected, isTrue);
      await tester.tap(find.text('Foto di Google'));
      await tester.pumpAndSettle();
      expect(
        photos.choices.last,
        isA<GooglePhotoChoice>().having((c) => c.url, 'url', _googleUrl),
      );
      expect(tester.widget<AccountPhoto>(_photo).url, _googleUrl);
    });

    testWidgets('saves again the choice it shows, which may be an old one', (
      tester,
    ) async {
      final photos = FakeProfilePhotoRepository();
      await pumpApp(tester, location: '/settings/account', photos: photos);
      await _openSheet(tester);
      await tester.tap(find.text('Iniziale'));
      await tester.pumpAndSettle();
      expect(photos.choices.single, isA<InitialPhotoChoice>());
    });

    testWidgets('crops and saves an own photo', (tester) async {
      final photos = FakeProfilePhotoRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        photos: photos,
        photoPicker: () async => _picture(),
      );
      await _openSheet(tester);
      await tester.tap(find.text('Foto tua'));
      await _settle(tester, () => tester.any(find.byType(PhotoCropScreen)));
      expect(find.text(cropTitle), findsOneWidget);
      expect(find.text(cropHelp), findsOneWidget);

      // To the right half of the picture, the blue one.
      await tester.timedDragFrom(
        tester.getCenter(find.byType(PhotoCropScreen)),
        const Offset(-390, 0),
        const Duration(milliseconds: 200),
      );
      await tester.pump();
      await tester.tap(find.text(usePhotoLabel));
      await _settle(tester, () => photos.choices.isNotEmpty);

      final bytes = (photos.choices.single as OwnPhotoChoice).bytes;
      expect(img.decodeJpg(bytes)!.getPixel(20, 256).b, greaterThan(200));
      expect(find.byType(PhotoCropScreen), findsNothing);
      expect(tester.widget<AccountPhoto>(_photo).bytes, bytes);
      expect(find.text('Foto salvata'), findsOneWidget);
    });

    testWidgets('going back while it crops closes only "Ritaglia"', (
      tester,
    ) async {
      final photos = FakeProfilePhotoRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        photos: photos,
        photoPicker: () async => _picture(),
      );
      await _openSheet(tester);
      await tester.tap(find.text('Foto tua'));
      await _settle(tester, () => tester.any(find.byType(PhotoCropScreen)));
      await tester.tap(find.text(usePhotoLabel));
      await tester.tap(find.text('Annulla'));
      // The crop ends while the screen still slides away.
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PhotoCropScreen), findsNothing);
      expect(find.byType(ProfilePhotoButton), findsOneWidget);
      expect(photos.choices, isEmpty);
    });

    testWidgets('leaves "Ritaglia" without a photo', (tester) async {
      final photos = FakeProfilePhotoRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        photos: photos,
        photoPicker: () async => _picture(),
      );
      await _openSheet(tester);
      await tester.tap(find.text('Foto tua'));
      await _settle(tester, () => tester.any(find.byType(PhotoCropScreen)));
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      expect(find.byType(PhotoCropScreen), findsNothing);
      expect(photos.choices, isEmpty);
    });

    testWidgets('says when the file is not a photo', (tester) async {
      Uint8List? bytes;
      await pumpApp(
        tester,
        location: '/settings/account',
        photoPicker: () async => bytes ?? (throw Exception('not readable')),
      );
      for (final file in [
        Uint8List.fromList([1, 2, 3]),
        null,
      ]) {
        bytes = file;
        await _openSheet(tester);
        await tester.tap(find.text('Foto tua'));
        await _settle(tester, () => tester.any(find.text(photoNotReadable)));
        expect(find.text(photoNotReadable), findsOneWidget);
      }
      expect(find.byType(PhotoCropScreen), findsNothing);
    });

    testWidgets('says why a choice is not saved', (tester) async {
      final photos = FakeProfilePhotoRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        auth: FakeAuthRepository(user: _annaWithPhoto),
        hub: FakeHubRepository(hubData(avatarUrl: _googleUrl)),
        photos: photos,
      );
      for (final (error, message) in [
        (TimeoutException('x'), 'Serve la connessione'),
        (
          const StorageException('x', statusCode: '403'),
          'Foto non salvata. Riprova.',
        ),
      ]) {
        photos.error = error;
        await _openSheet(tester);
        await tester.tap(find.text('Iniziale'));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(tester.widget<AccountPhoto>(_photo).url, _googleUrl);
      }
    });
  });

  group('A3', () {
    Future<void> goOn(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Continua'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Continua'));
      await tester.pumpAndSettle();
    }

    testWidgets('saves the initial with the profile', (tester) async {
      final accounts = FakeAccountRepository(status: newAccount);
      await pumpApp(
        tester,
        location: '/welcome',
        auth: FakeAuthRepository(user: _annaWithPhoto),
        accounts: accounts,
      );
      await _openSheet(tester);
      await tester.tap(find.text('Iniziale'));
      await tester.pumpAndSettle();
      expect(tester.widget<AccountPhoto>(_photo).url, isNull);
      await goOn(tester);

      final save = accounts.saves.single;
      expect(save.avatarSource, ProfilePhotoSource.initial);
      expect(save.avatarUrl, _googleUrl);
      expect(save.avatarPath, isNull);
    });

    testWidgets('uploads an own photo only at "Continua", and once', (
      tester,
    ) async {
      final accounts = FakeAccountRepository(status: newAccount)
        ..saveError = TimeoutException('x');
      final photos = FakeProfilePhotoRepository();
      await pumpApp(
        tester,
        location: '/welcome',
        auth: FakeAuthRepository(user: _annaWithPhoto),
        accounts: accounts,
        photos: photos,
        photoPicker: () async => _picture(),
      );
      await _openSheet(tester);
      await tester.tap(find.text('Foto tua'));
      await _settle(tester, () => tester.any(find.byType(PhotoCropScreen)));
      await tester.tap(find.text(usePhotoLabel));
      await _settle(tester, () => !tester.any(find.byType(PhotoCropScreen)));
      expect(tester.widget<AccountPhoto>(_photo).bytes, isNotNull);
      expect(photos.uploads, isEmpty);

      await goOn(tester);
      expect(photos.uploads, hasLength(1));
      accounts.saveError = null;
      await tester.tap(find.text('Continua'));
      await tester.pumpAndSettle();

      expect(photos.uploads, hasLength(1));
      expect(accounts.saves.single.avatarSource, ProfilePhotoSource.upload);
      expect(accounts.saves.single.avatarPath, 'user-anna/1.jpg');
    });
  });

  group('on Supabase', () {
    test('an own photo is uploaded, shown, and the old ones go', () async {
      final requests = <http.Request>[];
      final client = await _client(requests, _server);

      await SupabaseProfilePhotoRepository(client)
          .save(OwnPhotoChoice(Uint8List.fromList([1, 2])));

      final [upload, profile, list, remove] = requests;
      expect(
        upload.url.path,
        matches('^/storage/v1/object/avatars/$_userId/[0-9a-f-]{36}\\.jpg\$'),
      );
      expect(profile.method, 'PATCH');
      expect(profile.url.queryParameters['id'], 'eq.$_userId');
      expect(jsonDecode(profile.body), {
        'avatar_source': 'upload',
        'avatar_path': upload.url.path.split('/avatars/').last,
      });
      expect((jsonDecode(list.body) as Map)['prefix'], _userId);
      expect(remove.method, 'DELETE');
      expect(jsonDecode(remove.body), {
        'prefixes': ['$_userId/old.jpg', '$_userId/older.jpg'],
      });
    });

    test(
      'Google saves its address, and a failed deletion is no error',
      () async {
        final requests = <http.Request>[];
        final client = await _client(
          requests,
          (request) => request.url.path.startsWith('/storage')
              ? _json({'message': 'x', 'error': 'x', 'statusCode': '500'}, 400)
              : _server(request),
        );

        await SupabaseProfilePhotoRepository(client)
            .save(const GooglePhotoChoice(_googleUrl));

        expect(jsonDecode(requests.first.body), {
          'avatar_source': 'google',
          'avatar_path': null,
          'avatar_url': _googleUrl,
        });
      },
    );

    test('a demo account deletes its photos first', () async {
      final requests = <http.Request>[];
      final client = await _client(requests, _server);

      await SupabaseAccountRepository(client).deleteDemoAccount();

      expect(
        [for (final request in requests) request.url.path],
        [
          '/storage/v1/object/list/avatars',
          '/storage/v1/object/avatars',
          '/rest/v1/rpc/delete_my_demo_account',
        ],
      );
    });
  });
}

/// The photo of I2 and A3.
Finder get _photo => find.descendant(
  of: find.byType(ProfilePhotoButton),
  matching: find.byType(AccountPhoto),
);
