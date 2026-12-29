import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/core/push/push_messaging.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart'
    show analysisPath;
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/features/notifications/push_registration.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/features/startup/startup_state.dart';
import 'package:material_ui/material_ui.dart';

/// The path of Movimenti; with `view=inbox`, as in the notification of the
/// new movements, on the ones to classify.
const movementsPath = '/finance/transactions';

/// The push notifications in the app (`docs/spec/notifiche.md`, section 5):
/// the permission and the address once the hub is reached and unlocked, what a
/// tap opens, and the numbers read again when one comes with the app in
/// view.
///
/// A link inside the app goes through the router, whose redirect asks for
/// the startup step still missing; the unlock (A1) covers it like every
/// other screen.
class NotificationsHost extends ConsumerStatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<NotificationsHost> createState() => _NotificationsHostState();
}

class _NotificationsHostState extends ConsumerState<NotificationsHost> {
  late final StartupGate _gate;
  late final AuthRepository _auth;
  late final PushRegistration _registration;
  late final AppLifecycleListener _lifecycle;
  final _subscriptions = <StreamSubscription<void>>[];
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    _gate = ref.read(startupGateProvider)..addListener(_onGate);
    _auth = ref.read(authRepositoryProvider);
    _auth.hasSession.addListener(_onSession);
    _registration = ref.read(pushRegistrationProvider.notifier);
    _lifecycle = AppLifecycleListener(
      onShow: () {
        if (_entered) {
          _enter();
        } else {
          unawaited(_registration.retryLeave());
        }
      },
    );
    unawaited(_listen());
    // Not the features of the start, always none until they are read:
    // taking a channel away also clears its notifications.
    ref.listenManual(
      developmentFeaturesProvider,
      (_, features) => _setChannels(features),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _onGate());
  }

  @override
  void dispose() {
    _gate.removeListener(_onGate);
    _auth.hasSession.removeListener(_onSession);
    _lifecycle.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  Future<void> _listen() async {
    final push = ref.read(pushMessagingProvider);
    if (!await push.start() || !mounted) return;
    _subscriptions
      ..add(push.openedLinks.listen(_open))
      ..add(push.received.listen((_) => _refresh()));
    final link = await push.initialLink();
    if (link != null) _open(link);
  }

  /// The channels of Android of the groups of what is still being built:
  /// there only with their feature on.
  void _setChannels(Set<DevelopmentFeature> features) {
    final settings = ref.read(systemSettingsProvider);
    for (final group in NotificationGroup.values) {
      if (group.feature == null) continue;
      unawaited(
        settings.setNotificationChannel(
          group.name,
          group.title,
          on: features.contains(group.feature),
        ),
      );
    }
  }

  void _onGate() {
    if (!mounted || _entered) return;
    final state = _gate.value;
    if (state.step != StartupStep.hub || state.locked) return;
    _entered = true;
    _enter();
  }

  void _enter() {
    final userId = _auth.currentUser?.id;
    if (userId != null) unawaited(_registration.enter(userId));
  }

  void _onSession() {
    if (_auth.hasSession.value) return;
    _entered = false;
    unawaited(_registration.leave());
  }

  void _open(String link) {
    if (!mounted) return;
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    if (uri.scheme == 'https') {
      unawaited(ref.read(linkOpenerProvider)(uri));
      return;
    }
    if (uri.hasScheme || !uri.path.startsWith('/')) return;
    final inbox =
        uri.path == movementsPath && uri.queryParameters['view'] == 'inbox';
    if (inbox) {
      ref
          .read(transactionsViewControllerProvider.notifier)
          .show(TransactionsView.inbox);
    }
    // What it opens may be newer than the cache of the device.
    _refresh();
    final router = ref.read(appRouterProvider);
    // A sheet or a dialog without a route would stay above what it opens.
    router.routerDelegate.navigatorKey.currentState?.popUntil(
      (route) => route is! PopupRoute || route.settings is Page,
    );
    // The month or the view of the Analysis stay in the address.
    router.go(uri.path == analysisPath ? link : uri.path);
  }

  /// What the notification tells is already on the server.
  void _refresh() {
    if (!mounted || !_entered) return;
    unawaited(ref.read(hubControllerProvider.notifier).refresh());
    unawaited(ref.read(financeControllerProvider.notifier).refresh());
    unawaited(ref.read(newAppReleaseProvider.notifier).refresh());
    // The pages of the animals, when one is open.
    ref.invalidate(petCareProvider);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
