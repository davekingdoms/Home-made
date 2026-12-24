import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/features/dev/component_catalog.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/hub/hub_notices.dart';
import 'package:homemade/features/hub/hub_notices_sheet.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// The app as it hides and comes back.
void _leaveAndReturn(WidgetTester tester) => tester.binding
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

const _phone = Size(390, 844);
const _tablet = Size(1280, 800);
const List<BankProblem> _allProblems = [
  consentExpiring,
  consentExpired,
  syncFailed,
];

Future<GoRouter> _pump(
  WidgetTester tester, {
  List<BankProblem> problems = const [],
  bool secure = true,
  Size window = _phone,
  FakeHubRepository? hub,
  FakeDeviceLock? lock,
  FakeSystemSettings? settings,
}) => pumpApp(
  tester,
  hub: hub ?? FakeHubRepository(hubData(bankProblems: problems)),
  lock: lock ?? FakeDeviceLock(secure: secure, unlocks: true),
  systemSettings: settings,
  window: window,
  now: DateTime(2031, 12, 6, 9, 40),
);

Finder _inSheet(Finder finder) =>
    find.descendant(of: find.byType(HubNoticesSheet), matching: finder);

List<String> _titles(WidgetTester tester) => [
  for (final notice in tester.widgetList<HubNotice>(find.byType(HubNotice)))
    notice.notice.title,
];

