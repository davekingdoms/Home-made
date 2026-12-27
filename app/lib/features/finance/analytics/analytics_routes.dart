import 'package:go_router/go_router.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/deductions_screen.dart';
import 'package:homemade/features/finance/analytics/reports_screen.dart';
import 'package:homemade/features/finance/analytics/tag_report_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Analytics tab (G1) with reports (G2).
StatefulShellBranch analyticsBranch(GlobalKey<NavigatorState> rootKey) =>
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: 'finance/analytics',
          builder: (context, state) => AnalysisScreen(uri: state.uri),
          routes: [
            GoRoute(
              path: 'reports',
              parentNavigatorKey: rootKey,
              builder: (context, state) => const ReportsScreen(),
              routes: [
                GoRoute(
                  path: 'tags/:tagId',
                  parentNavigatorKey: rootKey,
                  builder: (context, state) => TagReportScreen(
                    key: ValueKey(state.pathParameters['tagId']),
                    tagId: state.pathParameters['tagId']!,
                  ),
                ),
                GoRoute(
                  path: 'deductions',
                  parentNavigatorKey: rootKey,
                  builder: (context, state) => const DeductionsScreen(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
