import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/manual_sync.dart';
import 'package:material_ui/material_ui.dart';

/// Path of H1.
const accountsPath = '/finance/accounts';

/// Path of "Rinnova" of the connection [id].
String renewPath(String id) => '$bankLinkPath?connection=$id';

/// Shows [outcome] in a snackbar of [messenger], with its button: Rinnova
/// opens H4 for the bank, Riprova syncs it again, Vedi opens H1. [router]
/// and [ref] outlive the screen that asked.
void showSyncOutcome(
  ScaffoldMessengerState messenger,
  SyncOutcome outcome, {
  required GoRouter router,
  required WidgetRef ref,
}) {
  final label = outcome.actionLabel;
  final id = outcome.connectionId;
  VoidCallback? action;
  switch (outcome.action) {
    case SyncAction.renew when id != null:
      action = () => router.go(renewPath(id));
    case SyncAction.retry when id != null:
      action = () =>
          unawaited(retryBanks(messenger, [id], router: router, ref: ref));
    case SyncAction.see:
      action = () => router.go(accountsPath);
    case _:
      action = null;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(outcome.text),
        behavior: SnackBarBehavior.floating,
        action: label != null && action != null
            ? SnackBarAction(label: label, onPressed: action)
            : null,
      ),
    );
}

/// Syncs the own active banks among [connectionIds] ("Riprova"), then
/// shows the outcome.
Future<void> retryBanks(
  ScaffoldMessengerState messenger,
  List<String> connectionIds, {
  required GoRouter router,
  required WidgetRef ref,
}) async {
  final SyncOutcome? outcome;
  try {
    outcome = await ref
        .read(manualSyncProvider.notifier)
        .syncSome(connectionIds);
  } on Object {
    return;
  }
  if (outcome != null) {
    showSyncOutcome(messenger, outcome, router: router, ref: ref);
  }
}
