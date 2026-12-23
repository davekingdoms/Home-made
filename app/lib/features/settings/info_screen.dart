import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/config/app_config.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/finance/detail/kind_sheet.dart';
import 'package:homemade/features/settings/account_settings_repository.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'info_screen.g.dart';

/// The privacy notice read by the signed-in user; null when it cannot be
/// read.
@riverpod
Future<NoticeRead?> noticeRead(Ref ref) async {
  try {
    return await ref.watch(accountSettingsRepositoryProvider).readNotice();
  } on Object {
    return null;
  }
}

/// The subtitle of "Informativa privacy": "Letta il 23 nov 2031 · versione
/// p1".
String noticeReadLabel(NoticeRead notice) =>
    'Letta il ${formatShortDate(notice.readAt)} ${notice.readAt.year} · '
    'versione ${notice.version}';

/// The note under the rows of I12.
const licensesNote =
    'Licenze: SIL Open Font License (Google Sans Flex), GeoNames '
    "(CC BY 4.0), MET Norway (CC BY 4.0) e le librerie dell'app.";

/// The subtitle of "Licenze".
const licensesSubtitle = 'Carattere, nomi delle città, meteo e librerie';

/// The subtitle of "Novità".
const newsSubtitle = 'Cosa è cambiato, versione per versione';

/// Info (I12): the version of the app, its news (I12.1), the privacy notice
/// on Pages with when it was read, and the licenses (`LicenseRegistry`).
class InfoScreen extends ConsumerWidget {
  const new({this.flavor = AppFlavor.current, super.key});

  /// The flavor of the build: in `dev` the version says so.
  final String? flavor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    final notice = ref.watch(noticeReadProvider).value;
    final theme = Theme.of(context);
    return SettingsPage(
      title: screenByCode('I12').title,
      children: [
        const SizedBox(height: AppSpacing.xs),
        SettingsCard(
          children: [
            SettingsTile(
              icon: Symbols.info_rounded,
              title: 'Versione',
              subtitle: versionLabel(version, flavor: flavor),
            ),
            SettingsTile(
              icon: Symbols.new_releases_rounded,
              title: screenByCode('I12.1').title,
              subtitle: newsSubtitle,
              onTap: () => context.go(screenByCode('I12.1').location!),
            ),
            SettingsTile(
              icon: Symbols.policy_rounded,
              title: 'Informativa privacy',
              subtitle: notice == null ? null : noticeReadLabel(notice),
              trailing: Icon(
                Symbols.open_in_new_rounded,
                size: AppSizes.iconSmall,
                color: context.appColors.testoTerziario,
              ),
              onTap: () {
                final uri = ref
                    .read(appConfigProvider)
                    .pagesUri(privacyNoticePath);
                unawaited(ref.read(linkOpenerProvider)(uri));
              },
            ),
            SettingsTile(
              icon: Symbols.description_rounded,
              title: 'Licenze',
              subtitle: licensesSubtitle,
              onTap: () => showLicensePage(
                context: context,
                applicationName: AppFlavor.appName(flavor),
                applicationVersion: version,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.xs,
            0,
          ),
          child: Text(
            licensesNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.appColors.testoTerziario,
            ),
          ),
        ),
      ],
    );
  }
}
