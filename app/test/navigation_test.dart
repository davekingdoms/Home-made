import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/auth/sign_in_screen.dart';
import 'package:homemade/features/auth/unlock_screen.dart';
import 'package:homemade/features/auth/welcome_screen.dart';
import 'package:homemade/features/dev/screen_index_screen.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart';
import 'package:homemade/features/finance/accounts/manual_account_screen.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/deductions_screen.dart';
import 'package:homemade/features/finance/analytics/reports_screen.dart';
import 'package:homemade/features/finance/analytics/tag_report_screen.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/investments/investment_detail_screen.dart';
import 'package:homemade/features/finance/investments/investment_form_screen.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:homemade/features/finance/plans/plan_detail_screen.dart';
import 'package:homemade/features/finance/savings/piggy_bank_form.dart';
import 'package:homemade/features/finance/savings/piggy_bank_screen.dart';
import 'package:homemade/features/finance/savings/piggy_banks_screen.dart';
import 'package:homemade/features/finance/summary/balances_screen.dart';
import 'package:homemade/features/finance/summary/person_screen.dart';
import 'package:homemade/features/finance/summary/summary_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/household/create_household_screen.dart';
import 'package:homemade/features/household/household_choice_screen.dart';
import 'package:homemade/features/household/invite_screen.dart';
import 'package:homemade/features/household/join_household_screen.dart';
import 'package:homemade/features/hub/hub_screen.dart';
import 'package:homemade/features/location/location_screen.dart';
import 'package:homemade/features/news/news_screen.dart';
import 'package:homemade/features/pets/condition_screen.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:homemade/features/pets/pet_screen.dart';
import 'package:homemade/features/settings/account_screen.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/categories_screen.dart';
import 'package:homemade/features/settings/household_screen.dart';
import 'package:homemade/features/settings/info_screen.dart';
import 'package:homemade/features/settings/location_settings_screen.dart';
import 'package:homemade/features/settings/notifications_screen.dart';
import 'package:homemade/features/settings/paypal_settings_screen.dart';
import 'package:homemade/features/settings/people_screen.dart';
import 'package:homemade/features/settings/pets_screen.dart';
import 'package:homemade/features/settings/security_screen.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:homemade/features/settings/shares_screen.dart';
import 'package:homemade/features/settings/tags_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';
import 'helpers/finance_fakes.dart';
import 'helpers/pump_app.dart';

/// Narrows [finder] to the open bottom sheet: the screen under it stays
/// visible.
Finder inSheet(Finder finder) =>
    find.descendant(of: find.byType(BottomSheet), matching: finder);

