import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/router/placeholder_route.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/household/invite_screen.dart';
import 'package:homemade/features/settings/account_screen.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/info_screen.dart';
import 'package:homemade/features/settings/paypal_settings_screen.dart';
import 'package:homemade/features/settings/security_screen.dart';
import 'package:homemade/features/settings/settings_screen.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Text of the button of I4 that opens invite (A9).
const inviteMemberLabel = 'Invita un membro';

/// Settings (I1), opened from the avatar of the hub, with its pages. Casa e
/// membri (I4) is still a placeholder: it ends with "Invita un membro",
/// which opens A9 on top of it.
RouteBase settingsRoute({String? flavor = AppFlavor.current}) => GoRoute(
  path: 'settings',
  builder: (context, state) => SettingsScreen(flavor: flavor),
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
      footer: const InviteMemberButton(),
      routes: [
        // A9 out of the startup steps, at [settingsInvitePath].
        GoRoute(
          path: 'invite',
          builder: (context, state) => const InviteScreen(fromSettings: true),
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
    GoRoute(
      path: 'security',
      builder: (context, state) => const SecurityScreen(),
    ),
    GoRoute(
      path: 'info',
      builder: (context, state) => InfoScreen(flavor: flavor),
    ),
  ],
);

/// "Invita un membro", a tonal button in the style of the placeholder:
/// it opens invite (A9) on top of I4, and the back returns there.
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
