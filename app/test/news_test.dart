import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/auth/unlock_screen.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/news/news.dart';
import 'package:homemade/features/news/news_screen.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:homemade/features/startup/startup_gate.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/news_fakes.dart';
import 'helpers/pump_app.dart';

/// The parts of a version, to compare two of them.
List<int> _parts(String version) => version.split('.').map(int.parse).toList();

void main() {
  usePhoneWindow();

  /// A device that saw the news up to [seen]; null: it never kept it.
  MemoryLocalStore storeWith(int? seen) {
    final store = MemoryLocalStore();
    if (seen != null) store.values[StartupGate.newsSeenKey] = '$seen';
    return store;
  }

  String? saved(MemoryLocalStore store) =>
      store.values[StartupGate.newsSeenKey];

  group('the news of the app', () {
    test('have growing numbers, the newest first', () {
      final numbers = [for (final entry in newsEntries) entry.number];
      expect(numbers, [for (var n = numbers.length; n > 0; n--) n]);
    });

    test('have a version not above the one of the app, in order', () {
      final app = RegExp(
        r'^version: ([\d.]+)',
        multiLine: true,
      ).firstMatch(File('pubspec.yaml').readAsStringSync())![1]!;
      var last = _parts(app);
      for (final entry in newsEntries) {
        final parts = _parts(entry.version);
        expect(parts, hasLength(3), reason: entry.title);
        final difference = [for (var i = 0; i < 3; i++) last[i] - parts[i]]
            .firstWhere((value) => value != 0, orElse: () => 0);
        expect(difference, greaterThanOrEqualTo(0), reason: entry.title);
        last = parts;
      }
    });

    test('have a title and a short text', () {
      for (final entry in newsEntries) {
        expect(entry.title, isNotEmpty);
        expect(entry.text.length, inInclusiveRange(1, 120));
      }
    });
  });

  group('after an update', () {
    testWidgets('only the news not seen show, and "Continua" ends them', (
      tester,
    ) async {
      final store = storeWith(1);
      final router = await pumpApp(tester, store: store, news: testNews);

      expect(router.location, newsPath);
      expect(find.text('Novità tre'), findsOneWidget);
      expect(find.text('Novità due'), findsOneWidget);
      expect(find.text('Novità uno'), findsNothing);
      expect(find.text('Versione 2.1.0'), findsOneWidget);
      expect(saved(store), '1');

      await tester.tap(find.text(newsContinueLabel));
      await tester.pumpAndSettle();
      expect(find.byType(HubScreen), findsOneWidget);
      expect(saved(store), '3');
    });

    testWidgets('back ends them too, without leaving the app', (tester) async {
      final store = storeWith(2);
      await pumpApp(tester, store: store, news: testNews);

      await systemBack(tester);
      expect(find.byType(HubScreen), findsOneWidget);
      expect(saved(store), '3');
    });

    testWidgets('from a version without news they all show', (tester) async {
      await pumpApp(tester, store: storeWith(null), news: testNews);

      expect(find.byType(UpdateNewsScreen), findsOneWidget);
      expect(find.text('Novità uno'), findsOneWidget);
    });

    testWidgets('they wait for the unlock', (tester) async {
      final lock = FakeDeviceLock(secure: true);
      await pumpApp(tester, store: storeWith(1), news: testNews, lock: lock);
      expect(find.byType(UnlockScreen), findsOneWidget);
      expect(find.text('Novità tre').hitTestable(), findsNothing);

      lock.answer(UnlockResult.unlocked);
      await tester.pumpAndSettle();
      expect(find.text('Novità tre').hitTestable(), findsOneWidget);
    });

    testWidgets('the screen asked for opens after them', (tester) async {
      final router = await pumpApp(
        tester,
        location: '/settings',
        store: storeWith(1),
        news: testNews,
      );
      expect(find.byType(UpdateNewsScreen), findsOneWidget);

      await tester.tap(find.text(newsContinueLabel));
      await tester.pumpAndSettle();
      expect(router.location, '/settings');
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('without new ones the hub opens', (tester) async {
      await pumpApp(tester, store: storeWith(3), news: testNews);

      expect(find.byType(HubScreen), findsOneWidget);
    });
  });

  testWidgets('a new installation has no news to read', (tester) async {
    final store = storeWith(null);
    final auth = FakeAuthRepository(signedIn: false);
    await pumpApp(tester, auth: auth, store: store, news: testNews);
    expect(saved(store), '3');

    auth.openSession();
    await tester.pumpAndSettle();
    expect(find.byType(HubScreen), findsOneWidget);
  });

  testWidgets('Info opens every news, version by version', (tester) async {
    final router = await pumpApp(
      tester,
      location: '/settings/info',
      store: storeWith(3),
      news: testNews,
    );

    await tester.tap(find.text('Novità'));
    await tester.pumpAndSettle();
    expect(router.location, '/settings/info/news');
    expect(find.byType(NewsScreen), findsOneWidget);
    expect(find.text('Versione 2.1.0'), findsOneWidget);
    expect(find.text('Versione 2.0.0'), findsOneWidget);
    expect(find.text('Novità uno'), findsOneWidget);

    await systemBack(tester);
    expect(router.location, '/settings/info');
  });
}
