import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/household/invite_actions.dart';
import 'package:homemade/features/household/invite_screen.dart';
import 'package:homemade/features/settings/default_shares.dart';
import 'package:homemade/features/settings/household_screen.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:homemade/features/settings/shares_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// An invented today, in the invented household started on 1 March 2031.
final _now = DateTime(2031, 3, 20, 9);

/// An open invite, invented.
OpenInvite _invite(String id, {String? label}) => OpenInvite(
  id: id,
  label: label,
  expiresAt: DateTime(2031, 3, 25, 10),
  createdAt: DateTime(2031, 3, 18, 10),
);

void main() {
  group('I4', () {
    testWidgets('shows the household, its members and "Invita un membro"', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: '/settings/household',
        now: _now,
        window: const Size(390, 1000),
      );

      expect(find.text('Casa e membri'), findsOneWidget);
      expect(find.text('Casa Esempio'), findsOneWidget);
      expect(find.text('1° marzo 2031'), findsOneWidget);
      expect(find.text(startDateFixedNote), findsOneWidget);
      expect(find.text('Anna (tu)'), findsOneWidget);
      expect(find.text('Bruno'), findsOneWidget);
      expect(find.text('Nella casa dal 1° mar'), findsNWidgets(2));
      expect(find.text(inviteMemberLabel), findsOneWidget);
      expect(find.text(householdFullReason), findsNothing);
      expect(find.text(openInvitesTitle), findsNothing);
      expect(find.text('Lascia la casa'), findsNothing);
    });

    testWidgets('renames the household', (tester) async {
      final settings = FakeHouseholdSettingsRepository();
      await pumpApp(
        tester,
        location: '/settings/household',
        now: _now,
        householdSettings: settings,
      );

      await tester.tap(find.byKey(const ValueKey('household-name')));
      await tester.pumpAndSettle();
      expect(find.text(householdNameHelp), findsOneWidget);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(find.text(emptyHouseholdNameError), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  Casa Nuova ');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(settings.renames, ['Casa Nuova']);
      expect(find.text('Nome della casa salvato'), findsOneWidget);
      expect(find.text('Casa Nuova'), findsOneWidget);
    });

    testWidgets('turns "Invita un membro" off with the household full', (
      tester,
    ) async {
      final households = FakeHouseholdRepository()
        ..openInvites = [
          for (var i = 0; i < 6; i++) _invite('invite-$i', label: 'Ospite $i'),
        ];
      final router = await pumpApp(
        tester,
        location: '/settings/household',
        now: _now,
        households: households,
        window: const Size(390, 1600),
      );

      expect(find.text(householdFullReason), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('household-invite')));
      await tester.pumpAndSettle();
      expect(router.location, '/settings/household');
      expect(find.text(openInvitesTitle), findsOneWidget);
    });

    testWidgets('cancels an open invite, and the row goes', (tester) async {
      final households = FakeHouseholdRepository()
        ..openInvites = [_invite('invite-1')];
      await pumpApp(
        tester,
        location: '/settings/household',
        now: _now,
        households: households,
        window: const Size(390, 1000),
      );

      expect(find.text(unnamedInvite), findsOneWidget);
      expect(find.text('Scade il 25 marzo'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('invite-actions-invite-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(cancelInviteLabel));
      await tester.pumpAndSettle();
      expect(find.text(cancelInviteTitle), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, cancelInviteLabel));
      await tester.pumpAndSettle();

      expect(households.revoked, ['invite-1']);
      expect(find.text(inviteCancelledMessage), findsOneWidget);
      expect(find.text(unnamedInvite), findsNothing);
    });

    testWidgets('says "Serve la connessione" and retries', (tester) async {
      final settings = FakeHouseholdSettingsRepository()
        ..readError = const SocketException('test');
      await pumpApp(
        tester,
        location: '/settings/household',
        now: _now,
        householdSettings: settings,
      );

      expect(find.text('Serve la connessione'), findsOneWidget);
      settings.readError = null;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(find.text('Casa Esempio'), findsOneWidget);
    });

    testWidgets('"Invita un membro" opens A9 on top of I4', (tester) async {
      final router = await pumpApp(
        tester,
        location: '/settings/household',
        now: _now,
      );

      await tester.tap(find.text(inviteMemberLabel));
      await tester.pumpAndSettle();
      expect(find.byType(InviteScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(router.location, '/settings/household');
    });
  });

  group('I5', () {
    testWidgets('shows the shares, the date and the history', (tester) async {
      await pumpApp(
        tester,
        location: '/settings/shares',
        now: _now,
        window: const Size(390, 1200),
      );

      expect(find.text('Quote predefinite'), findsOneWidget);
      expect(find.text('Anna (tu)'), findsOneWidget);
      expect(find.text('Bruno'), findsOneWidget);
      expect(find.text('50,0'), findsNWidgets(2));
      expect(find.text('20 marzo 2031'), findsOneWidget);
      expect(find.text('Da oggi indietro fino al 1° marzo.'), findsOneWidget);
      expect(find.text(sharesNote), findsOneWidget);
      expect(find.text('Dal 1° mar · 50% · 50%'), findsOneWidget);
      expect(find.text('Tu, Bruno'), findsOneWidget);
    });

    testWidgets('saves only with the sum at 100%', (tester) async {
      final settings = FakeHouseholdSettingsRepository();
      final router = await pumpApp(
        tester,
        location: '/settings',
        now: _now,
        householdSettings: settings,
        window: const Size(390, 1200),
      );
      await tester.tap(find.text('Quote predefinite'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('share-$annaId')), '60');
      await tester.enterText(
        find.byKey(const ValueKey('share-$brunoId')),
        '45',
      );
      await tester.pump();
      expect(find.text(sharesSumError(1050)), findsOneWidget);
      final save = find.byKey(const ValueKey('shares-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('share-$brunoId')),
        '40',
      );
      await tester.pump();
      expect(find.text(sharesSumError(1050)), findsNothing);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(settings.savedShares, hasLength(1));
      expect(settings.savedShares.single.validFrom, DateTime(2031, 3, 20));
      expect(settings.savedShares.single.weights, {
        annaId: '60.0',
        brunoId: '40.0',
      });
      expect(find.text('Quote salvate'), findsOneWidget);
      expect(router.location, '/settings');
    });

    testWidgets('"Uguali" saves equal weights', (tester) async {
      final settings = FakeHouseholdSettingsRepository();
      await pumpApp(
        tester,
        location: '/settings/shares',
        now: _now,
        householdSettings: settings,
        window: const Size(390, 1200),
      );

      await tester.enterText(find.byKey(const ValueKey('share-$annaId')), '70');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('shares-equal')));
      await tester.pump();
      expect(find.text('50,0'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('shares-save')));
      await tester.pumpAndSettle();

      expect(settings.savedShares.single.weights, {annaId: '1', brunoId: '1'});
    });

    testWidgets('before the start of the household the date is fixed', (
      tester,
    ) async {
      final settings = FakeHouseholdSettingsRepository();
      await pumpApp(
        tester,
        location: '/settings/shares',
        now: DateTime(2031, 2, 20, 9),
        householdSettings: settings,
        window: const Size(390, 1200),
      );

      expect(find.text('1° marzo 2031'), findsOneWidget);
      expect(find.text(sharesNotStartedHelp), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shares-save')));
      await tester.pumpAndSettle();
      expect(settings.savedShares.single.validFrom, DateTime(2031, 3));
    });
  });

  group('I1', () {
    testWidgets('shows "Quote predefinite" with two members', (tester) async {
      await pumpApp(
        tester,
        location: '/settings',
        now: _now,
        window: const Size(390, 1200),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Quote predefinite'), findsOneWidget);
      expect(find.text('50% · 50%'), findsOneWidget);
    });

    testWidgets('has no "Quote predefinite" with one member', (tester) async {
      await pumpApp(
        tester,
        location: '/settings',
        now: _now,
        hub: FakeHubRepository(hubData(activeMembers: 1)),
        window: const Size(390, 1200),
      );

      expect(find.text('Quote predefinite'), findsNothing);
    });
  });

  group('default shares', () {
    test('percentages from weights sum to 100%', () {
      expect(percentTenths({'a': '1', 'b': '1', 'c': '1'}, ['a', 'b', 'c']), {
        'a': 333,
        'b': 333,
        'c': 333,
      });
      expect(percentTenths({'a': '2', 'b': '1'}, ['a', 'b']), {
        'a': 667,
        'b': 333,
      });
      expect(percentTenths({'a': '60.5000', 'b': '39.5000'}, ['a', 'b']), {
        'a': 605,
        'b': 395,
      });
      expect(percentTenths({'a': '1'}, ['a', 'b']), {'a': 1000, 'b': 0});
    });

    test('reads and writes the fields', () {
      expect(parseTenths('33,3'), 333);
      expect(parseTenths('33.3'), 333);
      expect(parseTenths('60'), 600);
      expect(parseTenths('100'), 1000);
      expect(parseTenths('100,1'), isNull);
      expect(parseTenths('1,25'), isNull);
      expect(parseTenths(''), isNull);
      expect(formatTenths(500), '50,0');
      expect(compactPercent(500), '50%');
      expect(compactPercent(333), '33,3%');
      expect(weightsOf({'a': 605, 'b': 395, 'c': 0}), {
        'a': '60.5',
        'b': '39.5',
      });
    });
  });
}
