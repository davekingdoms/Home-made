import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/development/supabase_development_features_repository.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

const Set<DevelopmentFeature> _pets = {DevelopmentFeature.pets};
const _window = Size(390, 1600);

final Finder _row = find.byKey(const ValueKey('development-pets'));

bool _isOn(WidgetTester tester) => tester
    .widget<Switch>(find.descendant(of: _row, matching: find.byType(Switch)))
    .value;

Set<DevelopmentFeature> _shown(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SettingsScreen)))
        .read(developmentFeaturesProvider);

void main() {
  group('In sviluppo (I1)', () {
    testWidgets('starts off, and turns on and off for the household', (
      tester,
    ) async {
      final remote = FakeDevelopmentFeaturesRepository();
      final store = MemoryLocalStore();
      await pumpApp(
        tester,
        location: '/settings',
        window: _window,
        flavor: 'dev',
        development: remote,
        store: store,
      );
      expect(find.text('In sviluppo'), findsOneWidget);
      expect(find.text(developmentNote), findsOneWidget);
      expect(_isOn(tester), isFalse);

      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(_isOn(tester), isTrue);
      expect(_shown(tester), _pets);
      expect(remote.on, _pets);
      expect(store.values[developmentFeaturesKey(anna.id)], 'pets');

      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(_isOn(tester), isFalse);
      expect(_shown(tester), isEmpty);
      expect(remote.on, isEmpty);
    });

    testWidgets('shows what another member turned on', (tester) async {
      await pumpApp(
        tester,
        location: '/settings',
        window: _window,
        flavor: 'dev',
        development: FakeDevelopmentFeaturesRepository(_pets),
      );
      expect(_isOn(tester), isTrue);
    });

    testWidgets('goes back when it is not saved', (tester) async {
      final remote = FakeDevelopmentFeaturesRepository();
      await pumpApp(
        tester,
        location: '/settings',
        window: _window,
        flavor: 'dev',
        development: remote,
      );
      remote.error = offline;
      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(_isOn(tester), isFalse);
      expect(find.text(developmentOffline), findsOneWidget);

      remote.error = const PostgrestException(message: 'no', code: '42501');
      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(_isOn(tester), isFalse);
      expect(find.text(developmentFailed), findsOneWidget);
    });

    testWidgets('waits for the answer before another choice', (tester) async {
      final gate = Completer<void>();
      final remote = FakeDevelopmentFeaturesRepository()..setGate = gate;
      await pumpApp(
        tester,
        location: '/settings',
        window: _window,
        flavor: 'dev',
        development: remote,
      );
      await tester.tap(_row);
      await tester.pump();
      await tester.tap(_row);
      await tester.pump();
      expect(_isOn(tester), isTrue);

      gate.completeError(offline);
      await tester.pumpAndSettle();
      expect(_isOn(tester), isFalse);
      expect(remote.on, isEmpty);
    });

    test('are of the account: another one starts from its own', () async {
      final auth = FakeAuthRepository();
      final store = MemoryLocalStore();
      final remote = FakeDevelopmentFeaturesRepository(_pets);
      final container = ProviderContainer(
        overrides: [
          buildFlavorProvider.overrideWithValue('dev'),
          authRepositoryProvider.overrideWithValue(auth),
          localStoreProvider.overrideWithValue(store),
          developmentFeaturesRepositoryProvider.overrideWithValue(remote),
        ],
      );
      addTearDown(container.dispose);
      container.listen(developmentFeaturesProvider, (_, _) {});
      await container.read(developmentFeaturesProvider.notifier).refresh();
      expect(container.read(developmentFeaturesProvider), _pets);

      remote.error = offline;
      await auth.signOut();
      expect(container.read(developmentFeaturesProvider), isEmpty);

      auth.openSession(const SessionUser(id: 'user-carla', name: 'Carla'));
      await container.read(developmentFeaturesProvider.notifier).refresh();
      expect(container.read(developmentFeaturesProvider), isEmpty);
    });

    testWidgets('without network stays as it was', (tester) async {
      final store = MemoryLocalStore();
      await store.write(developmentFeaturesKey(anna.id), 'pets,gone');
      await pumpApp(
        tester,
        location: '/settings',
        window: _window,
        flavor: 'dev',
        development: FakeDevelopmentFeaturesRepository()..error = offline,
        store: store,
      );
      expect(_isOn(tester), isTrue);
    });

    for (final flavor in ['prod', null]) {
      testWidgets('is not in the app of flavor $flavor', (tester) async {
        // On for the household, and on this device: it does not matter.
        final remote = FakeDevelopmentFeaturesRepository(_pets);
        final store = MemoryLocalStore();
        await store.write(developmentFeaturesKey(anna.id), 'pets');
        await pumpApp(
          tester,
          location: '/settings',
          window: _window,
          flavor: flavor,
          development: remote,
          store: store,
        );
        expect(find.text('In sviluppo'), findsNothing);
        expect(_row, findsNothing);
        expect(_shown(tester), isEmpty);
        expect(remote.reads, 0);
      });
    }
  });

  test('reads, adds and removes the rows of the household', () async {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_example',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode([
            {'feature': 'pets'},
            // From a newer version of the app.
            {'feature': 'unknown'},
          ]),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final repository = SupabaseDevelopmentFeaturesRepository(client);

    expect(await repository.read(), _pets);
    await repository.set(DevelopmentFeature.pets, on: true);
    await repository.set(DevelopmentFeature.pets, on: false);

    final [read, add, remove] = requests;
    expect(read.method, 'GET');
    expect(add.method, 'POST');
    expect(add.url.queryParameters['on_conflict'], 'household_id,feature');
    expect(add.headers['Prefer'], contains('resolution=ignore-duplicates'));
    // The household is never sent: it comes from the session.
    expect(jsonDecode(add.body), {'feature': 'pets'});
    expect(remove.method, 'DELETE');
    expect(remove.url.queryParameters, {'feature': 'eq.pets'});
  });
}
