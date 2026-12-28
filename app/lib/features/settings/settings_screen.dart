import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/placeholder_screen.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/dev/screen_index_screen.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/notifications/push_registration.dart';
import 'package:homemade/features/settings/categories_screen.dart'
    show categoriesSubtitle, categoriesTitle;
import 'package:homemade/features/settings/default_shares.dart';
import 'package:homemade/features/settings/notifications_screen.dart'
    show notificationsSubtitle;
import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:homemade/features/settings/people_screen.dart'
    show peopleSubtitle, peopleTitle;
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/settings/security_screen.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/settings/tags_screen.dart'
    show tagsSubtitle, tagsTitle;
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'settings_screen.g.dart';

/// What the rows of I1 that read the server say: the PayPal.Me name and the
/// banks linked; each null when it could not be read.
typedef SettingsSummary = ({String? paypalMe, List<String>? banks});

/// Reads [SettingsSummary] each time I1 opens.
@riverpod
Future<SettingsSummary> settingsSummary(Ref ref) async {
  Future<T?> orNull<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on Object {
      return null;
    }
  }

  final (profile, connections) = await (
    orNull(() => ref.read(paypalRepositoryProvider).read()),
    orNull(() => ref.read(bankLinkRepositoryProvider).readActiveConnections()),
  ).wait;
  return (
    paypalMe: profile == null ? null : profile.paypalMe ?? '',
    banks: connections == null
        ? null
        : {for (final connection in connections) connection.bankName}.toList(),
  );
}

/// The version of the app, as Android gives it; null until it is read.
@Riverpod(keepAlive: true)
Future<String?> appVersion(Ref ref) =>
    ref.watch(systemSettingsProvider).appVersion();

/// The version of the app as I1 and I12 show it: "1.0.0", with "dev" in a
/// build of the `dev` [flavor].
String versionLabel(String? version, {String? flavor = AppFlavor.current}) {
  final name = version ?? '…';
  return flavor == AppFlavor.dev ? '$name · dev' : name;
}

/// The subtitle of "Sicurezza" in I1 and of "Blocco automatico" in I9:
/// "Blocco dopo 15 minuti", "Blocco subito", or "Nessun blocco schermo" on
/// a device without a secure screen lock.
String lockSubtitle(Duration after, {required bool secure}) {
  if (!secure) return 'Nessun blocco schermo';
  return 'Blocco ${lockChoiceLabel(after).toLowerCase()}';
}

/// The note under "In sviluppo" of I1.
const developmentNote =
    'Solo in questa app di prova. Valgono per tutti i membri della casa: una '
    'funzione spenta non la vede nessuno.';

/// What I1 says when a feature of "In sviluppo" could not be changed.
const developmentOffline = 'Serve la connessione';
const developmentFailed = 'Modifica non salvata. Riprova.';

/// Settings (I1), opened from the avatar of the hub: the groups App, Casa
/// and Finanze (`docs/spec/impostazioni.md`, I1). A row appears when its
/// screen is built: the switch of the income comes with its iteration.
/// Quote predefinite only with two members or more.
class SettingsScreen extends ConsumerStatefulWidget {
  const new({this.flavor = AppFlavor.current, super.key});

