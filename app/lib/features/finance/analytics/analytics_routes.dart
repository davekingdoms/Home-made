import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/placeholder_route.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Analytics tab (G1) with reports (G2).
StatefulShellBranch analyticsBranch(GlobalKey<NavigatorState> rootKey) =>
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: 'finance/analytics',
          builder: (context, state) => const AnalysisScreen(),
          routes: [
            placeholderRoute(
              'G2',
              path: 'reports',
              parentNavigatorKey: rootKey,
            ),
          ],
        ),
      ],
    );