void main() {
  setUpAll(loadAppFonts);

  group('the problem of a connection', () {
    final now = DateTime(2031, 12, 6, 9, 40);
    final sync = DateTime(2031, 12, 6, 6);

    BankProblem? problem(
      String status, {
      DateTime? validUntil,
      DateTime? lastSyncAt,
      DateTime? lastSuccessAt,
      String? lastError,
    }) => bankProblemOf(
      BankConnection(
        bankName: 'Banca Esempio',
        status: status,
        validUntil: validUntil,
        lastSyncAt: lastSyncAt,
        lastSuccessAt: lastSuccessAt,
        lastError: lastError,
      ),
      now,
    );

    test('is the consent that is over', () {
      expect(problem('expired'), consentExpired);
      expect(
        problem('active', validUntil: now.subtract(const Duration(hours: 1))),
        consentExpired,
      );
      expect(problem('active', validUntil: now), consentExpired);
      expect(problem('revoked', lastError: 'consent_revoked'), consentExpired);
    });

    test('is none when the consent was closed by hand, or is not there', () {
      expect(problem('revoked'), isNull);
      expect(problem('revoked', lastError: 'other'), isNull);
      expect(
        problem('revoked', validUntil: DateTime(2031), lastSyncAt: sync),
        isNull,
      );
      expect(
        problem('pending', validUntil: DateTime(2031), lastSyncAt: sync),
        isNull,
      );
    });

    test('is the last sync that did not go well', () {
      expect(problem('error'), syncFailed);
      expect(problem('active', lastSyncAt: sync), syncFailed);
      expect(
        problem(
          'active',
          lastSyncAt: sync,
          lastSuccessAt: sync.subtract(const Duration(days: 1)),
        ),
        syncFailed,
      );
      expect(problem('active', lastSyncAt: sync, lastSuccessAt: sync), isNull);
      expect(problem('active'), isNull);
    });

    test('is the consent that ends within 7 days of the calendar', () {
      int? days(DateTime validUntil) {
        final found = problem('active', validUntil: validUntil);
        if (found == null) return null;
        expect(found.kind, BankProblemKind.consentExpiring);
        return found.daysLeft;
      }

      expect(days(DateTime(2031, 12, 6, 23)), 0);
      expect(days(DateTime(2031, 12, 7, 1)), 1);
      expect(days(DateTime(2031, 12, 13, 23)), 7);
      expect(days(DateTime(2031, 12, 14)), isNull);
    });

    test('is one only, the first that applies', () {
      final soon = DateTime(2031, 12, 8);
      // Over and failed: over.
      expect(
        problem('active', validUntil: DateTime(2031), lastSyncAt: sync),
        consentExpired,
      );
      // Failed and about to end: failed.
      expect(problem('active', validUntil: soon, lastSyncAt: sync), syncFailed);
      expect(problem('error', validUntil: DateTime(2031)), syncFailed);
      expect(
        problem(
          'active',
          validUntil: soon,
          lastSyncAt: sync,
          lastSuccessAt: sync,
        )?.kind,
        BankProblemKind.consentExpiring,
      );
    });
  });

  group('the text', () {
    BankProblem expiring(String bank, int days) => BankProblem(
      kind: BankProblemKind.consentExpiring,
      bankName: bank,
      daysLeft: days,
    );

    test('names one bank, or counts them', () {
      expect(bankNoticeSubtitle([syncFailed]), 'Finanze · Banca Esempio');
      expect(
        bankNoticeSubtitle([syncFailed, syncFailed]),
        'Finanze · Banca Esempio',
      );
      expect(
        bankNoticeSubtitle([
          syncFailed,
          const BankProblem(
            kind: BankProblemKind.syncFailed,
            bankName: 'Banca Prova',
          ),
        ]),
        'Finanze · 2 banche',
      );
    });

    test('says when the first consent of one bank ends', () {
      for (final (days, text) in const [
        (0, 'oggi'),
        (1, 'domani'),
        (2, 'tra 2 giorni'),
        (7, 'tra 7 giorni'),
      ]) {
        expect(
          bankNoticeSubtitle([expiring('Banca Prova', days)]),
          'Finanze · Banca Prova $text',
        );
      }
      expect(
        bankNoticeSubtitle([
          expiring('Banca Prova', 6),
          expiring('Banca Prova', 2),
        ]),
        'Finanze · Banca Prova tra 2 giorni',
      );
      expect(
        bankNoticeSubtitle([
          expiring('Banca Prova', 6),
          expiring('Banca Esempio', 2),
        ]),
        'Finanze · 2 banche',
      );
    });

    test('is one notice for each kind, by priority', () {
      final notices = hubNotices(
        bankProblems: [..._allProblems, ..._allProblems],
        deviceSecure: false,
        openAccounts: () {},
        openSecuritySettings: () {},
      );
      expect(notices.map((notice) => notice.title), [
        'Sincronizzazione non riuscita',
        'Consenso scaduto',
        'Proteggi Home-made',
        'Consenso in scadenza',
      ]);
      // Only the screen lock has an action.
      expect(notices.map((notice) => notice.actionLabel), [
        null,
        null,
        'Attiva',
        null,
      ]);
    });

    test('has the pills Riprova and Rinnova with the connections', () {
      final retried = <List<String>>[];
      final renewed = <String>[];
      var accounts = 0;
      List<HubNoticeData> notices(List<BankProblem> problems) => hubNotices(
        bankProblems: problems,
        deviceSecure: true,
        openAccounts: () => accounts++,
        openSecuritySettings: () {},
        retryBanks: retried.add,
        renewBank: renewed.add,
      );
      const failed = BankProblem(
        kind: BankProblemKind.syncFailed,
        bankName: 'Banca Alfa',
        connectionId: 'c1',
      );
      const expired = BankProblem(
        kind: BankProblemKind.consentExpired,
        bankName: 'Banca Beta',
        connectionId: 'c2',
      );
      const expiredToo = BankProblem(
        kind: BankProblemKind.consentExpired,
        bankName: 'Banca Gamma',
        connectionId: 'c3',
      );

      final one = notices([failed, expired]);
      expect(one.map((notice) => notice.actionLabel), ['Riprova', 'Rinnova']);
      one[0].onAction!();
      one[1].onAction!();
      expect(retried, [
        ['c1'],
      ]);
      expect(renewed, ['c2']);

      // More banks: Rinnova opens the accounts.
      notices([expired, expiredToo]).single.onAction!();
      expect(accounts, 1);
      expect(renewed, ['c2']);

      // Without the connection, no pill.
      expect(
        notices(_allProblems).map((n) => n.actionLabel),
        everyElement(isNull),
      );
    });

    test('says nothing of a screen lock not checked yet', () {
      for (final (secure, count) in [(null, 0), (true, 0), (false, 1)]) {
        expect(
          hubNotices(
            bankProblems: const [],
            deviceSecure: secure,
            openAccounts: () {},
            openSecuritySettings: () {},
          ),
          hasLength(count),
        );
      }
    });
  });

  group('a notice', () {
    testWidgets('is one node, and its pill a button apart', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      var actions = 0;
      final notice = HubNotice(
        HubNoticeData(
          kind: HubNoticeKind.screenLock,
          title: 'Proteggi Home-made',
          subtitle: 'Attiva il blocco schermo del dispositivo.',
          onTap: () => taps++,
          actionLabel: 'Attiva',
          onAction: () => actions++,
        ),
      );
      await pumpInTheme(tester, (AppPalette.teal, Brightness.dark), notice);
      expect(tester.getSize(find.byType(HubNotice)).height, 64);
      // 48 to touch, 44 to see.
      expect(tester.getSize(find.byType(FilledButton)).height, 48);

      await tester.tap(find.text('Attiva'));
      expect((taps, actions), (0, 1));
      await tester.tap(find.text('Proteggi Home-made'));
      expect((taps, actions), (1, 1));

      tester.semantics.tap(
        find.semantics.byLabel(
          'Avviso, Proteggi Home-made, '
          'Attiva il blocco schermo del dispositivo.',
        ),
      );
      tester.semantics.tap(find.semantics.byLabel('Attiva'));
      expect((taps, actions), (2, 2));
      expect(find.semantics.byLabel('Proteggi Home-made'), findsNothing);
      semantics.dispose();
    });

    testWidgets('is an error for the sync and the consent that is over', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, problems: _allProblems, window: _tablet);
      for (final label in [
        'Errore, Sincronizzazione non riuscita, Finanze · Banca Esempio',
        'Errore, Consenso scaduto, Finanze · Banca Esempio',
        'Avviso, Consenso in scadenza, Finanze · Banca Prova tra 5 giorni',
      ]) {
        expect(find.semantics.byLabel(label), findsOneWidget, reason: label);
      }
      semantics.dispose();
    });

    testWidgets('has the height it says, whatever the text', (tester) async {
      for (final textScale in [1.0, 1.3]) {
        await pumpInTheme(
          tester,
          (AppPalette.teal, Brightness.dark),
          HubNotice(exampleHubNotices(const [], secure: false).single),
          textScale: textScale,
        );
        final element = tester.element(find.byType(HubNotice));
        expect(
          tester.getSize(find.byType(HubNotice)).height,
          HubNotice.heightOf(element),
        );
      }
    });
  });

  group('the zone', () {
    testWidgets('is not there without notices', (tester) async {
      await _pump(tester);
      expect(find.byType(HubNotices), findsNothing);
      expect(tester.getSize(find.byType(HubHouse)).height, 318);
    });

    testWidgets('has one notice on a phone, and "+N" for the others', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, secure: false);
      expect(_titles(tester), ['Proteggi Home-made']);
      expect(find.byType(HubMoreNotices), findsNothing);

      await _pump(tester, problems: [consentExpiring], secure: false);
      expect(_titles(tester), ['Proteggi Home-made']);
      expect(find.text('+1'), findsOneWidget);
      expect(find.semantics.byLabel('Altro 1 avviso'), findsOneWidget);

      await _pump(tester, problems: _allProblems, secure: false);
      expect(_titles(tester), ['Sincronizzazione non riuscita']);
      expect(find.text('+3'), findsOneWidget);
      expect(find.semantics.byLabel('Altri 3 avvisi'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('has three in an expanded window, under the header', (
      tester,
    ) async {
      await _pump(
        tester,
        problems: _allProblems,
        secure: false,
        window: _tablet,
      );
      expect(_titles(tester), [
        'Sincronizzazione non riuscita',
        'Consenso scaduto',
        'Proteggi Home-made',
      ]);
      expect(find.text('+1'), findsOneWidget);
      final zone = tester.getRect(find.byType(HubNotices));
      // Margin 24, header 72, gap 16; three of 64 and two gaps of 8.
      expect(zone.top, 112);
      expect(zone.height, 208);
      // The "+1" is beside the third.
      final more = tester.getRect(find.byType(HubMoreNotices));
      final third = tester.getRect(find.byType(HubNotice).last);
      expect(more.center.dy, third.center.dy);
      expect(more.left, third.right + 8);

      await _pump(tester, problems: _allProblems, window: _tablet);
      expect(_titles(tester), hasLength(3));
      expect(find.byType(HubMoreNotices), findsNothing);
    });

    testWidgets('takes the room the sections have to spare, not of the house', (
      tester,
    ) async {
      for (final window in const [_phone, Size(700, 1000), _tablet]) {
        await _pump(tester, window: window);
        final sections = tester.getRect(find.byType(HubSections));
        final house = tester.getRect(find.byType(HubHouse));
        await _pump(tester, problems: _allProblems, window: window);
        final lower = tester.getRect(find.byType(HubSections));
        final zone = tester.getRect(find.byType(HubNotices));
        if (window == _tablet) {
          expect(lower, sections);
        } else {
          expect(zone.height, 64);
          expect(zone.top, house.bottom + 16);
          expect(lower.top, zone.bottom + 16);
          expect(lower.bottom, sections.bottom);
        }
        expect(tester.getRect(find.byType(HubHouse)), house);
      }
    });

    testWidgets('takes the room of the house once the rows are at their '
        'height', (tester) async {
      const window = Size(390, 700);
      await _pump(tester, window: window);
      final house = tester.getSize(find.byType(HubHouse)).height;
      await _pump(tester, secure: false, window: window);
      expect(tester.getSize(find.byType(HubSections)).height, 234);
      expect(tester.getSize(find.byType(HubHouse)).height, lessThan(house));
    });

    testWidgets('makes the house go before the rows shrink', (tester) async {
      // Without notices the house has 182 dp here.
      const window = Size(390, 560);
      await _pump(tester, window: window);
      expect(find.byType(HubHouse), findsOneWidget);
      await _pump(tester, secure: false, window: window);
      expect(find.byType(HubHouse), findsNothing);
      final sections = tester.getRect(find.byType(HubSections));
      expect(sections.height, 234);
      expect(sections.bottom, 560 - 24);
      expect(tester.getRect(find.byType(HubNotices)).bottom, sections.top - 16);
    });

    testWidgets('never overflows', (tester) async {
      for (final window in const [
        Size(220, 400),
        Size(390, 300),
        Size(700, 1000),
        Size(839, 360),
        Size(840, 300),
        Size(1280, 800),
      ]) {
        for (final textScale in [1.0, 2.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = textScale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await _pump(
            tester,
            problems: _allProblems,
            secure: false,
            window: window,
          );
          expect(tester.takeException(), isNull, reason: '$window $textScale');
        }
      }
    });

    testWidgets('opens the accounts, the settings of the system, the sheet', (
      tester,
    ) async {
      final settings = FakeSystemSettings();
      final router = await _pump(
        tester,
        problems: [syncFailed],
        secure: false,
        settings: settings,
        window: _tablet,
      );
      await tester.tap(find.text('Attiva'));
      await tester.tap(find.text('Proteggi Home-made'));
      expect(settings.opened, 2);
      expect(router.location, '/');

      await tester.tap(find.text('Sincronizzazione non riuscita'));
      await tester.pumpAndSettle();
      expect(router.location, '/finance/accounts');

      await _pump(tester, problems: [syncFailed], secure: false);
      await tester.tap(find.byType(HubMoreNotices));
      await tester.pumpAndSettle();
      expect(find.byType(HubNoticesSheet), findsOneWidget);
    });

    testWidgets('keeps the notices in memory without network', (tester) async {
      final hub = FakeHubRepository(hubData(bankProblems: [syncFailed]));
      await _pump(tester, hub: hub);
      hub.error = offline;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(_titles(tester), ['Sincronizzazione non riuscita']);

      hub
        ..error = null
        ..data = hubData();
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HubNotices), findsNothing);
    });

    testWidgets('has none of the banks without numbers in memory', (
      tester,
    ) async {
      final hub = FakeHubRepository(hubData(bankProblems: [syncFailed]))
        ..error = offline;
      await _pump(tester, hub: hub);
      expect(find.byType(HubNotices), findsNothing);
    });
  });

  group('the screen lock', () {
    testWidgets('is checked again when the app comes back', (tester) async {
      final lock = FakeDeviceLock(unlocks: true);
      await _pump(tester, lock: lock);
      expect(_titles(tester), ['Proteggi Home-made']);

      lock.secure = true;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HubNotices), findsNothing);

      lock.secure = false;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(_titles(tester), ['Proteggi Home-made']);
    });

    testWidgets('is checked again on the way back to the hub', (tester) async {
      final lock = FakeDeviceLock(unlocks: true);
      final router = await _pump(tester, lock: lock);
      router.go('/settings');
      await tester.pumpAndSettle();
      lock.secure = true;
      router.go('/');
      await tester.pumpAndSettle();
      expect(find.byType(HubNotices), findsNothing);
    });

    testWidgets('that cannot be checked is as none, offline too', (
      tester,
    ) async {
      final lock = FakeDeviceLock(
        secure: true,
        unlocks: true,
        checkFails: true,
      );
      await _pump(
        tester,
        lock: lock,
        hub: FakeHubRepository()..error = offline,
      );
      expect(_titles(tester), ['Proteggi Home-made']);
    });
  });

  group('the sheet', () {
    Future<(GoRouter, FakeHubRepository, FakeDeviceLock, FakeSystemSettings)>
    open(WidgetTester tester) async {
      final hub = FakeHubRepository(hubData(bankProblems: _allProblems));
      final lock = FakeDeviceLock(unlocks: true);
      final settings = FakeSystemSettings();
      final router = await _pump(
        tester,
        hub: hub,
        lock: lock,
        settings: settings,
      );
      await tester.tap(find.byType(HubMoreNotices));
      await tester.pumpAndSettle();
      return (router, hub, lock, settings);
    }

    testWidgets('has all the notices, and closes on back', (tester) async {
      final (router, _, _, _) = await open(tester);
      expect(_inSheet(find.text('Avvisi')), findsOneWidget);
      expect(_inSheet(find.byType(HubNotice)), findsNWidgets(4));
      await systemBack(tester);
      expect(find.byType(HubNoticesSheet), findsNothing);
      expect(router.location, '/');
    });

    testWidgets('follows the hub, and closes without notices', (tester) async {
      final (_, hub, lock, _) = await open(tester);
      hub.data = hubData();
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(_inSheet(find.byType(HubNotice)), findsOneWidget);
      expect(_inSheet(find.text('Proteggi Home-made')), findsOneWidget);

      lock.secure = true;
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HubNoticesSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('closes before it opens the accounts', (tester) async {
      final (router, _, _, _) = await open(tester);
      await tester.tap(_inSheet(find.text('Consenso scaduto')));
      await tester.pumpAndSettle();
      expect(find.byType(HubNoticesSheet), findsNothing);
      expect(router.location, '/finance/accounts');
    });

    testWidgets('closes before it opens the settings of the system', (
      tester,
    ) async {
      final (_, _, _, settings) = await open(tester);
      await tester.tap(_inSheet(find.text('Attiva')));
      await tester.pumpAndSettle();
      expect(find.byType(HubNoticesSheet), findsNothing);
      expect(settings.opened, 1);
    });

    testWidgets('closes when the session ends', (tester) async {
      await open(tester);
      ProviderScope.containerOf(tester.element(find.byType(HubNoticesSheet)))
          .invalidate(hubControllerProvider);
      await tester.pumpAndSettle();
      expect(find.byType(HubNoticesSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scrolls with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        _inSheet(find.text('Consenso in scadenza')),
        100,
        scrollable: _inSheet(find.byType(Scrollable)).first,
      );
    });
  });

  test(
    'the settings of the system open through the channel, and never throw',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      const channel = ChannelSystemSettings.channel;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        throw PlatformException(code: 'unavailable');
      });
      await const ChannelSystemSettings().openSecuritySettings();
      expect(calls, ['openSecuritySettings']);
      messenger.setMockMethodCallHandler(channel, null);
      await const ChannelSystemSettings().openSecuritySettings();
    },
  );
}
