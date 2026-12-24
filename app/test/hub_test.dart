import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/fitted_line.dart';
import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_header.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_section_card.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/design/quick_tiles.dart';
import 'package:homemade/features/dev/component_catalog.dart';
import 'package:homemade/features/hub/finance_section.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/features/hub/hub_view.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// The app as it hides and comes back.
void _leaveAndReturn(WidgetTester tester) => tester.binding
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

final _nine40 = DateTime(2031, 12, 6, 9, 40);

HubState _state(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(HubView)))
        .read(hubControllerProvider);

Future<GoRouter> _pump(
  WidgetTester tester, {
  HubData? data,
  FakeHubRepository? hub,
  Size window = const Size(390, 844),
  MemoryLocalStore? store,
  FakeAuthRepository? auth,
  DateTime Function()? wallClock,
}) => pumpApp(
  tester,
  hub: hub ?? FakeHubRepository(data),
  window: window,
  store: store,
  auth: auth,
  now: _nine40,
  wallClock: wallClock,
);

/// The view alone, with [sections] of example, in [window].
Future<void> _pumpView(
  WidgetTester tester, {
  required Size window,
  int sections = 1,
  double textScale = 1,
  String? status,
}) async {
  setWindow(tester, window);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(AppPalette.teal, Brightness.dark),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(
        body: HubView(
          header: HubHeader(
            date: 'Sab 6 dic',
            householdName: 'Casa Esempio',
            name: 'Anna',
            status: status,
          ),
          sections: exampleHubSections.take(sections).toList(),
          unclassified: 8,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  group('numbers', () {
    testWidgets('are read when the hub opens and when the app comes back', (
      tester,
    ) async {
      final hub = FakeHubRepository();
      await _pump(tester, hub: hub);
      expect(hub.reads, [_nine40]);

      hub.data = hubData(unclassified: 3);
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(hub.reads, hasLength(2));
      expect(
        find.descendant(of: find.byType(CookieTile), matching: find.text('3')),
        findsOneWidget,
      );

      // Never at intervals.
      await tester.pump(const Duration(hours: 1));
      expect(hub.reads, hasLength(2));
    });

    testWidgets('are read when another screen gives way to the hub', (
      tester,
    ) async {
      final hub = FakeHubRepository()..error = offline;
      final router = await _pump(tester, hub: hub);
      expect(find.text('Non aggiornato'), findsOneWidget);

      // Not under the other screens.
      await tester.tap(find.byType(HubFeatureCard));
      await tester.pumpAndSettle();
      router.go('/finance/transactions');
      await tester.pumpAndSettle();
      router.go('/settings');
      await tester.pumpAndSettle();
      expect(hub.reads, hasLength(1));

      hub
        ..error = null
        ..data = hubData(unclassified: 3);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.location, '/');
      expect(hub.reads, hasLength(2));
      expect(find.text('Non aggiornato'), findsNothing);
      expect(
        find.descendant(of: find.byType(CookieTile), matching: find.text('3')),
        findsOneWidget,
      );
    });

    testWidgets('stay when the read on the way back fails', (tester) async {
      final hub = FakeHubRepository();
      final router = await _pump(tester, hub: hub);
      router.go('/finance/summary');
      await tester.pumpAndSettle();

      hub.error = offline;
      router.go('/');
      await tester.pumpAndSettle();
      expect(hub.reads, hasLength(2));
      expect(find.text('Offline · dati delle 9:40'), findsOneWidget);
      expect(find.text('Devi'), findsOneWidget);
    });

    testWidgets('stay, with the time, when the network goes', (tester) async {
      final hub = FakeHubRepository();
      var now = _nine40;
      await _pump(tester, hub: hub, wallClock: () => now);

      hub.error = offline;
      now = now.add(const Duration(hours: 2));
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Offline · dati delle 9:40'), findsOneWidget);
      expect(find.text('Devi'), findsOneWidget);

      hub.error = null;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Offline'), findsNothing);
    });

    testWidgets('are "—" without any to show', (tester) async {
      final hub = FakeHubRepository()..error = offline;
      final router = await _pump(tester, hub: hub);

      expect(find.text('Non aggiornato'), findsOneWidget);
      expect(find.text('Offline'), findsNothing);
      // The card, the cookie and the pill.
      expect(find.text(unknownValue), findsNWidgets(3));
      expect(find.text('Il tuo saldo'), findsOneWidget);
      expect(find.byType(HubBars), findsNothing);
      expect(find.text('Le tue spese di dicembre'), findsOneWidget);

      await tester.tap(find.byType(PillTile));
      await tester.pumpAndSettle();
      expect(router.location, '/finance/summary/balances');
    });

    testWidgets('stay, not updated, after an error of the server', (
      tester,
    ) async {
      final hub = FakeHubRepository();
      await _pump(tester, hub: hub);

      hub.error = serverError;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Non aggiornato'), findsOneWidget);
      expect(find.text('Devi'), findsOneWidget);
    });

    testWidgets('are not waited for longer than 8 seconds', (tester) async {
      final hub = FakeHubRepository()..gate = Completer<void>();
      await _pump(tester, hub: hub);
      expect(_state(tester).freshness, HubFreshness.loading);

      await tester.pump(HubController.readTimeout);
      await tester.pump();
      expect(find.text('Non aggiornato'), findsOneWidget);
    });

    testWidgets('of an older read are ignored', (tester) async {
      final first = Completer<void>();
      final hub = FakeHubRepository(hubData(unclassified: 1))..gate = first;
      await _pump(tester, hub: hub);
      hub.gate = null;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      final state = _state(tester);

      first.complete();
      await tester.pumpAndSettle();
      expect(_state(tester), same(state));
    });

    testWidgets('of a slow read show after a newer one that fails', (
      tester,
    ) async {
      final slow = Completer<void>();
      final hub = FakeHubRepository()..gate = slow;
      await _pump(tester, hub: hub);
      hub
        ..gate = null
        ..error = offline;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Non aggiornato'), findsOneWidget);

      hub.error = null;
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.text('Non aggiornato'), findsNothing);
      expect(find.text('Devi'), findsOneWidget);
    });

    testWidgets('are dropped with the session', (tester) async {
      final auth = FakeAuthRepository();
      await _pump(tester, auth: auth);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HubView)),
      );
      expect(container.read(hubControllerProvider).data, isNotNull);

      auth.loseSession();
      await tester.pumpAndSettle();
      final state = container.read(hubControllerProvider);
      expect(state.data, isNull);
      expect(state.freshness, HubFreshness.loading);
    });

    testWidgets('never reach the store of the device', (tester) async {
      final store = MemoryLocalStore();
      await _pump(tester, store: store);
      final before = Map.of(store.values);
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();

      expect(store.values, before);
      for (final value in store.values.values) {
        expect(value, isNot(contains('155330')));
        expect(value, isNot(contains('4730')));
      }
      expect(store.values.keys.where((key) => key.contains('hub')), isEmpty);
    });
  });

  group('header', () {
    test('writes the date', () {
      expect(formatHubDate(DateTime(2026, 11, 21)), 'Sab 21 nov');
      expect(formatHubDate(DateTime(2025, 12)), 'Lun 1 dic');
    });

    testWidgets('shows the date and the household, without a greeting', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.text('Sab 6 dic'), findsOneWidget);
      expect(find.text('Casa Esempio'), findsOneWidget);
      expect(find.textContaining('Buongiorno'), findsNothing);
      expect(find.textContaining('Anna'), findsNothing);
    });

    testWidgets('changes the date at midnight, with one frame', (tester) async {
      var now = DateTime(2031, 12, 6, 23, 59, 30);
      await _pump(tester, wallClock: () => now);
      expect(find.text('Sab 6 dic'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);

      now = now.add(const Duration(seconds: 29));
      await tester.binding.delayed(const Duration(seconds: 29));
      expect(tester.binding.hasScheduledFrame, isFalse);

      now = now.add(const Duration(seconds: 1));
      await tester.binding.delayed(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Dom 7 dic'), findsOneWidget);

      // A timer left behind would fail the test.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('changes the date when the app comes back', (tester) async {
      var now = _nine40;
      await _pump(tester, wallClock: () => now);
      now = now.add(const Duration(days: 2));
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Lun 8 dic'), findsOneWidget);
    });

    testWidgets('has the initial without a photo, and when it fails', (
      tester,
    ) async {
      Finder initial() => find.descendant(
        of: find.byType(HubHeader),
        matching: find.byType(CookieAvatar),
      );
      await _pump(tester);
      expect(initial(), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('has the photo of the profile, or the initial when it does '
        'not load', (tester) async {
      await _pump(
        tester,
        data: hubData(avatarUrl: 'https://example.com/anna.png'),
      );
      // The network of the tests refuses every request.
      expect(find.byType(Image), findsOneWidget);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as NetworkImage).url,
        'https://example.com/anna.png',
      );
      expect(
        find.descendant(
          of: find.byType(Image),
          matching: find.byType(CookieAvatar),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the avatar is a button of 48 that opens the settings', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final router = await _pump(tester);
      expect(find.semantics.byLabel('Impostazioni e profilo'), findsOneWidget);
      expect(tester.getSize(hubAvatar), const Size.square(48));
      await tester.tap(hubAvatar);
      await tester.pumpAndSettle();
      expect(router.location, '/settings');
      semantics.dispose();
    });
  });

  group('Finance', () {
    testWidgets('in debt with more payments says how many', (tester) async {
      await _pump(
        tester,
        data: HubData(
          today: hubToday,
          householdName: 'Casa Esempio',
          householdStartDate: DateTime(2031, 3),
          memberStartDate: DateTime(2031, 3),
          activeMembers: 3,
          displayName: 'Anna',
          avatarUrl: null,
          unclassified: 8,
          spendingByMonth: const [0, 0, 0, 0, 0, 0],
          hasBank: true,
          cashSet: true,
          netBalanceCents: -4730,
          paymentsToMake: 2,
        ),
      );

      expect(find.text('Devi · 2 pagamenti'), findsOneWidget);
    });

    testWidgets('with two members and three shows the own balance', (
      tester,
    ) async {
      for (final members in [2, 3]) {
        for (final (cents, value, caption, color) in [
          (-4730, '−47,30 €', 'Devi', tealLight.debito),
          (3120, '+31,20 €', 'Ti devono', tealLight.credito),
          (0, '0,00 €', 'In pari', tealLight.onSurface),
        ]) {
          await _pump(
            tester,
            data: hubData(activeMembers: members, netBalanceCents: cents),
          );
          expect(find.text('Il tuo saldo'), findsOneWidget);
          expect(find.text(caption), findsOneWidget);
          final text = tester.widget<Text>(find.text(value));
          expect(text.style?.color, color);
          expect(find.textContaining('pagament'), findsNothing);
        }
      }
    });

    testWidgets('with one member shows the own accounts', (tester) async {
      await _pump(tester, data: hubData(activeMembers: 1));
      expect(find.text('I tuoi conti'), findsOneWidget);
      expect(find.text('5.642,15 €'), findsOneWidget);
      expect(find.text('saldo'), findsOneWidget);
    });

    testWidgets('without a bank the total needs the cash', (tester) async {
      for (final cashSet in [true, false]) {
        await _pump(
          tester,
          data: hubData(
            activeMembers: 1,
            hasBank: false,
            cashSet: cashSet,
            accountsTotalCents: 3500,
          ),
        );
        expect(find.text('Per iniziare'), findsOneWidget);
        expect(find.text('35,00 €'), cashSet ? findsOneWidget : findsNothing);
        expect(
          find.text(unknownValue),
          cashSet ? findsNothing : findsOneWidget,
        );
      }
    });

    testWidgets('writes 99+ from 100 on, and reads the exact number', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      for (final (count, text, spoken) in const [
        (0, '0', '0 transazioni da classificare'),
        (1, '1', '1 transazione da classificare'),
        (99, '99', '99 transazioni da classificare'),
        (100, '99+', '100 transazioni da classificare'),
      ]) {
        await _pump(tester, data: hubData(unclassified: count));
        expect(
          find.descendant(
            of: find.byType(CookieTile),
            matching: find.text(text),
          ),
          findsOneWidget,
        );
        expect(find.semantics.byLabel(spoken), findsOneWidget);
      }
      semantics.dispose();
    });

    testWidgets('before the start date shows when the household starts', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      for (final (members, label) in [
        (1, 'I tuoi conti'),
        (2, 'Il tuo saldo'),
      ]) {
        await _pump(
          tester,
          data: hubData(
            startDate: DateTime(2031, 12, 15),
            activeMembers: members,
          ),
        );
        expect(find.text('La casa parte il'), findsOneWidget);
        expect(find.text('15 dicembre'), findsOneWidget);
        expect(find.text(label), findsOneWidget);
        expect(find.text(unknownValue), findsNWidgets(2));
        expect(find.text('dal 15 dicembre'), findsOneWidget);
        expect(find.byType(HubBars), findsNothing);
        expect(
          find.semantics.byLabel('Finanze, la casa parte il 15 dicembre'),
          findsOneWidget,
        );
        expect(
          find.semantics.byLabel(
            'Da classificare: nessun dato prima della data di inizio',
          ),
          findsOneWidget,
        );
        // Nothing on the badge of the house either.
        expect(tester.widget<HubHouse>(find.byType(HubHouse)).unclassified, 0);
      }
      semantics.dispose();
    });

    testWidgets('on the start date shows the numbers', (tester) async {
      await _pump(tester, data: hubData(startDate: DateTime(2031, 12, 6)));
      expect(find.text('Le tue spese di dicembre'), findsOneWidget);
    });

    testWidgets('hides the chart when the six months are zero or less', (
      tester,
    ) async {
      for (final (bars, shown) in const [
        ([0, 0, 0, 0, 0, 0], false),
        ([0, -500, 0, 0, 0, 0], false),
        ([0, 0, 0, 0, 0, 100], true),
      ]) {
        await _pump(tester, data: hubData(spendingByMonth: bars));
        expect(find.byType(HubBars), shown ? findsOneWidget : findsNothing);
      }
    });

    test('the bars follow the largest, from 6 dp', () {
      double height(int value) => HubBars.heightOf(value, max: 200, room: 44);
      expect(height(200), 44);
      expect(height(100), 22);
      expect(height(1), 6);
      expect(height(0), 6);
      expect(height(-50), 6);
    });

    testWidgets('loads with shapes and without texts', (tester) async {
      final hub = FakeHubRepository()..gate = Completer<void>();
      await _pump(tester, hub: hub);
      expect(find.byType(HubHouse), findsOneWidget);
      expect(find.text('Sab 6 dic'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(HubSections),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      expect(find.byType(HubLoadingShape), findsWidgets);
      expect(tester.binding.hasScheduledFrame, isFalse);

      hub.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(HubLoadingShape), findsNothing);
    });

    testWidgets('opens the right screens', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final (target, members, location) in [
        (find.byType(HubFeatureCard), 2, '/finance/summary'),
        (find.byType(CookieTile), 2, '/finance/transactions'),
        (find.byType(PillTile), 2, '/finance/summary/balances'),
        (find.byType(PillTile), 1, '/finance/accounts'),
      ]) {
        final router = await _pump(
          tester,
          data: hubData(activeMembers: members),
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(router.location, location);
      }
      // The studio of the house.
      final router = await _pump(tester);
      tester.semantics.tap(
        find.semantics.byLabel('Finanze, 8 da classificare'),
      );
      await tester.pumpAndSettle();
      expect(router.location, '/finance/summary');
      semantics.dispose();
    });

    testWidgets('is one node for the card and one for each tile', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      for (final label in [
        'Finanze, Le tue spese di dicembre: 1.553,30 €',
        '8 transazioni da classificare',
        'Il tuo saldo: −47,30 €, Devi',
      ]) {
        expect(find.semantics.byLabel(label), findsOneWidget, reason: label);
      }
      for (final text in ['da classificare', 'Devi', 'Il tuo saldo']) {
        expect(find.semantics.byLabel(text), findsNothing, reason: text);
      }
      semantics.dispose();
    });

    testWidgets('"Per iniziare" is read too', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, data: hubData(hasBank: false));
      expect(
        find.semantics.byLabel(
          'Finanze, Per iniziare, Le tue spese di dicembre: 1.553,30 €',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('layout', () {
    Rect rectOf(WidgetTester tester, Type type) =>
        tester.getRect(find.byType(type));

    test('the rows follow the height of the hub, within limits', () {
      double row(int count, double height, {bool large = false}) =>
          HubSections.rowHeightFor(count, available: height, large: large);
      expect(row(1, 844), 111);
      expect(row(1, 400), 111);
      expect(row(1, 928.4), closeTo(122.1, 0.01));
      expect(row(1, 3000), closeTo(133.2, 0.01));
      expect(row(2, 844), 72);
      expect(row(3, 844), 156);
      expect(row(4, 844), 156);
      expect(row(1, 800, large: true), 150);
      expect(row(2, 800, large: true), 97);
      expect(row(4, 800, large: true), 211);
    });

    testWidgets('a compact window is one column: header, house, sections', (
      tester,
    ) async {
      await _pumpView(tester, window: const Size(390, 844));
      final header = rectOf(tester, HubHeader);
      final house = rectOf(tester, HubHouse);
      final sections = rectOf(tester, HubSections);
      expect(header.topLeft, const Offset(16, 16));
      expect(header.width, 358);
      expect(header.height, 72);
      expect(house.top, header.bottom + 16);
      expect(sections.top, house.bottom + 16);
      expect(sections.bottom, 844 - 24);
      expect(house.bottom, 422);
      expect(sections.height, 382);
      expect(tester.widget<HubHouse>(find.byType(HubHouse)).largeLabel, false);
    });

    testWidgets('a medium window is a column of 720 at most', (tester) async {
      for (final (width, column) in const [(600.0, 568.0), (839.0, 720.0)]) {
        await _pumpView(tester, window: Size(width, 1000));
        final house = rectOf(tester, HubHouse);
        expect(house.width, column);
        expect(house.center.dx, width / 2);
        expect(rectOf(tester, HubSections).width, column);
        expect(
          tester.widget<HubHouse>(find.byType(HubHouse)).largeLabel,
          false,
        );
      }
    });

    testWidgets('an expanded window has the house on the left, with the large '
        'label', (tester) async {
      for (final width in [840.0, 1280.0]) {
        await _pumpView(tester, window: Size(width, 800));
        final house = rectOf(tester, HubHouse);
        final sections = rectOf(tester, HubSections);
        expect(house.left, 24);
        expect(house.top, 24);
        expect(house.bottom, 776);
        expect(house.width, closeTo((width - 48) * 0.55, 0.01));
        expect(sections.left, closeTo(house.right + 24, 0.01));
        expect(sections.right, width - 24);
        expect(sections.bottom, 776);
        expect(sections.height, 312);
        expect(rectOf(tester, HubHeader).top, 24);
        expect(tester.widget<HubHouse>(find.byType(HubHouse)).largeLabel, true);
      }
    });

    testWidgets('an expanded window too low for the house is a column of 720', (
      tester,
    ) async {
      await _pumpView(tester, window: const Size(1000, 227));
      expect(find.byType(HubHouse), findsNothing);
      final sections = rectOf(tester, HubSections);
      expect(sections.width, 720);
      expect(sections.center.dx, 500);
    });

    testWidgets('the house goes under 180, the rows stay', (tester) async {
      // Around the house: margins 40, header 72, sections 234, gaps 32.
      await _pumpView(tester, window: const Size(390, 558));
      expect(rectOf(tester, HubHouse).height, 180);
      final withHouse = rectOf(tester, HubSections);
      expect(withHouse.height, 234);

      await _pumpView(tester, window: const Size(390, 557));
      expect(find.byType(HubHouse), findsNothing);
      final without = rectOf(tester, HubSections);
      expect(without.height, 234);
      expect(without.bottom, 557 - 24);
      expect(rectOf(tester, HubHeader).top, 16);
    });

    testWidgets('without room the rows shrink to 75%, then it scrolls', (
      tester,
    ) async {
      // Around the sections: margins 40, header 72, gap 16.
      await _pumpView(tester, window: const Size(390, 342));
      expect(rectOf(tester, HubSections).height, 214);
      expect(find.byType(Scrollable), findsNothing);

      // Two rows of 83.25 and the gap.
      await _pumpView(tester, window: const Size(390, 306.5));
      expect(rectOf(tester, HubSections).height, closeTo(178.5, 0.01));
      expect(find.byType(Scrollable), findsNothing);

      await _pumpView(tester, window: const Size(390, 306));
      expect(find.byType(Scrollable), findsOneWidget);
      expect(rectOf(tester, HubSections).height, closeTo(178.5, 0.01));
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent,
        closeTo(0.5, 0.01),
      );
    });

    testWidgets('nothing overflows, whatever the window and the text', (
      tester,
    ) async {
      for (final window in const [
        Size(220, 400),
        Size(320, 480),
        Size(390, 300),
        Size(390, 844),
        Size(700, 1000),
        Size(839, 360),
        Size(840, 300),
        Size(1280, 800),
      ]) {
        for (final textScale in [1.0, 2.0]) {
          for (var sections = 1; sections <= 4; sections++) {
            await _pumpView(
              tester,
              window: window,
              sections: sections,
              textScale: textScale,
              status: 'Offline · dati delle 9:40',
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$window, text $textScale, $sections sections',
            );
          }
        }
      }
    });

    testWidgets('the text stops at 130%', (tester) async {
      await _pumpView(tester, window: const Size(390, 844), textScale: 2);
      expect(
        MediaQuery.textScalerOf(tester.element(find.byType(HubHeader)))
            .scale(10),
        13,
      );
    });

    testWidgets('the sections have their layout', (tester) async {
      for (final (count, features, cards) in const [
        (1, 1, 0),
        (2, 2, 0),
        (3, 0, 3),
        (4, 0, 4),
      ]) {
        await _pumpView(tester, window: const Size(390, 844), sections: count);
        expect(find.byType(HubFeatureCard), findsNWidgets(features));
        expect(find.byType(CookieTile), findsNWidgets(features));
        expect(find.byType(PillTile), findsNWidgets(features));
        expect(find.byType(HubSectionCard), findsNWidgets(cards));
        // The chart only with one section.
        expect(
          find.byType(HubBars),
          count == 1 ? findsOneWidget : findsNothing,
        );
      }
      // The third of three is centred.
      await _pumpView(tester, window: const Size(390, 844), sections: 3);
      final third = tester.getRect(find.byType(HubSectionCard).last);
      expect(third.center.dx, 195);
      expect(third.size, const Size(173, 185));
    });

    testWidgets('the house ends at half of the window, the status bar '
        'included', (tester) async {
      tester.view.padding = FakeViewPadding(
        top: 24 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetPadding);
      for (final window in const [Size(390, 844), Size(700, 1000)]) {
        for (var sections = 1; sections <= 4; sections++) {
          await _pumpView(tester, window: window, sections: sections);
          expect(rectOf(tester, HubHouse).bottom, window.height / 2);
          expect(rectOf(tester, HubSections).bottom, window.height - 24);
        }
      }
    });

    testWidgets('the chart grows with the card, up to 120', (tester) async {
      await _pumpView(tester, window: const Size(390, 558));
      final low = rectOf(tester, HubBars).height;
      expect(low, 44);
      await _pumpView(tester, window: const Size(390, 844));
      expect(rectOf(tester, HubBars).height, greaterThan(low));
      await _pumpView(tester, window: const Size(700, 1200));
      expect(rectOf(tester, HubBars).height, 120);
    });

    testWidgets('the numbers stay when the class of the window changes', (
      tester,
    ) async {
      final hub = FakeHubRepository();
      await _pump(tester, hub: hub);
      final state = _state(tester);
      for (final window in const [Size(1280, 800), Size(700, 1000)]) {
        setWindow(tester, window);
        await tester.pumpAndSettle();
        expect(_state(tester), same(state));
        expect(find.text('Devi'), findsOneWidget);
      }
      expect(hub.reads, hasLength(1));
    });

    testWidgets('nothing moves after the first drawing', (tester) async {
      await _pump(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('a line', () {
    Future<TextStyle> style(
      WidgetTester tester,
      double width, {
      double textScale = 1,
    }) async {
      const base = TextStyle(
        fontFamily: 'GoogleSansFlex',
        fontSize: 28,
        height: 36 / 28,
        fontVariations: [FontVariation('wght', 500)],
      );
      await pumpInTheme(
        tester,
        (AppPalette.teal, Brightness.dark),
        SizedBox(
          width: width,
          child: const Align(
            alignment: Alignment.topLeft,
            heightFactor: 1,
            child: FittedLine('1.553,30 €', style: base),
          ),
        ),
        textScale: textScale,
      );
      return tester.widget<Text>(find.text('1.553,30 €')).style!;
    }

    testWidgets('narrows to 85%, then shrinks down to 10 dp', (tester) async {
      final natural = await style(tester, 300);
      expect(natural.fontSize, 28);
      expect(natural.fontVariations, hasLength(1));

      final width = tester.getSize(find.byType(Text)).width;
      final narrow = await style(tester, width - 2);
      expect(narrow.fontSize, 28);
      expect(narrow.fontVariations, contains(const FontVariation('wdth', 95)));
      expect(narrow.fontVariations, contains(const FontVariation('wght', 500)));

      final small = await style(tester, width * 0.6);
      expect(small.fontSize, lessThan(28));
      expect(small.fontSize, greaterThan(10));
      expect(small.fontVariations, contains(const FontVariation('wdth', 85)));
      // The line keeps its height.
      expect(tester.getSize(find.byType(FittedLine)).height, 36);

      final smallest = await style(tester, 12);
      expect(smallest.fontSize, 10);
      final scaled = await style(tester, 12, textScale: 2);
      expect(scaled.fontSize! * 2, closeTo(10, 0.01));
    });
  });
}
