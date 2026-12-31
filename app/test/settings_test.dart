import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/settings/account_screen.dart';
import 'package:homemade/features/settings/info_screen.dart';
import 'package:homemade/features/settings/recents_preference.dart';
import 'package:homemade/features/settings/security_screen.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/bank_fakes.dart';
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// A linked bank, invented.
OwnConnection _connection(String id, String bank) => OwnConnection(
  id: id,
  bankName: bank,
  country: 'IT',
  status: 'active',
  updatedAt: DateTime(2031, 3, 2),
);

void main() {
  group('I1', () {
    testWidgets('shows the groups App, Casa and Finanze with their subtitles', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: '/settings',
        window: const Size(390, 1200),
        paypal: FakePaypalRepository(paypalMe: 'AnnaEsempio'),
        banks: FakeBankLinkRepository(
          connections: [
            _connection('c1', 'Banca Alfa'),
            _connection('c2', 'Banca Beta'),
          ],
        ),
      );

      expect(find.byType(SettingsScreen), findsOneWidget);
      for (final title in ['App', 'Casa', 'Finanze']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Anna'), findsOneWidget);
      expect(find.text('anna@esempio.test'), findsOneWidget);
      expect(find.text('Teal · Automatico · Icone'), findsOneWidget);
      expect(find.text('Blocco dopo 15 minuti'), findsOneWidget);
      expect(find.text('Versione 1.0.0'), findsOneWidget);
      expect(find.text('Casa Esempio · 2 membri'), findsOneWidget);
      expect(find.text('Banca Alfa, Banca Beta'), findsOneWidget);
      expect(find.text('paypal.me/AnnaEsempio'), findsOneWidget);
      expect(
        find.text('Persone esterne per anticipi e debiti'),
        findsOneWidget,
      );
      expect(find.text('Condivise e personali'), findsOneWidget);
      expect(find.text('Condivisi e personali'), findsOneWidget);
      expect(find.text('Notifiche'), findsOneWidget);
      expect(find.text('Tutte attive'), findsOneWidget);
    });

    testWidgets('says when no bank and no PayPal.Me are there', (tester) async {
      await pumpApp(
        tester,
        location: '/settings',
        window: const Size(390, 1200),
        hub: FakeHubRepository(hubData(activeMembers: 1)),
      );

      expect(find.text('Casa Esempio · 1 membro'), findsOneWidget);
      expect(find.text('Nessuna banca collegata'), findsOneWidget);
      expect(find.text('Nessun PayPal.Me'), findsOneWidget);
    });

    testWidgets('says "Nessun blocco schermo" without a screen lock', (
      tester,
    ) async {
      await pumpApp(tester, location: '/settings', lock: FakeDeviceLock());

      expect(find.text('Nessun blocco schermo'), findsOneWidget);
    });

    testWidgets('opens its pages, and the back returns', (tester) async {
      final router = await pumpApp(
        tester,
        location: '/settings',
        window: const Size(390, 1200),
      );

      for (final (title, path) in [
        ('Anna', '/settings/account'),
        ('Aspetto', '/settings/appearance'),
        ('Sicurezza', '/settings/security'),
        ('Info', '/settings/info'),
        ('Casa e membri', '/settings/household'),
        ('PayPal', '/settings/finance/paypal'),
        ('Categorie', '/settings/finance/categories'),
        ('Tag', '/settings/finance/tags'),
      ]) {
        await tester.tap(find.text(title).first);
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.last.matchedLocation,
          path,
          reason: title,
        );
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(router.location, '/settings');
      }
    });
  });

  group('I2', () {
    testWidgets('shows the name and the email, and saves a new name', (
      tester,
    ) async {
      final account = FakeAccountSettingsRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        accountSettings: account,
      );

      expect(find.byType(AccountScreen), findsOneWidget);
      expect(
        find.text('anna@esempio.test · Accesso con Google'),
        findsOneWidget,
      );
      expect(find.text(accountNote), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('account-name')));
      await tester.pumpAndSettle();
      expect(find.text(nameHelp), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  Anna Esempio  ');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();

      expect(account.savedNames, ['Anna Esempio']);
      expect(find.text('Anna Esempio'), findsOneWidget);
      expect(find.text('Nome salvato'), findsOneWidget);
    });

    testWidgets('refuses an empty name', (tester) async {
      final account = FakeAccountSettingsRepository();
      await pumpApp(
        tester,
        location: '/settings/account',
        accountSettings: account,
      );

      await tester.tap(find.byKey(const ValueKey('account-name')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();

      expect(find.text(emptyNameError), findsOneWidget);
      expect(account.savedNames, isEmpty);
    });

    testWidgets('says when the name cannot be saved', (tester) async {
      final account = FakeAccountSettingsRepository()
        ..error = const PostgrestException(message: 'x', code: '23514');
      await pumpApp(
        tester,
        location: '/settings/account',
        accountSettings: account,
      );

      await tester.tap(find.byKey(const ValueKey('account-name')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Bruno');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();

      expect(find.text('Nome non salvato. Riprova.'), findsOneWidget);
      expect(find.text('Bruno'), findsNothing);
    });
  });

  group('I9', () {
    testWidgets('chooses "Blocco automatico" and saves it on the device', (
      tester,
    ) async {
      final store = MemoryLocalStore();
      await pumpApp(tester, location: '/settings/security', store: store);

      expect(find.byType(SecurityScreen), findsOneWidget);
      expect(find.text('Dopo 15 minuti'), findsOneWidget);
      expect(find.text(securityNote), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('security-lock-after')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subito'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Subito'), findsOneWidget);
      expect(store.values[StartupGate.lockAfterKey], '0');
    });

    testWidgets('"Annulla" keeps the time', (tester) async {
      final store = MemoryLocalStore();
      await pumpApp(tester, location: '/settings/security', store: store);

      await tester.tap(find.byKey(const ValueKey('security-lock-after')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dopo 1 minuto'));
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();

      expect(find.text('Dopo 15 minuti'), findsOneWidget);
      expect(store.values[StartupGate.lockAfterKey], isNull);
    });

    testWidgets('turns off the cover of the recent apps', (tester) async {
      final store = MemoryLocalStore();
      final system = FakeSystemSettings();
      await pumpApp(
        tester,
        location: '/settings/security',
        store: store,
        systemSettings: system,
      );

      final title = find.text('Nascondi il contenuto tra le app recenti');
      expect(title, findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      await tester.tap(title);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(system.hideRecents, [false]);
      expect(store.values[hideRecentsKey], 'off');
    });

    testWidgets('has no switch of the recent apps below Android 13', (
      tester,
    ) async {
      await pumpApp(
        tester,
        location: '/settings/security',
        systemSettings: FakeSystemSettings(recentsSupported: false),
      );

      expect(
        find.text('Nascondi il contenuto tra le app recenti'),
        findsNothing,
      );
    });

    testWidgets('without a screen lock asks to turn one on', (tester) async {
      final system = FakeSystemSettings();
      await pumpApp(
        tester,
        location: '/settings/security',
        lock: FakeDeviceLock(),
        systemSettings: system,
      );

      expect(
        find.text('Il dispositivo non ha un blocco schermo'),
        findsOneWidget,
      );
      expect(find.text('Serve un blocco schermo'), findsOneWidget);

      await tester.tap(find.text('Attiva'));
      await tester.pumpAndSettle();
      expect(system.opened, 1);
    });
  });

  group('I12', () {
    testWidgets('shows the version, the notice read and the licenses', (
      tester,
    ) async {
      final links = <Uri>[];
      await pumpApp(
        tester,
        location: '/settings/info',
        openedLinks: links,
        accountSettings: FakeAccountSettingsRepository(
          notice: (version: 'p1', readAt: DateTime(2031, 3, 2, 10)),
        ),
      );

      expect(find.byType(InfoScreen), findsOneWidget);
      expect(find.text('1.0.0'), findsOneWidget);
      expect(find.text('Letta il 2 mar 2031 · versione p1'), findsOneWidget);
      expect(find.text(licensesNote), findsOneWidget);

      await tester.tap(find.text('Informativa privacy'));
      await tester.pumpAndSettle();
      expect(links.single.path, '/privacy/');

      await tester.tap(find.text('Licenze'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
    });

    testWidgets('says "dev" in a build of the dev flavor', (tester) async {
      await pumpApp(tester, location: '/settings/info', flavor: 'dev');

      expect(find.text('1.0.0 · dev'), findsOneWidget);
    });
  });
}
