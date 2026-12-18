import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/placeholder_route.dart';
import 'package:homemade/features/finance/summary/balances_screen.dart';
import 'package:homemade/features/finance/summary/person_screen.dart';
import 'package:homemade/features/finance/summary/summary_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Summary tab (C1) with balances (C2, C3), savings (C4), the payment (C5)
/// and the opening balance among the members (C6).
StatefulShellBranch summaryBranch(
  GlobalKey<NavigatorState> rootKey,
) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: 'finance/summary',
      builder: (context, state) => const SummaryScreen(),
      routes: [
        GoRoute(
          path: 'balances',
          parentNavigatorKey: rootKey,
          builder: (context, state) => const BalancesScreen(),
          routes: [
            GoRoute(
              path: 'people/:personId',
              parentNavigatorKey: rootKey,
              builder: (context, state) => PersonScreen(
                key: ValueKey(state.pathParameters['personId']),
                personId: state.pathParameters['personId']!,
              ),
            ),
          ],
        ),
        placeholderRoute('C4', path: 'savings', parentNavigatorKey: rootKey),
        // Sheets of iteration 6.3, placeholders until then.
        placeholderRoute(
          'C5',
          path: 'pay/:memberId',
          parentNavigatorKey: rootKey,
        ),
        placeholderRoute(
          'C6',
          path: 'initial-balance',
          parentNavigatorKey: rootKey,
        ),
      ],
    ),
  ],
);
