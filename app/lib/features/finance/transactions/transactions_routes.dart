import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/covered_back.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/plans/plan_detail_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Transactions tab (D1) with the transaction detail (E1) and the instalment
/// plan detail (E6), both inside the tab (`docs/spec/navigazione.md`,
/// section 5): on an expanded window they open in the pane next to the
/// list, otherwise above it, without the bar.
///
/// E6 is next to D1, not under it: it is pushed on top of the list. Both
/// leave the back to a sheet or a dialog above them (CoveredBackGuard).
StatefulShellBranch transactionsBranch() => StatefulShellBranch(
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          TransactionsLayout(uri: state.uri, child: child),
      routes: [
        GoRoute(
          path: 'finance/transactions',
          builder: (context, state) => const TransactionsPage(),
          routes: [
            GoRoute(
              path: ':transactionId',
              builder: (context, state) => CoveredBackGuard(
                child: TransactionDetailScreen(
                  key: ValueKey(state.uri.toString()),
                  transactionId: state.pathParameters['transactionId']!,
                  fromInbox: state.uri.queryParameters['from'] == fromInbox,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'finance/plans/:planId',
          builder: (context, state) => CoveredBackGuard(
            child: PlanDetailScreen(
              key: ValueKey(state.uri.toString()),
              planId: state.pathParameters['planId']!,
              fromInbox: state.uri.queryParameters['from'] == fromInbox,
            ),
          ),
        ),
      ],
    ),
  ],
);
