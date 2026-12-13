import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/placeholder_screen.dart';
import 'package:homemade/features/finance/detail/transaction_detail_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_ui/material_ui.dart';

/// Transactions tab (D1) with the transaction detail (E1) and the instalment
/// plan detail (E6), both inside the tab (`docs/spec/navigazione.md`,
/// section 5): on an expanded window they open in the pane next to the
/// list, otherwise above it, without the bar.
///
/// E6 is next to D1, not under it: it is pushed on top of the list.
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
              builder: (context, state) => TransactionDetailScreen(
                key: ValueKey(state.uri.toString()),
                transactionId: state.pathParameters['transactionId']!,
                fromInbox: state.uri.queryParameters['from'] == fromInbox,
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'finance/plans/:planId',
          builder: (context, state) => _detail(context, 'E6'),
        ),
      ],
    ),
  ],
);

/// The placeholder of the detail [code] (E6): in the pane of an expanded window
/// it has no bar of its own.
Widget _detail(BuildContext context, String code) => PlaceholderScreen(
  entry: screenByCode(code),
  embedded: WindowClass.of(context) == WindowClass.expanded,
);
