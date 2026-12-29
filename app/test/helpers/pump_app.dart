import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/app.dart';
import 'package:homemade/core/config/app_config.dart';
import 'package:homemade/core/links/file_sharer.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/core/links/text_sharer.dart';
import 'package:homemade/core/push/push_messaging.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/core/shortcuts/app_shortcuts.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_header.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/device/device_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_flow.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/key_file.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:homemade/features/finance/history/history_repository.dart';
import 'package:homemade/features/finance/investments/investments_repository.dart';
import 'package:homemade/features/finance/savings/piggy_banks_repository.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/household/invite_link.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/location/city_list.dart';
import 'package:homemade/features/location/location_access.dart';
import 'package:homemade/features/news/news.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/profile_photo/photo_picker.dart';
import 'package:homemade/features/profile_photo/profile_photo_repository.dart';
import 'package:homemade/features/settings/account_settings_repository.dart';
import 'package:homemade/features/settings/household_settings_repository.dart';
import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:homemade/features/settings/preferences_repository.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:material_ui/material_ui.dart';

import 'analysis_fakes.dart';
import 'bank_fakes.dart';
import 'fake_auth_repository.dart';
import 'fakes.dart';
import 'finance_fakes.dart';
import 'history_fakes.dart';
import 'investment_fakes.dart';
import 'pet_care_fakes.dart';
import 'reports_fakes.dart';
import 'savings_fakes.dart';

/// Configuration of the tests, with invented addresses.
const testConfig = AppConfig(
  appEnv: 'test',
  supabaseUrl: 'https://example.supabase.co',
  supabasePublishableKey: 'placeholder',
  googleWebClientId: 'placeholder.apps.googleusercontent.com',
  pagesBaseUrl: 'https://example.pages.dev',
);

/// Window of a phone, in dp: a compact window.
const phoneWindow = Size(400, 800);

/// Makes the window of the test [size] dp, until the end of the test.
void setWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
}

/// Gives every test of the enclosing group, or file, the window of a
/// phone; without it the window of the tests is 800 × 600 dp, a medium one.
void usePhoneWindow() {
  final view = TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .implicitView!;
  setUp(() => view.physicalSize = phoneWindow * view.devicePixelRatio);
  tearDown(view.resetPhysicalSize);
}

