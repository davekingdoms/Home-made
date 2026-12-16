import 'package:go_router/go_router.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/bank_link_screen.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart';
import 'package:homemade/features/finance/accounts/manual_account_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Accounts tab (H1) with bank linking (H4), the Enable Banking application
/// (H6), manual account (H5) and the account detail (H2).
StatefulShellBranch accountsBranch(GlobalKey<NavigatorState> rootKey) =>
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: 'finance/accounts',
          builder: (context, state) => const AccountsScreen(),
          routes: [
            // Fixed paths before the parameter, or ":accountId" takes them.
            GoRoute(
              path: 'link',
              parentNavigatorKey: rootKey,
              builder: (context, state) => BankLinkScreen(
                renewConnectionId: state.uri.queryParameters['connection'],
              ),
            ),
            GoRoute(
              path: 'credentials',
              parentNavigatorKey: rootKey,
              builder: (context, state) => const CredentialsScreen(),
            ),
            GoRoute(
              path: 'new',
              parentNavigatorKey: rootKey,
              builder: (context, state) => const ManualAccountScreen(),
            ),
            GoRoute(
              path: ':accountId',
              parentNavigatorKey: rootKey,
              builder: (context, state) => AccountDetailScreen(
                accountId: state.pathParameters['accountId']!,
              ),
            ),
          ],
        ),
      ],
    );
