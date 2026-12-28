import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/design/hub_header.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/finance/accounts/sync_snack.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/finance_section.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/hub/hub_dog.dart';
import 'package:homemade/features/hub/hub_notices.dart';
import 'package:homemade/features/hub/hub_notices_sheet.dart';
import 'package:homemade/features/hub/hub_view.dart';
import 'package:homemade/features/hub/pets_section.dart';
import 'package:homemade/features/hub/sky/hub_sky.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/features/pets/pet_care_repository.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/features/startup/startup_state.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Snackbar of the hub after an invite link opened by an account already
/// in a household (`docs/spec/accesso.md`, section 1).
const alreadyInHouseholdMessage =
    'Fai già parte di una casa: un account può stare in una sola casa.';

/// Hub (B1, `docs/spec/hub.md`): the entry screen, with the date, the house,
/// the notices and the sections. It tells the notices of the startup once,
/// in a snackbar.
class HubScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HubScreen> createState() => _HubScreenState();
}

class _HubScreenState extends ConsumerState<HubScreen> {
  late DateTime _today = _now();
  late final AppLifecycleListener _lifecycle;
  Timer? _midnight;

  /// Whether no other screen covers the hub; null before the first build.
  bool? _onTop;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onShow: () {
        _updateToday();
        ref.invalidate(petSummaryProvider);
        unawaited(ref.read(newAppReleaseProvider.notifier).refresh());
        unawaited(ref.read(hubSkyProvider.notifier).refresh());
      },
    );
    _waitForMidnight();
    _refreshAfterFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The hub stays mounted under the other screens.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (onTop && _onTop == false) _refreshAfterFrame();
    _onTop = onTop;
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _refreshAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(hubControllerProvider.notifier).refresh());
        // The cache of the finances is updated when the hub opens too.
        unawaited(ref.read(financeControllerProvider.notifier).refresh());
        unawaited(ref.read(newAppReleaseProvider.notifier).refresh());
        // The sky is checked only when the hub comes into view.
        unawaited(ref.read(hubSkyProvider.notifier).refresh());
        // What is still being built: another member may have turned it on.
        unawaited(ref.read(developmentFeaturesProvider.notifier).refresh());
        // The dog too: someone else in the household may have changed it.
        ref
          ..invalidate(petsProvider)
          ..invalidate(petSummaryProvider);
      }
    });
  }

  DateTime _now() => dateOnly(ref.read(wallClockProvider)());

  void _updateToday() {
    final today = _now();
    if (!isSameDay(today, _today)) {
      setState(() => _today = today);
      // What is to do depends on the day.
      ref.invalidate(petSummaryProvider);
    }
    _waitForMidnight();
  }

  /// One timer until the local midnight: the date changes then.
  void _waitForMidnight() {
    _midnight?.cancel();
    final now = ref.read(wallClockProvider)();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(midnight.difference(now), _updateToday);
  }

  void _open(String code) {
    // The cookie opens Movimenti on the view to classify.
    if (code == 'D1') {
      ref
          .read(transactionsViewControllerProvider.notifier)
          .show(TransactionsView.inbox);
    }
    context.go(screenByCode(code).location!);
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(hubControllerProvider);
    // The number to classify is the one of the cache, the same as the badge
    // of Movimenti, once the cache has one.
    final count = ref.watch(
      financeControllerProvider.select((finance) => finance.unclassified),
    );
    final readData = read.data;
    final state = count == null || readData == null
        ? read
        : HubState(
            freshness: read.freshness,
            data: readData.withUnclassified(count),
            readAt: read.readAt,
            deviceSecure: read.deviceSecure,
          );
    final data = state.data;
    final pets = ref.watch(hubHasPetsProvider)
        ? ref.watch(petSummaryProvider)
        : null;
    void openPets() => _open('M1');
    return _StartupNotices(
      child: Scaffold(
        body: HubView(
          header: HubHeader(
            date: formatHubDate(_today),
            householdName: data?.householdName ?? '',
            name:
                data?.displayName ??
                ref.watch(startupGateProvider).displayName ??
                '',
            photoUrl: data?.avatarUrl,
            status: hubStatusText(state),
            onOpenSettings: () => _open('I1'),
          ),
          sections: availableHubSections(
            state,
            today: _today,
            colors: context.appColors,
            open: _open,
            pets: pets == null
                ? null
                : petsHubSection(pets, today: _today, open: openPets),
          ),
          notices: hubNotices(
            bankProblems: state.data?.bankProblems ?? const [],
            deviceSecure: state.deviceSecure,
            openAccounts: () => _open('H1'),
            openSecuritySettings: () => unawaited(
              ref.read(systemSettingsProvider).openSecuritySettings(),
            ),
            retryBanks: (ids) => unawaited(
              retryBanks(
                ScaffoldMessenger.of(context),
                ids,
                router: GoRouter.of(context),
                ref: ref,
              ).then((_) => ref.read(hubControllerProvider.notifier).refresh()),
            ),
            renewBank: (id) => context.go(renewPath(id)),
            release: ref.watch(newAppReleaseProvider),
            openRelease: (url) => unawaited(ref.read(linkOpenerProvider)(url)),
            dismissRelease: () =>
                unawaited(ref.read(newAppReleaseProvider.notifier).dismiss()),
          ),
          onShowNotices: () => unawaited(showHubNoticesSheet(context)),
          houseLabels: ref.watch(hubLabelsProvider),
          skyTime: ref.watch(hubSkyProvider),
          skyWeather: ref.watch(hubWeatherProvider),
          dog: ref.watch(hubDogProvider),
          unclassified: data == null || data.beforeStart
              ? 0
              : data.unclassified,
          onOpenFinance: () => _open('C1'),
          petsToDo: pets?.value?.toDo ?? 0,
          onOpenPets: pets == null ? null : openPets,
        ),
      ),
    );
  }
}

/// Shows the notices of the startup gate in a snackbar, once each: now and
/// whenever one comes while the hub is open.
class _StartupNotices extends ConsumerStatefulWidget {
  const new({required this.child});

  final Widget child;

  @override
  ConsumerState<_StartupNotices> createState() => _StartupNoticesState();
}

class _StartupNoticesState extends ConsumerState<_StartupNotices> {
  late final StartupGate _gate = ref.read(startupGateProvider);

  @override
  void initState() {
    super.initState();
    _gate.notice.addListener(_show);
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    _gate.notice.removeListener(_show);
    super.dispose();
  }

  void _show() {
    final notice = _gate.notice.value;
    if (notice == null || !mounted) return;
    _gate.clearNotice();
    final message = switch (notice) {
      StartupNotice.alreadyInHousehold => alreadyInHouseholdMessage,
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
