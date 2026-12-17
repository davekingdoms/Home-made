import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/app_router.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'refused_notices.g.dart';

/// The messenger of the whole app: the snackbars that do not belong to one
/// screen.
@Riverpod(keepAlive: true)
GlobalKey<ScaffoldMessengerState> appMessenger(Ref ref) =>
    GlobalKey<ScaffoldMessengerState>();

/// Tells when Supabase refuses changes that were waiting (`docs/spec/
/// dettaglio.md`, section 1): "1 modifica non salvata · Vedi" opens its
/// detail, "N modifiche non salvate · Vedi" the list. Not when the detail
/// of the only line refused is open: its banner says it.
class RefusedNotices extends ConsumerStatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<RefusedNotices> createState() => _RefusedNoticesState();
}

class _RefusedNoticesState extends ConsumerState<RefusedNotices> {
  StreamSubscription<QueueEvent>? _events;

  @override
  void initState() {
    super.initState();
    _events = ref
        .read(financeControllerProvider.notifier)
        .events
        .listen(_onEvent);
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    super.dispose();
  }

  void _onEvent(QueueEvent event) {
    if (event is MovementsRejected) return _onMovements(event);
    if (event is! LinesRejected) return;
    final finance = ref.read(financeControllerProvider);
    final snapshot = finance.snapshot;
    final router = ref.read(appRouterProvider);
    final transactions = <String>{
      if (snapshot != null)
        for (final line in snapshot.lines)
          if (event.lineIds.contains(line.id)) line.transactionId,
    };
    final count = event.lineIds.length;
    final shown = router.routerDelegate.currentConfiguration.uri.path;
    if (count == 1 &&
        transactions.length == 1 &&
        shown == '$transactionsPath/${transactions.single}') {
      return;
    }
    ref
        .read(appMessengerProvider)
        .currentState
        ?.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            // With "Annulla" too it goes after its time: it holds an operation.
            persist: false,
            content: Text(
              count == 1
                  ? '1 modifica non salvata'
                  : '$count modifiche non salvate',
            ),
            action: SnackBarAction(
              label: 'Vedi',
              onPressed: () {
                if (transactions.length == 1) {
                  router.go(detailPath(transactions.single));
                } else {
                  ref
                      .read(transactionsViewControllerProvider.notifier)
                      .show(TransactionsView.all);
                  router.go(transactionsPath);
                }
              },
            ),
          ),
        );
  }

  /// "1 movimento non inviato · Vedi" (`docs/spec/inserimento.md`), not
  /// when the detail of the only one is open: it says why.
  void _onMovements(MovementsRejected event) {
    final router = ref.read(appRouterProvider);
    final count = event.ids.length;
    final shown = router.routerDelegate.currentConfiguration.uri.path;
    if (count == 1 && shown == '$transactionsPath/${event.ids.single}') {
      return;
    }
    ref
        .read(appMessengerProvider)
        .currentState
        ?.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            persist: false,
            content: Text(
              count == 1
                  ? '1 movimento non inviato'
                  : '$count movimenti non inviati',
            ),
            action: SnackBarAction(
              label: 'Vedi',
              onPressed: () {
                if (count == 1) {
                  router.go(detailPath(event.ids.single));
                } else {
                  ref
                      .read(transactionsViewControllerProvider.notifier)
                      .show(TransactionsView.all);
                  router.go(transactionsPath);
                }
              },
            ),
          ),
        );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
