import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/design/stored_photo.dart';
import 'package:homemade/features/auth/unlock_shield.dart';
import 'package:homemade/features/finance/detail/refused_notices.dart';
import 'package:homemade/features/finance/manual_entry/movement_shortcuts.dart';
import 'package:homemade/features/notifications/notifications_host.dart';
import 'package:homemade/features/profile_photo/profile_photo_repository.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

class HomemadeApp extends ConsumerWidget {
  const new({super.key});

  /// The app is in Italian only.
  static const locale = Locale('it');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceControllerProvider);
    return MaterialApp.router(
      // On Android the title names the app in the app switcher.
      title: AppFlavor.appName(),
      theme: buildAppTheme(appearance.palette, Brightness.light),
      darkTheme: buildAppTheme(appearance.palette, Brightness.dark),
      themeMode: appearance.themeMode,
      locale: locale,
      supportedLocales: const [locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(appRouterProvider),
      scaffoldMessengerKey: ref.watch(appMessengerProvider),
      // The unlock (A1) covers the router, without being one of its screens.
      builder: (context, child) => AppTextScale.clamp(
        child: UnlockShield(
          child: NotificationsHost(
            child: StoredPhotos(
              load: ref.watch(profilePhotoRepositoryProvider).download,
              child: MovementShortcutsHost(
                child: RefusedNotices(child: child!),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