  /// The flavor of the build: in `dev` I1 ends with the features still being
  /// built and the screen index.
  final String? flavor;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    // The name, the household and the screen lock, as the hub reads them:
    // read here only when I1 opens before the hub ever read them, as from
    // a link.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final hub = ref.read(hubControllerProvider);
      if (hub.freshness == HubFreshness.loading && hub.data == null) {
        unawaited(ref.read(hubControllerProvider.notifier).refresh());
      }
      unawaited(ref.read(developmentFeaturesProvider.notifier).refresh());
    });
  }

  Future<void> _chooseDevelopment(
    DevelopmentFeature feature, {
    required bool on,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(developmentFeaturesProvider.notifier)
          .choose(feature, on: on);
    } on Object catch (error) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(switch (RemoteFailure.of(error)) {
              RemoteFailure.connection => developmentOffline,
              RemoteFailure.server => developmentFailed,
            }),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = widget.flavor;
    final hub = ref.watch(hubControllerProvider);
    final data = hub.data;
    final gate = ref.watch(startupGateProvider);
    final user = ref.watch(authRepositoryProvider).currentUser;
    final appearance = ref.watch(appearanceControllerProvider);
    final labels = ref.watch(hubLabelsProvider);
    final preferences = ref.watch(preferencesStoreProvider);
    final development = ref.watch(developmentFeaturesProvider);
    final notificationsAllowed = ref.watch(pushRegistrationProvider);
    final summary = ref.watch(settingsSummaryProvider).value;
    final version = ref.watch(appVersionProvider).value;
    final name = data?.displayName ?? gate.displayName ?? user?.name ?? '';
    final members = data?.activeMembers;
    // The pages of the settings go on top of I1, so the back returns here
    // (I13 lives under I5); H1 opens with its section, as from the hub.
    void open(String code) {
      final entry = screenByCode(code);
      if (code.startsWith('I')) {
        unawaited(context.push<void>(entry.location!));
      } else {
        openScreenEntry(context, GoRouter.of(context), entry);
      }
    }

    final shares = ref.watch(
      financeControllerProvider.select((finance) => finance.snapshot),
    );
    final banks = summary?.banks;
    final paypalMe = summary?.paypalMe;
    return SettingsPage(
      title: screenByCode('I1').title,
      children: [
        const SettingsGroupTitle('App'),
        SettingsCard(
          children: [
            SettingsTile(
              key: const ValueKey('settings-account'),
              leading: AccountPhoto(
                name: name,
                url: data?.avatarUrl,
                size: AppSizes.listAvatar,
              ),
              title: name,
              subtitle: user?.email,
              strongTitle: true,
              minHeight: 72,
              onTap: () => open('I2'),
            ),
            SettingsTile(
              icon: Symbols.palette_rounded,
              title: screenByCode('I3').title,
              subtitle: [
                appearance.palette.label,
                appearance.themeMode.label,
                switch (labels) {
                  HubHouseLabels.icons => 'Icone',
                  HubHouseLabels.text => 'Testo',
                },
              ].join(' · '),
              onTap: () => open('I3'),
            ),
            ListenableBuilder(
              listenable: gate,
              builder: (context, _) => SettingsTile(
                icon: Symbols.lock_rounded,
                title: screenByCode('I9').title,
                subtitle: lockSubtitle(
                  gate.lockAfter,
                  secure: hub.deviceSecure ?? true,
                ),
                onTap: () => open('I9'),
              ),
            ),
            ListenableBuilder(
              listenable: preferences,
              builder: (context, _) => SettingsTile(
                icon: Symbols.notifications_rounded,
                title: screenByCode('I11').title,
                subtitle: notificationsSubtitle(
                  preferences.value.notificationsOff.intersection(
                    NotificationGroup.shown(development).toSet(),
                  ),
                  allowed: notificationsAllowed,
                ),
                onTap: () => open('I11'),
              ),
            ),
            SettingsTile(
              icon: Symbols.info_rounded,
              title: screenByCode('I12').title,
              subtitle: 'Versione ${version ?? '…'}',
              onTap: () => open('I12'),
            ),
          ],
        ),
        const SettingsGroupTitle('Casa'),
        SettingsCard(
          children: [
            SettingsTile(
              icon: Symbols.home_rounded,
              title: screenByCode('I4').title,
              subtitle: data == null || members == null
                  ? null
                  : '${data.householdName} · '
                        '$members ${members == 1 ? 'membro' : 'membri'}',
              onTap: () => open('I4'),
            ),
          ],
        ),
        const SettingsGroupTitle('Finanze'),
        SettingsCard(
          children: [
            // Only with two members or more.
            if (members != null && members > 1)
              SettingsTile(
                icon: Symbols.pie_chart_rounded,
                title: screenByCode('I5').title,
                subtitle: shares == null ? null : sharesSubtitle(shares),
                onTap: () => open('I5'),
              ),
            SettingsTile(
              icon: Symbols.account_balance_rounded,
              title: 'Conti collegati',
              subtitle: banks == null
                  ? null
                  : banks.isEmpty
                  ? 'Nessuna banca collegata'
                  : banks.join(', '),
              onTap: () => open('H1'),
            ),
            SettingsTile(
              icon: Symbols.payments_rounded,
              title: screenByCode('I13').title,
              subtitle: paypalMe == null
                  ? null
                  : paypalMe.isEmpty
                  ? 'Nessun PayPal.Me'
                  : 'paypal.me/$paypalMe',
              onTap: () => open('I13'),
            ),
            SettingsTile(
              icon: Symbols.category_rounded,
              title: categoriesTitle,
              subtitle: categoriesSubtitle,
              onTap: () => open('I6'),
            ),
            SettingsTile(
              icon: Symbols.sell_rounded,
              title: tagsTitle,
              subtitle: tagsSubtitle,
              onTap: () => open('I7'),
            ),
            SettingsTile(
              icon: Symbols.contacts_rounded,
              title: peopleTitle,
              subtitle: peopleSubtitle,
              onTap: () => open('I8'),
            ),
          ],
        ),
        if (flavor == AppFlavor.dev) ...[
          const SettingsGroupTitle('In sviluppo'),
          SettingsCard(
            children: [
              for (final feature in DevelopmentFeature.values)
                SettingsSwitchTile(
                  key: ValueKey('development-${feature.name}'),
                  icon: switch (feature) {
                    DevelopmentFeature.pets => Symbols.pets_rounded,
                  },
                  title: feature.title,
                  subtitle: feature.description,
                  value: development.contains(feature),
                  onChanged: (on) =>
                      unawaited(_chooseDevelopment(feature, on: on)),
                ),
            ],
          ),
          const SettingsNote(developmentNote),
          const SizedBox(height: AppSpacing.sectionGap),
          const ScreenIndexLink(),
        ],
      ],
    );
  }
}
