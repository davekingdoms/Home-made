import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/hub/hub_notices.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the notices of the hub (B2, `docs/spec/hub.md`), a sheet without a
/// route.
Future<void> showHubNoticesSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const HubNoticesSheet(),
    );

/// All the notices of the hub. It follows the hub: a notice solved while it
/// is open goes, and without any the sheet closes. A tap closes it, then
/// opens the screen of the problem.
class HubNoticesSheet extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HubNoticesSheet> createState() => _HubNoticesSheetState();
}

class _HubNoticesSheetState extends ConsumerState<HubNoticesSheet> {
  /// What shows; the last ones stay while the sheet closes.
  List<HubNoticeData> _notices = const [];

  void _close() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  void _openAccounts() {
    final router = GoRouter.of(context);
    _close();
    router.go(screenByCode('H1').location!);
  }

  void _renew(String connectionId) {
    final router = GoRouter.of(context);
    _close();
    router.go(renewPath(connectionId));
  }

  void _retry(List<String> connectionIds) {
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final hub = ref.read(hubControllerProvider.notifier);
    _close();
    unawaited(
      retryBanks(
        messenger,
        connectionIds,
        router: router,
        ref: ref,
      ).then((_) => hub.refresh()),
    );
  }

  void _openSecuritySettings() {
    final settings = ref.read(systemSettingsProvider);
    _close();
    unawaited(settings.openSecuritySettings());
  }

  void _openRelease(Uri url) {
    final open = ref.read(linkOpenerProvider);
    _close();
    unawaited(open(url));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(hubControllerProvider);
    final notices = hubNotices(
      bankProblems: state.data?.bankProblems ?? const [],
      deviceSecure: state.deviceSecure,
      openAccounts: _openAccounts,
      openSecuritySettings: _openSecuritySettings,
      retryBanks: _retry,
      renewBank: _renew,
      release: ref.watch(newAppReleaseProvider),
      openRelease: _openRelease,
      dismissRelease: () =>
          unawaited(ref.read(newAppReleaseProvider.notifier).dismiss()),
    );
    if (notices.isNotEmpty) {
      _notices = notices;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close();
      });
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        0,
        AppSpacing.screenMargin,
        AppSpacing.xxl,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xxs).copyWith(top: 0),
              child: Semantics(
                header: true,
                child: Text(
                  'Avvisi',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            for (final notice in _notices)
              HubNotice(key: ValueKey(notice.kind), notice, expanded: true),
          ],
        ),
      ),
    );
  }
}