/// Pumps the whole app, started at [location], and returns its router.
///
/// Every dependency is a fake: [auth] defaults to an open session, and
/// [accounts] to an account that has done every step. [openedLinks]
/// collects the pages the app opens in the browser. [config] defaults to
/// [testConfig], whose `APP_ENV` is not `dev`. [window] sets the size of the
/// window, in dp. [lock] defaults to a device with a screen lock that
/// unlocks at once, so the hub has no notice of it; [clock] to a clock that
/// stays still.
/// [households] defaults to a household repository that always succeeds;
/// [hub] defaults to the numbers of [hubData], [summary] to the ones of
/// [summaryData]. [now], when given, is the
/// time of the device for the dates of the hub and of A8–A10; [wallClock]
/// is a clock that moves.
/// [sharedTexts] collects what the app hands to the share sheet; [flavor]
/// is the flavor of the build, for the invite links and the settings.
/// [locationAccess] and [cities] default to a permission granted and the
/// invented [testCities]. [finance] defaults to finances without movements,
/// with the number to classify of [hub] (the same function on Supabase);
/// [classification] to writes that change [finance] as Supabase would;
/// [financeDatabases] to caches in memory. [banks] defaults to invented
/// banks with no own connection nor application, [keyPicker] to a picker
/// that gives an invented key, [investments] to none,
/// [analysis] to the numbers of [analysisNumbers], [reports] to the ones of
/// [reportTags] and [reportDeductions]. [weather] defaults to
/// a clear sky, [news] to an app without news, [push] to a build without
/// notifications, [releases] to no version of the app.
Future<GoRouter> pumpApp(
  WidgetTester tester, {
  String location = '/',
  AppConfig config = testConfig,
  AuthRepository? auth,
  AccountRepository? accounts,
  DeviceRepository? devices,
  HouseholdRepository? households,
  HubRepository? hub,
  SummaryRepository? summary,
  LocalStore? store,
  List<Uri>? openedLinks,
  Size? window,
  DeviceLock? lock,
  FakeClock? clock,
  DateTime? now,
  DateTime Function()? wallClock,
  List<String>? sharedTexts,
  String? flavor,
  LocationAccess? locationAccess,
  CitySource? cities,
  PreferencesRepository? preferences,
  PaypalRepository? paypal,
  AccountSettingsRepository? accountSettings,
  HouseholdSettingsRepository? householdSettings,
  ProfilePhotoRepository? photos,
  PhotoPicker? photoPicker,
  PetsRepository? pets,
  PetCareRepository? petCare,
  DevelopmentFeaturesRepository? development,
  SystemSettings? systemSettings,
  FakeFinanceRemote? finance,
  FakeClassificationRemote? classification,
  FinanceDatabaseOpener? financeDatabases,
  BankLinkRepository? banks,
  InvestmentsRepository? investments,
  AnalysisRepository? analysis,
  ReportsRepository? reports,
  PiggyBanksRepository? piggyBanks,
  HistoryRepository? history,
  FileSharer? fileSharer,
  KeyFilePicker? keyPicker,
  FakeAppShortcuts? shortcuts,
  TransferSuggestionRepository? transferSuggestions,
  WeatherRepository? weather,
  PushMessaging? push,
  AppReleaseRepository? releases,
  List<NewsEntry> news = const [],
}) async {
  if (window != null) setWindow(tester, window);
  final hubRepository = hub ?? FakeHubRepository();
  final householdRepository = households ?? FakeHouseholdRepository();
  final financeRemote =
      finance ??
      FakeFinanceRemote(
        unclassifiedOf: hubRepository is FakeHubRepository
            ? () => hubRepository.data.unclassified
            : null,
      );
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      authRepositoryProvider.overrideWithValue(auth ?? FakeAuthRepository()),
      accountRepositoryProvider.overrideWithValue(
        accounts ?? FakeAccountRepository(),
      ),
      deviceRepositoryProvider.overrideWithValue(
        devices ?? FakeDeviceRepository(),
      ),
      householdRepositoryProvider.overrideWithValue(householdRepository),
      hubRepositoryProvider.overrideWithValue(hubRepository),
      summaryRepositoryProvider.overrideWithValue(
        summary ?? FakeSummaryRepository(),
      ),
      bankLinkRepositoryProvider.overrideWithValue(
        banks ?? FakeBankLinkRepository(),
      ),
      analysisRepositoryProvider.overrideWithValue(
        analysis ?? FakeAnalysisRepository(),
      ),
      reportsRepositoryProvider.overrideWithValue(
        reports ?? FakeReportsRepository(),
      ),
      historyRepositoryProvider.overrideWithValue(
        history ?? FakeHistoryRepository(),
      ),
      piggyBanksRepositoryProvider.overrideWithValue(
        piggyBanks ?? FakePiggyBanksRepository(),
      ),
      fileSharerProvider.overrideWithValue(fileSharer ?? FakeFileSharer()),
      investmentsRepositoryProvider.overrideWithValue(
        investments ?? FakeInvestmentsRepository(),
      ),
      keyFilePickerProvider.overrideWithValue(keyPicker ?? fakeKeyPicker()),
      appShortcutsProvider.overrideWithValue(shortcuts ?? FakeAppShortcuts()),
      financeRemoteProvider.overrideWithValue(financeRemote),
      classificationRemoteProvider.overrideWithValue(
        classification ?? FakeClassificationRemote(financeRemote),
      ),
      if (transferSuggestions != null)
        transferSuggestionRepositoryProvider.overrideWithValue(
          transferSuggestions,
        ),
      financeDatabaseOpenerProvider.overrideWithValue(
        financeDatabases ?? MemoryDatabases().opener,
      ),
      if (wallClock != null)
        wallClockProvider.overrideWithValue(wallClock)
      else if (now != null)
        wallClockProvider.overrideWithValue(() => now),
      weatherRepositoryProvider.overrideWithValue(
        weather ?? FakeWeatherRepository(),
      ),
      pushMessagingProvider.overrideWithValue(
        push ?? FakePushMessaging(configured: false),
      ),
      appReleaseRepositoryProvider.overrideWithValue(
        releases ?? FakeAppReleaseRepository(),
      ),
      newsProvider.overrideWithValue(news),
      localStoreProvider.overrideWithValue(store ?? MemoryLocalStore()),
      deviceLockProvider.overrideWithValue(
        lock ?? FakeDeviceLock(secure: true, unlocks: true),
      ),
      monotonicClockProvider.overrideWithValue((clock ?? FakeClock()).call),
      linkOpenerProvider.overrideWithValue(
        (uri) async => openedLinks?.add(uri),
      ),
      textSharerProvider.overrideWithValue(
        (text) async => sharedTexts?.add(text),
      ),
      locationAccessProvider.overrideWithValue(
        locationAccess ?? FakeLocationAccess(),
      ),
      preferencesRepositoryProvider.overrideWithValue(
        preferences ?? FakePreferencesRepository(),
      ),
      paypalRepositoryProvider.overrideWithValue(
        paypal ?? FakePaypalRepository(),
      ),
      accountSettingsRepositoryProvider.overrideWithValue(
        accountSettings ?? FakeAccountSettingsRepository(),
      ),
      householdSettingsRepositoryProvider.overrideWithValue(
        householdSettings ??
            FakeHouseholdSettingsRepository(
              invites: householdRepository is FakeHouseholdRepository
                  ? householdRepository
                  : null,
            ),
      ),
      profilePhotoRepositoryProvider.overrideWithValue(
        photos ?? FakeProfilePhotoRepository(),
      ),
      photoPickerProvider.overrideWithValue(photoPicker ?? () async => null),
      petsRepositoryProvider.overrideWithValue(pets ?? FakePetsRepository()),
      petCareRepositoryProvider.overrideWithValue(
        petCare ?? FakePetCareRepository(),
      ),
      developmentFeaturesRepositoryProvider.overrideWithValue(
        development ?? FakeDevelopmentFeaturesRepository(),
      ),
      systemSettingsProvider.overrideWithValue(
        systemSettings ?? FakeSystemSettings(),
      ),
      citySourceProvider.overrideWithValue(cities ?? FakeCitySource()),
      buildFlavorProvider.overrideWithValue(flavor),
      inviteLinksProvider.overrideWithValue(
        InviteLinks(pagesBaseUrl: config.pagesBaseUrl, flavor: flavor),
      ),
      bankLinkReturnsProvider.overrideWithValue(
        BankLinkReturns(flavor: flavor),
      ),
      appRouterProvider.overrideWith((ref) {
        final gate = ref.watch(startupGateProvider);
        final router = buildAppRouter(
          startup: gate,
          inviteLinks: ref.watch(inviteLinksProvider),
          onInviteLink: gate.receiveInvite,
          bankLinkReturns: ref.watch(bankLinkReturnsProvider),
          onBankLinkReturn: ref.watch(bankLinkFlowProvider).finish,
          initialLocation: location,
          flavor: flavor,
        );
        ref.onDispose(router.dispose);
        return router;
      }),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const HomemadeApp()),
  );
  await tester.pumpAndSettle();
  final router = container.read(appRouterProvider);
  return router;
}

