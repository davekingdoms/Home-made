import 'package:flutter/foundation.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:homemade/features/notifications/app_release.dart';

/// The notices of the hub, one for each kind, the most important first
/// (`docs/spec/hub.md`).
///
/// [deviceSecure] is null before the first check of the screen lock, and
/// there is no notice of it then. [openAccounts] opens the accounts (H1);
/// [openSecuritySettings] the security settings of the system. With
/// [retryBanks] the notice of a failed sync has the pill "Riprova", which
/// syncs the banks of the group; with [renewBank] the notices of the
/// consent have "Rinnova", which opens H4 for one bank, H1 for more
/// (`docs/spec/conti.md`, "Consenso in scadenza e rinnovo"). A newer
/// version of the app comes last: a tap opens where to install it and "×"
/// hides it.
List<HubNoticeData> hubNotices({
  required List<BankProblem> bankProblems,
  required bool? deviceSecure,
  required void Function() openAccounts,
  required void Function() openSecuritySettings,
  void Function(List<String> connectionIds)? retryBanks,
  void Function(String connectionId)? renewBank,
  AppRelease? release,
  void Function(Uri url)? openRelease,
  void Function()? dismissRelease,
}) {
  HubNoticeData? bank(
    HubNoticeKind kind,
    BankProblemKind problem,
    String title,
  ) {
    final group = [
      for (final one in bankProblems)
        if (one.kind == problem) one,
    ];
    if (group.isEmpty) return null;
    final ids = [for (final one in group) ?one.connectionId];
    final complete = ids.length == group.length;
    final pill = switch (problem) {
      BankProblemKind.syncFailed when retryBanks != null && complete => (
        'Riprova',
        () => retryBanks(ids),
      ),
      BankProblemKind.consentExpired ||
      BankProblemKind.consentExpiring when renewBank != null && complete => (
        'Rinnova',
        ids.toSet().length == 1 ? () => renewBank(ids.first) : openAccounts,
      ),
      _ => (null as (String, VoidCallback)?),
    };
    return HubNoticeData(
      kind: kind,
      title: title,
      subtitle: bankNoticeSubtitle(group),
      onTap: openAccounts,
      actionLabel: pill?.$1,
      onAction: pill?.$2,
    );
  }

  return [
    ?bank(
      HubNoticeKind.syncFailed,
      BankProblemKind.syncFailed,
      'Sincronizzazione non riuscita',
    ),
    ?bank(
      HubNoticeKind.consentExpired,
      BankProblemKind.consentExpired,
      'Consenso scaduto',
    ),
    if (deviceSecure == false)
      HubNoticeData(
        kind: HubNoticeKind.screenLock,
        title: 'Proteggi Home-made',
        subtitle: 'Attiva il blocco schermo del dispositivo.',
        onTap: openSecuritySettings,
        actionLabel: 'Attiva',
        onAction: openSecuritySettings,
      ),
    ?bank(
      HubNoticeKind.consentExpiring,
      BankProblemKind.consentExpiring,
      'Consenso in scadenza',
    ),
    if (release != null)
      HubNoticeData(
        kind: HubNoticeKind.appRelease,
        title: 'Nuova versione disponibile',
        subtitle: release.url == null
            ? 'Home-made ${release.name}'
            : 'Tocca per installare la ${release.name}.',
        onTap: switch (release.url) {
          final url? when openRelease != null => () => openRelease(url),
          _ => null,
        },
        onDismiss: dismissRelease,
      ),
  ];
}

/// Subtitle of the notice of [group], problems of the same kind: the name of
/// the bank, and when its first consent ends, or how many banks they are.
String bankNoticeSubtitle(List<BankProblem> group) {
  final banks = {for (final problem in group) problem.bankName};
  if (banks.length > 1) return 'Finanze · ${banks.length} banche';
  final days = [for (final problem in group) ?problem.daysLeft]..sort();
  final when = switch (days.firstOrNull) {
    null => '',
    <= 0 => ' oggi',
    1 => ' domani',
    final days => ' tra $days giorni',
  };
  return 'Finanze · ${banks.single}$when';
}
