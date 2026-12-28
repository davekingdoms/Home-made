import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/push/push_messaging.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/notifications/push_registration.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The notes at the end of I11.
const notificationsNote =
    'Valgono su tutti i tuoi dispositivi. Non ricevi mai notifiche per le '
    'tue azioni. Sulla schermata di blocco Android '
    'può mostrare solo «Nuova notifica», se nelle sue impostazioni nascondi '
    'i contenuti sensibili.';
const notificationsDeviceNote =
    'Su questo dispositivo puoi silenziarle anche dalle impostazioni di '
    'Android.';

/// The subtitle of "Notifiche" in I1: "Tutte attive", "1 spenta", "2
/// spente", or that Android blocks them ([allowed] false).
String notificationsSubtitle(
  Set<NotificationGroup> off, {
  required bool? allowed,
}) {
  if (allowed == false) return 'Bloccate da Android';
  return switch (off.length) {
    0 => 'Tutte attive',
    1 => '1 spenta',
    final count => '$count spente',
  };
}

/// Notifications (I11, `docs/spec/impostazioni.md`): one switch for each
/// group, for the account; when Android blocks them, a row to allow them.
class NotificationsScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed = ref.watch(pushRegistrationProvider);
    final store = ref.watch(preferencesStoreProvider);
    final groups = NotificationGroup.shown(
      ref.watch(developmentFeaturesProvider),
    );
    return SettingsPage(
      title: screenByCode('I11').title,
      children: [
        const SizedBox(height: AppSpacing.sm),
        if (allowed == false) ...[
          SettingsCard(
            children: [
              SettingsTile(
                icon: Symbols.notifications_off_rounded,
                title: 'Android blocca le notifiche',
                subtitle: 'Tocca per consentirle.',
                onTap: () => unawaited(_allow(ref)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        ListenableBuilder(
          listenable: store,
          builder: (context, _) => SettingsCard(
            children: [
              for (final group in groups)
                SettingsSwitchTile(
                  key: ValueKey('notifications-${group.name}'),
                  icon: switch (group) {
                    NotificationGroup.movements => Symbols.receipt_long_rounded,
                    NotificationGroup.shared => Symbols.group_rounded,
                    NotificationGroup.month => Symbols.calendar_month_rounded,
                    NotificationGroup.spending => Symbols.trending_up_rounded,
                    NotificationGroup.settlements => Symbols.balance_rounded,
                    NotificationGroup.banks => Symbols.account_balance_rounded,
                    NotificationGroup.household => Symbols.home_rounded,
                    NotificationGroup.categories => Symbols.category_rounded,
                    NotificationGroup.pets => Symbols.pets_rounded,
                    NotificationGroup.updates => Symbols.system_update_rounded,
                  },
                  title: group.title,
                  subtitle: group.description,
                  value: !store.value.notificationsOff.contains(group),
                  onChanged: (on) => store.chooseNotifications(group, on: on),
                ),
            ],
          ),
        ),
        const SettingsNote(notificationsNote),
        const SettingsNote(notificationsDeviceNote),
      ],
    );
  }

  /// The dialog of Android, or its settings when it does not show anymore.
  static Future<void> _allow(WidgetRef ref) async {
    final settings = ref.read(systemSettingsProvider);
    final permission = await ref.read(pushRegistrationProvider.notifier).ask();
    if (permission == PushPermission.blocked) {
      await settings.openNotificationSettings();
    }
  }
}
