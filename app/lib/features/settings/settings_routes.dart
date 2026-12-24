import 'package:go_router/go_router.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/features/household/invite_screen.dart';
import 'package:homemade/features/news/news_screen.dart';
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

/// Settings (I1), opened from the avatar of the hub, with its pages. A9
/// and Animali di casa (I4.1) open on top of Casa e membri (I4).
/// `/settings/finance` is no screen: it holds the paths of I6, I7, I8 and
/// I13, and sends back to I1.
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
      routes: [
        GoRoute(
          path: 'location',
          builder: (context, state) => const LocationSettingsScreen(),
        ),
      ],
    ),
    GoRoute(
      path: 'household',
      builder: (context, state) => const HouseholdScreen(),
      routes: [
        // A9 out of the startup steps, at [settingsInvitePath].
        GoRoute(
          path: 'invite',
          builder: (context, state) => const InviteScreen(fromSettings: true),
        ),
        GoRoute(path: 'pets', builder: (context, state) => const PetsScreen()),
      ],
    ),
    GoRoute(path: 'shares', builder: (context, state) => const SharesScreen()),
    GoRoute(
      path: 'finance',
      redirect: (context, state) =>
          state.uri.path == '/settings/finance' ? '/settings' : null,
      routes: [
        GoRoute(
          path: 'categories',
          builder: (context, state) => const CategoriesScreen(),
        ),
        GoRoute(path: 'tags', builder: (context, state) => const TagsScreen()),
        GoRoute(
          path: 'people',
          builder: (context, state) => const PeopleScreen(),
        ),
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
      path: 'notifications',
      builder: (context, state) => const NotificationsScreen(),
    ),
    GoRoute(
      path: 'info',
      builder: (context, state) => InfoScreen(flavor: flavor),
      routes: [
        GoRoute(path: 'news', builder: (context, state) => const NewsScreen()),
      ],
    ),
  ],
);
