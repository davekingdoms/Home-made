import 'package:go_router/go_router.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/router/placeholder_route.dart';
import 'package:homemade/features/dev/screen_index_screen.dart';
import 'package:homemade/features/settings/account_screen.dart';
import 'package:homemade/features/settings/appearance_screen.dart';
import 'package:homemade/features/settings/hub_settings_screen.dart';

/// Settings (I1–I10), opened from the avatar of the hub. In a build of the
/// `dev` [flavor] I1 ends with the link to the screen index.
RouteBase settingsRoute({String? flavor = AppFlavor.current}) =>
    placeholderRoute(
      'I1',
      path: 'settings',
      footer: flavor == AppFlavor.dev ? const ScreenIndexLink() : null,
      routes: [
        GoRoute(
          path: 'account',
          builder: (context, state) => const AccountScreen(),
        ),
        GoRoute(
          path: 'appearance',
          builder: (context, state) => const AppearanceScreen(),
        ),
        placeholderRoute('I4', path: 'household'),
        placeholderRoute(
          'I5',
          path: 'finance',
          routes: [
            placeholderRoute('I6', path: 'categories'),
            placeholderRoute('I7', path: 'tags'),
            placeholderRoute('I8', path: 'people'),
          ],
        ),
        placeholderRoute('I9', path: 'security'),
        GoRoute(
          path: 'hub',
          builder: (context, state) => const HubSettingsScreen(),
        ),
      ],
    );
