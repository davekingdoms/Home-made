import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/router/placeholder_route.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/dev/screen_index_screen.dart';
import 'package:homemade/features/household/invite_screen.dart';
import 'package:homemade/features/settings/account_screen.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/paypal_settings_screen.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Text of the button of I1 that opens invite (A9).
const inviteMemberLabel = 'Invita un membro';

/// Settings (I1–I9), opened from the avatar of the hub. I1 ends with
/// "Invita un membro", which opens A9 on top of it, and in a build of the
/// `dev` [flavor] with the link to the screen index.
RouteBase settingsRoute({String? flavor = AppFlavor.current}) =>
    placeholderRoute(
      'I1',
      path: 'settings',
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sectionGap,
        children: [
          const InviteMemberButton(),
          if (flavor == AppFlavor.dev) const ScreenIndexLink(),
        ],
      ),
      routes: [
        GoRoute(
          path: 'account',
          builder: (context, state) => const AccountScreen(),
        ),
        GoRoute(
          path: 'appearance',
          builder: (context, state) => const AppearanceScreen(),
        ),
        placeholderRoute(
          'I4',
          path: 'household',
          routes: [
            // A9 out of the startup steps, at [settingsInvitePath].
            GoRoute(
              path: 'invite',
              builder: (context, state) =>
                  const InviteScreen(fromSettings: true),
            ),
          ],
        ),
        placeholderRoute(
          'I5',
          path: 'finance',
          routes: [
            placeholderRoute('I6', path: 'categories'),
            placeholderRoute('I7', path: 'tags'),
            placeholderRoute('I8', path: 'people'),
            GoRoute(
              path: 'paypal',
              builder: (context, state) => const PaypalSettingsScreen(),
            ),
          ],
        ),
        placeholderRoute('I9', path: 'security'),
      ],
    );

/// "Invita un membro", a tonal button in the style of the placeholder:
/// it opens invite (A9) on top of I1, and the back returns there.
class InviteMemberButton extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    style: context.buttonStyles.tonal,
    onPressed: () => unawaited(context.push<void>(settingsInvitePath)),
    icon: const Icon(Symbols.person_add_rounded, size: AppSizes.iconSmall),
    label: const Text(inviteMemberLabel),
  );
}
