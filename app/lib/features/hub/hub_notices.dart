import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/features/hub/bank_problems.dart';

/// The notices of the hub, one for each kind, the most important first
/// (`docs/spec/hub.md`).
///
/// [deviceSecure] is null before the first check of the screen lock, and
/// there is no notice of it then. [openAccounts] opens the accounts (H1);
/// [openSecuritySettings] the security settings of the system.
List<HubNoticeData> hubNotices({
  required List<BankProblem> bankProblems,
  required bool? deviceSecure,
  required void Function() openAccounts,
  required void Function() openSecuritySettings,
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
    return HubNoticeData(
      kind: kind,
      title: title,
      subtitle: bankNoticeSubtitle(group),
      onTap: openAccounts,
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