/// The large card of Finance in the hub.
Finder get hubFinanceCard => find.byType(HubFeatureCard);

/// The avatar of the hub, by its tooltip.
Finder get hubAvatar => find.byWidgetPredicate(
  (widget) => widget is Tooltip && widget.message == HubHeader.settingsLabel,
);

/// Presses the system back button.
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// Plays the predictive back gesture of Android, from the left edge to its
/// end.
Future<void> systemBackGesture(WidgetTester tester) async {
  Future<void> send(MethodCall call) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        const StandardMethodCodec().encodeMethodCall(call),
        (_) {},
      );
  await send(
    const MethodCall('startBackGesture', <String, Object>{
      'touchOffset': <double>[5, 300],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(const MethodCall('commitBackGesture'));
  await tester.pumpAndSettle();
}

extension RouterLocation on GoRouter {
  /// The path the router currently shows.
  String get location => routerDelegate.currentConfiguration.uri.path;
}

/// The shortcuts of the icon, in memory: [choose] plays the launcher.
class FakeAppShortcuts implements AppShortcuts {
  /// The shortcuts the app set.
  List<AppShortcut> shortcuts = const [];
  void Function(String type)? _onChosen;

  @override
  Future<void> start(
    List<AppShortcut> shortcuts,
    void Function(String type) onChosen,
  ) async {
    this.shortcuts = shortcuts;
    _onChosen = onChosen;
  }

  /// The user chose the shortcut [type] on the launcher.
  void choose(String type) => _onChosen?.call(type);
}