void main() {
  // The navigation of a phone; the wide windows are in
  // adaptive_navigation_test.dart.
  usePhoneWindow();

  // The inventory of the specification; the development screens are apart.
  final inventory = screenCatalog
      .where((entry) => entry.level != ScreenLevel.development)
      .toList();
  final screens = inventory.where((entry) => !entry.isSheet).toList();
  final sheets = inventory.where((entry) => entry.isSheet).toList();

  group('catalog', () {
    test('has the 48 screens and 9 sheets of the specification', () {
      expect(screens, hasLength(48));
      expect(sheets, hasLength(9));
    });

    test('has the component catalog as its only development screen', () {
      final development = screenCatalog
          .where((entry) => entry.level == ScreenLevel.development)
          .toList();
      expect(development.map((entry) => entry.code), [componentCatalogCode]);
      expect(development.single.path, '/dev/components');
    });

    test('has unique codes and paths', () {
      final routes = screenCatalog.where((entry) => !entry.isSheet).toList();
      final codes = screenCatalog.map((entry) => entry.code).toSet();
      final paths = [
        for (final entry in routes) ...[entry.path, ...entry.otherPaths.keys],
      ];
      expect(codes, hasLength(screenCatalog.length));
      expect(paths.toSet(), hasLength(paths.length));
    });

    test('has a second path only for A9, from the settings', () {
      final others = {
        for (final entry in screenCatalog)
          if (entry.otherPaths.isNotEmpty) entry.code: entry.otherPaths,
      };
      expect(others, {
        'A9': {settingsInvitePath: 'dalle impostazioni'},
      });
    });

    test('links only to codes that exist', () {
      for (final entry in screenCatalog) {
        for (final code in entry.opens) {
          expect(() => screenByCode(code), returnsNormally, reason: code);
        }
      }
    });
  });

  group('every screen opens at its path', () {
    for (final entry in screens) {
      for (final location in entry.exampleLocations.keys) {
        testWidgets('${entry.code} at $location', (tester) async {
          // A cold start passes through the startup screen, which forgets
          // the sub-screens of the household: they open from A7.
          final household = location.startsWith('/household/');
          final router = await pumpApp(
            tester,
            location: household ? '/household' : location,
            // Sign-in (A2), first access (A3), the household (A7–A10) and
            // the location (A11) show only while their step is missing; once
            // done they lead to the hub.
            auth: FakeAuthRepository(signedIn: entry.code != 'A2'),
            // Animali opens only with its feature on.
            flavor: entry.feature == null ? null : 'dev',
            development: FakeDevelopmentFeaturesRepository({?entry.feature}),
            // F2 opens only from the start of the invented household.
            now: entry.code == 'F2' ? DateTime(2031, 12, 6, 9) : null,
            store: MemoryLocalStore(locationChosen: entry.code != 'A11'),
            accounts: FakeAccountRepository(
              status: switch (entry.code) {
                'A3' => newAccount,
                'A7' || 'A8' || 'A9' || 'A10' => noHouseholdAccount,
                _ => readyAccount,
              },
            ),
          );
          if (household) {
            router.go(location);
            await tester.pumpAndSettle();
          }

          expect(router.location, location);
          switch (entry.code) {
            case 'B1':
              expect(find.byType(HubScreen), findsOneWidget);
              expect(find.text('Casa Esempio'), findsOneWidget);
              return;
            case 'M1':
              expect(find.byType(PetCareScreen), findsOneWidget);
              return;
            case 'M2':
              // The example id is no animal.
              expect(find.byType(PetScreen), findsOneWidget);
              expect(find.text(petGoneText), findsOneWidget);
              return;
            case 'M3':
              expect(find.byType(ConditionScreen), findsOneWidget);
              expect(find.text(petGoneText), findsOneWidget);
              return;
            case 'I3':
              expect(find.byType(AppearanceScreen), findsOneWidget);
              return;
            case 'A2':
              expect(find.byType(SignInScreen), findsOneWidget);
              return;
            case 'A3':
              expect(find.byType(WelcomeScreen), findsOneWidget);
              return;
            case 'A7':
              expect(find.byType(HouseholdChoiceScreen), findsOneWidget);
              return;
            case 'A8':
              expect(find.byType(CreateHouseholdScreen), findsOneWidget);
              return;
            case 'A9':
              expect(find.byType(InviteScreen), findsOneWidget);
              return;
            case 'A10':
              expect(find.byType(JoinHouseholdScreen), findsOneWidget);
              return;
            case 'A11':
              expect(find.byType(LocationScreen), findsOneWidget);
              return;
            case 'A1':
              // A preview: A1 covers the app from outside the router.
              expect(find.byType(UnlockScreen), findsOneWidget);
              return;
            case 'C1':
              expect(find.byType(SummaryScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsOneWidget);
              return;
            case 'C2':
              expect(find.byType(BalancesScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'C3':
              // The example id is not a member.
              expect(find.byType(PersonScreen), findsOneWidget);
              expect(find.text(unknownPersonText), findsOneWidget);
              return;
            case 'D1':
              expect(find.byType(TransactionsList), findsOneWidget);
              expect(find.byType(NavigationBar), findsOneWidget);
              return;
            case 'E1':
              // The example id is not in the cache.
              expect(find.byType(TransactionDetailScreen), findsOneWidget);
              expect(find.text('Movimento non disponibile'), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'E6':
              // The example id is not in the cache.
              expect(find.byType(PlanDetailScreen), findsOneWidget);
              expect(find.text('Movimento non disponibile'), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'F2':
              expect(find.byType(NewMovementScreen), findsOneWidget);
              expect(find.text(newMovementTitle), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'H1':
              expect(find.byType(AccountsScreen), findsOneWidget);
              expect(find.text(firstBankTitle), findsOneWidget);
              expect(find.byType(NavigationBar), findsOneWidget);
              return;
            case 'H2':
              // The example id is not an own account.
              expect(find.byType(AccountDetailScreen), findsOneWidget);
              expect(find.text(accountMissingText), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'H5':
              expect(find.byType(ManualAccountScreen), findsOneWidget);
              expect(find.text(manualAccountTitle), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'H4':
              expect(find.byType(BankLinkScreen), findsOneWidget);
              expect(find.text(allBanksLabel(2)), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'H6':
              expect(find.byType(CredentialsScreen), findsOneWidget);
              expect(find.text(appIdLabel), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'H7':
              // An unknown investment, as from an old link.
              expect(find.byType(InvestmentDetailScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'H8':
              expect(find.byType(InvestmentFormScreen), findsOneWidget);
              expect(find.text(newInvestmentTitle), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'C4':
              expect(find.byType(PiggyBanksScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'C4.1':
              // An unknown piggy bank, as from an old link.
              expect(find.byType(PiggyBankScreen), findsOneWidget);
              expect(find.text(piggyBankMissingTitle), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'C4.2':
              expect(find.byType(PiggyBankFormScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'G1':
              expect(find.byType(AnalysisScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsOneWidget);
              return;
            case 'G2':
              expect(find.byType(ReportsScreen), findsOneWidget);
              expect(find.byType(NavigationBar), findsNothing);
              return;
            case 'G2.1':
              expect(find.byType(TagReportScreen), findsOneWidget);
              return;
            case 'G2.2':
              expect(find.byType(DeductionsScreen), findsOneWidget);
              return;
            case 'I13':
              expect(find.byType(PaypalSettingsScreen), findsOneWidget);
              expect(
                find.descendant(
                  of: find.byType(AppBar),
                  matching: find.text('PayPal'),
                ),
                findsOneWidget,
              );
              return;
            case 'I1':
              expect(find.byType(SettingsScreen), findsOneWidget);
              return;
            case 'I2':
              expect(find.byType(AccountScreen), findsOneWidget);
              return;
            case 'I3.1':
              expect(find.byType(LocationSettingsScreen), findsOneWidget);
              return;
            case 'I6':
              expect(find.byType(CategoriesScreen), findsOneWidget);
              return;
            case 'I7':
              expect(find.byType(TagsScreen), findsOneWidget);
              return;
            case 'I8':
              expect(find.byType(PeopleScreen), findsOneWidget);
              return;
            case 'I9':
              expect(find.byType(SecurityScreen), findsOneWidget);
              return;
            case 'I11':
              expect(find.byType(NotificationsScreen), findsOneWidget);
              return;
            case 'I12':
              expect(find.byType(InfoScreen), findsOneWidget);
              return;
            case 'I12.1':
              expect(find.byType(NewsScreen), findsOneWidget);
              return;
            case 'I4':
              expect(find.byType(HouseholdScreen), findsOneWidget);
              expect(find.text('Casa Esempio'), findsOneWidget);
              return;
            case 'I4.1':
              expect(find.byType(PetsScreen), findsOneWidget);
              return;
            case 'I5':
              expect(find.byType(SharesScreen), findsOneWidget);
              return;
          }
          expect(find.text(entry.label), findsOneWidget);
          expect(find.text('Segnaposto'), findsOneWidget);
          // The bottom bar shows on the tabs only.
          expect(
            find.byType(NavigationBar),
            entry.level == ScreenLevel.section ? findsOneWidget : findsNothing,
          );
        });
      }
    }
  });

  group('every other path opens at its path', () {
    for (final entry in screens) {
      for (final MapEntry(key: path, value: from) in entry.otherPaths.entries) {
        testWidgets('${entry.code} $from at $path', (tester) async {
          final router = await pumpApp(tester, location: path);

          expect(router.location, path);
          expect(find.byType(InviteScreen), findsOneWidget);
          expect(find.byType(BackButton), findsOneWidget);
        });

        testWidgets('${entry.code} $from opens from the screen index', (
          tester,
        ) async {
          final router = await pumpApp(tester, location: screenIndexPath);
          final tile = find.byKey(ValueKey('index-${entry.code}-$path'));
          await tester.scrollUntilVisible(tile, 200);
          await tester.tap(tile);
          await tester.pumpAndSettle();

          expect(router.location, path);
          expect(find.text('${entry.title} ($from)'), findsNothing);
          expect(find.byType(InviteScreen), findsOneWidget);
        });
      }
    }
  });

  group('every sheet opens from the screen index', () {
    for (final entry in sheets) {
      testWidgets(entry.code, (tester) async {
        await pumpApp(tester, location: screenIndexPath);
        final tile = find.byKey(ValueKey('index-${entry.code}'));
        await tester.scrollUntilVisible(tile, 200);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.byType(BottomSheet), findsOneWidget);
        expect(inSheet(find.text(entry.label)), findsOneWidget);
        expect(inSheet(find.text('Segnaposto')), findsOneWidget);

        await systemBack(tester);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(ScreenIndexScreen), findsOneWidget);
      });
    }
  });

  group('hub', () {
    testWidgets('opens Finance and the settings', (tester) async {
      final router = await pumpApp(tester);

      await tester.tap(hubFinanceCard);
      await tester.pumpAndSettle();
      expect(router.location, '/finance/summary');

      await tester.tap(find.text('Finanze'));
      await tester.pumpAndSettle();
      expect(router.location, '/');

      await tester.tap(hubAvatar);
      await tester.pumpAndSettle();
      expect(router.location, '/settings');
      expect(find.text('Indice delle schermate'), findsNothing);
    });

    testWidgets('"Invita un membro" opens A9 on top of I4, and '
        'the back returns there', (tester) async {
      final router = await pumpApp(tester, location: '/settings/household');

      await tester.tap(find.text(inviteMemberLabel));
      await tester.pumpAndSettle();
      // Pushed on top of I4, at its own path.
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        settingsInvitePath,
      );
      expect(find.byType(InviteScreen), findsOneWidget);
      expect(find.text(inviteLaterLabel), findsNothing);
      expect(find.text(inviteContinueLabel), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(router.location, '/settings/household');

      await tester.tap(find.text(inviteMemberLabel));
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(router.location, '/settings/household');
      expect(find.byType(HouseholdScreen), findsOneWidget);
    });

    testWidgets('I1 opens I4, which has "Invita un membro"', (tester) async {
      final router = await pumpApp(tester, location: '/settings');

      expect(find.text(inviteMemberLabel), findsNothing);
      await tester.scrollUntilVisible(find.text('Casa e membri'), 200);
      await tester.tap(find.text('Casa e membri'));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/settings/household',
      );
      expect(find.text(inviteMemberLabel), findsOneWidget);
    });

    testWidgets('the settings of the dev flavor open the screen index', (
      tester,
    ) async {
      await pumpApp(tester, location: '/settings', flavor: 'dev');

      final link = find.text('Indice delle schermate');
      await tester.scrollUntilVisible(link, 200);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.byType(ScreenIndexScreen), findsOneWidget);
    });

    testWidgets('shows only the sections that are built', (tester) async {
      await pumpApp(tester);

      expect(find.text('In arrivo'), findsNothing);
      for (final name in ['Dispensa', 'Documenti', 'Animali']) {
        expect(find.text(name), findsNothing);
      }
    });
  });

  group('system back', () {
    testWidgets('goes from Movimenti to Riepilogo, then to the hub', (
      tester,
    ) async {
      final router = await pumpApp(tester);
      await tester.tap(hubFinanceCard);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movimenti'));
      await tester.pumpAndSettle();
      expect(find.byType(TransactionsList), findsOneWidget);

      await systemBack(tester);
      expect(find.byType(SummaryScreen), findsOneWidget);
      expect(router.location, '/finance/summary');

      await systemBack(tester);
      expect(find.byType(HubScreen), findsOneWidget);
      expect(router.location, '/');
    });

    testWidgets('closes the sheet, then the detail, then leaves the tab', (
      tester,
    ) async {
      final finance = FakeFinanceRemote()
        ..addMovement(
          transactionOf(
            exampleId,
            cents: -8240,
            date: startDate,
            counterparty: 'Alimentari Uno',
          ),
        );
      final router = await pumpApp(
        tester,
        location: '/finance/transactions/$exampleId',
        finance: finance,
      );
      await tester.tap(find.text('Tipo'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('Tipo di movimento')), findsOneWidget);

      await systemBack(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(TransactionDetailScreen), findsOneWidget);

      await systemBack(tester);
      expect(find.byType(TransactionsList), findsOneWidget);

      await systemBack(tester);
      expect(find.byType(SummaryScreen), findsOneWidget);

      await systemBack(tester);
      expect(router.location, '/');
    });

    testWidgets('goes from settings to the hub', (tester) async {
      final router = await pumpApp(tester, location: '/settings/account');

      await systemBack(tester);
      expect(router.location, '/settings');

      await systemBack(tester);
      expect(router.location, '/');
    });
  });

  group('"+" button', () {
    testWidgets('shows on Riepilogo and Movimenti only', (tester) async {
      await pumpApp(tester, location: '/finance/summary');
      expect(find.byType(FloatingActionButton), findsOneWidget);

      await tester.tap(find.text('Movimenti'));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsOneWidget);

      for (final tab in ['Analisi', 'Conti']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(find.byType(FloatingActionButton), findsNothing);
      }
    });

    testWidgets('opens F2 on Spesa above the section', (tester) async {
      final router = await pumpApp(
        tester,
        location: '/finance/transactions',
        now: DateTime(2031, 12, 6, 10),
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(NewMovementScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await systemBack(tester);
      expect(find.byType(TransactionsList), findsOneWidget);
      expect(router.location, '/finance/transactions');
    });
  });

  testWidgets('each tab keeps its place in the bar order', (tester) async {
    final router = await pumpApp(tester, location: '/finance/summary');
    const tabs = {
      'Movimenti': '/finance/transactions',
      'Analisi': '/finance/analytics',
      'Conti': '/finance/accounts',
      'Riepilogo': '/finance/summary',
    };
    for (final tab in tabs.entries) {
      await tester.tap(find.text(tab.key));
      await tester.pumpAndSettle();
      expect(router.location, tab.value);
    }
  });
}
