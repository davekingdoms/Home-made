import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:material_ui/material_ui.dart';

/// New movement (F2), full screen above the Finance section: `kind` is
/// `expense`, `income` or `transfer`; `?edit=<id>` changes a new movement
/// still in the queue.
RouteBase manualEntryRoute(GlobalKey<NavigatorState> rootKey) => GoRoute(
  path: 'finance/new/:kind',
  parentNavigatorKey: rootKey,
  builder: (context, state) => NewMovementScreen(
    key: ValueKey(state.uri.toString()),
    kind: MovementKind.of(state.pathParameters['kind']),
    editId: state.uri.queryParameters['edit'],
  ),
);

/// The "+" of Finance (`docs/spec/inserimento.md`, F1): F2 on Spesa; before
/// the start of the household a snackbar, and F2 does not open.
void openNewMovement(BuildContext context, WidgetRef ref) {
  final snapshot = ref.read(financeControllerProvider).snapshot;
  final today = dateOnly(ref.read(wallClockProvider)());
  if (snapshot != null) {
    final start = DateTime.parse(snapshot.householdStartDate);
    if (today.isBefore(start)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(notStartedSnack(dayMonth(start))),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }
  }
  unawaited(context.push(newMovementPath(MovementKind.expense)));
}
