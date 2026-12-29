import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:homemade/app.dart';
import 'package:homemade/core/config/app_config.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/config/config_error_app.dart';
import 'package:homemade/core/display/orientation_policy.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/supabase_auth_repository.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/supabase_development_features_repository.dart';
import 'package:homemade/features/device/device_repository.dart';
import 'package:homemade/features/device/supabase_device_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/supabase_bank_link_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/analytics/supabase_analysis_repository.dart';
import 'package:homemade/features/finance/analytics/supabase_reports_repository.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/cache/supabase_finance_remote.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/supabase_classification_remote.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:homemade/features/finance/history/history_repository.dart';
import 'package:homemade/features/finance/history/supabase_history_repository.dart';
import 'package:homemade/features/finance/investments/investments_repository.dart';
import 'package:homemade/features/finance/investments/supabase_investments_repository.dart';
import 'package:homemade/features/finance/savings/piggy_banks_repository.dart';
import 'package:homemade/features/finance/savings/supabase_piggy_banks_repository.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/summary/supabase_summary_repository.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/household/supabase_household_repository.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/hub/sky/weather_license.dart';
import 'package:homemade/features/hub/supabase_hub_repository.dart';
import 'package:homemade/features/location/city_license.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/features/notifications/supabase_app_release_repository.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/pets/supabase_pet_care_repository.dart';
import 'package:homemade/features/pets/supabase_pets_repository.dart';
import 'package:homemade/features/profile_photo/profile_photo_repository.dart';
import 'package:homemade/features/profile_photo/supabase_profile_photo_repository.dart';
import 'package:homemade/features/settings/account_settings_repository.dart';
import 'package:homemade/features/settings/household_settings_repository.dart';
import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:homemade/features/settings/preferences_repository.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/settings/recents_preference.dart';
import 'package:homemade/features/settings/supabase_account_settings_repository.dart';
import 'package:homemade/features/settings/supabase_household_settings_repository.dart';
import 'package:homemade/features/settings/supabase_paypal_repository.dart';
import 'package:homemade/features/settings/supabase_preferences_repository.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/features/startup/supabase_account_repository.dart';
import 'package:homemade/theme/font_license.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicense();
  registerCityLicense();
  registerWeatherLicense();
  OrientationPolicy().start();

  const config = AppConfig.fromEnvironment;
  final missingKeys = config.missingKeys;
  const flavor = AppFlavor.current;
  final mismatchedFlavor = config.matchesFlavor(flavor) ? null : flavor;
  if (missingKeys.isNotEmpty || mismatchedFlavor != null) {
    runApp(
      ConfigErrorApp(
        missingKeys: missingKeys,
        mismatchedFlavor: mismatchedFlavor,
      ),
    );
    return;
  }

  final supabase = await Supabase.initialize(
    url: config.supabaseUrl,
    publishableKey: config.supabasePublishableKey,
    // Supabase prints its own log in debug builds: it stays off, so that
    // nothing about the session reaches the console.
    debug: false,
  );
  final auth = await SupabaseAuthRepository.start(
    auth: supabase.client.auth,
    googleSignIn: GoogleSignIn.instance,
    serverClientId: config.googleWebClientId,
  );

  final banks = SupabaseBankLinkRepository(supabase.client);
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      authRepositoryProvider.overrideWithValue(auth),
      accountRepositoryProvider.overrideWithValue(
        SupabaseAccountRepository(supabase.client),
      ),
      deviceRepositoryProvider.overrideWithValue(
        SupabaseDeviceRepository(supabase.client),
      ),
      householdRepositoryProvider.overrideWithValue(
        SupabaseHouseholdRepository(supabase.client),
      ),
      hubRepositoryProvider.overrideWithValue(
        SupabaseHubRepository(supabase.client),
      ),
      bankLinkRepositoryProvider.overrideWithValue(banks),
      summaryRepositoryProvider.overrideWithValue(
        SupabaseSummaryRepository(supabase.client, banks),
      ),
      analysisRepositoryProvider.overrideWithValue(
        SupabaseAnalysisRepository(supabase.client),
      ),
      historyRepositoryProvider.overrideWithValue(
        SupabaseHistoryRepository(supabase.client),
      ),
      piggyBanksRepositoryProvider.overrideWithValue(
        SupabasePiggyBanksRepository(supabase.client),
      ),
      reportsRepositoryProvider.overrideWithValue(
        SupabaseReportsRepository(supabase.client),
      ),
      investmentsRepositoryProvider.overrideWithValue(
        SupabaseInvestmentsRepository(supabase.client),
      ),
      financeRemoteProvider.overrideWithValue(
        SupabaseFinanceRemote(supabase.client),
      ),
      classificationRemoteProvider.overrideWithValue(
        SupabaseClassificationRemote(supabase.client),
      ),
      transferSuggestionRepositoryProvider.overrideWithValue(
        SupabaseTransferSuggestionRepository(supabase.client),
      ),
      preferencesRepositoryProvider.overrideWithValue(
        SupabasePreferencesRepository(supabase.client),
      ),
      paypalRepositoryProvider.overrideWithValue(
        SupabasePaypalRepository(supabase.client),
      ),
      accountSettingsRepositoryProvider.overrideWithValue(
        SupabaseAccountSettingsRepository(supabase.client),
      ),
      householdSettingsRepositoryProvider.overrideWithValue(
        SupabaseHouseholdSettingsRepository(supabase.client),
      ),
      profilePhotoRepositoryProvider.overrideWithValue(
        SupabaseProfilePhotoRepository(supabase.client),
      ),
      petsRepositoryProvider.overrideWithValue(
        SupabasePetsRepository(supabase.client),
      ),
      petCareRepositoryProvider.overrideWithValue(
        SupabasePetCareRepository(supabase.client),
      ),
      developmentFeaturesRepositoryProvider.overrideWithValue(
        SupabaseDevelopmentFeaturesRepository(supabase.client),
      ),
      appReleaseRepositoryProvider.overrideWithValue(
        SupabaseAppReleaseRepository(supabase.client),
      ),
      weatherRepositoryProvider.overrideWithValue(
        SupabaseWeatherRepository(supabase.client),
      ),
      localStoreProvider.overrideWithValue(SharedPreferencesLocalStore()),
    ],
  );
  // The choice of the recent apps (I9) goes to the system at once.
  unawaited(container.read(recentsControllerProvider.future));
  // Before the first frame, so that it has the colours the user chose.
  final userId = auth.currentUser?.id;
  if (userId != null) {
    await container.read(preferencesStoreProvider).restore(userId);
  }
  runApp(
    UncontrolledProviderScope(container: container, child: const HomemadeApp()),
  );
}
