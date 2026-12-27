import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/sheet_page.dart';
import 'package:homemade/features/finance/savings/piggy_bank_form.dart';
import 'package:homemade/features/finance/savings/piggy_bank_screen.dart';
import 'package:homemade/features/finance/savings/piggy_banks_screen.dart';
import 'package:homemade/features/finance/summary/balances_screen.dart';
import 'package:homemade/features/finance/summary/initial_balance_sheet.dart';
import 'package:homemade/features/finance/summary/payment_sheet.dart';
import 'package:homemade/features/finance/summary/person_screen.dart';
import 'package:homemade/features/finance/summary/summary_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Summary tab (C1) with balances (C2, C3), piggy banks (C4), the payment
/// (C5) and the opening balance among the members (C6).
StatefulShellBranch summaryBranch(GlobalKey<NavigatorState> rootKey) =>
    StatefulShellBranch(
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
            GoRoute(
              path: 'savings',
              parentNavigatorKey: rootKey,
              builder: (context, state) => const PiggyBanksScreen(),
              routes: [
                // Before the parameter, or ":piggyBankId" takes it.
                GoRoute(
                  path: 'new',
                  parentNavigatorKey: rootKey,
                  builder: (context, state) => const PiggyBankFormScreen(),
                ),
                GoRoute(
                  path: ':piggyBankId',
                  parentNavigatorKey: rootKey,
                  builder: (context, state) => PiggyBankScreen(
                    key: ValueKey(state.pathParameters['piggyBankId']),
                    bankId: state.pathParameters['piggyBankId']!,
                  ),
                ),
              ],
            ),
            // Sheets with a route, to come back after PayPal.Me and from the
            // links (`docs/spec/navigazione.md`).
            GoRoute(
              path: 'pay/:memberId',
              parentNavigatorKey: rootKey,
              pageBuilder: (context, state) => SheetPage<void>(
                key: state.pageKey,
                child: PaymentSheet(
                  memberId: state.pathParameters['memberId']!,
                  received: state.uri.queryParameters['mode'] == 'received',
                  settlementId: state.uri.queryParameters['settlement'],
                ),
              ),
            ),
            GoRoute(
              path: 'initial-balance',
              parentNavigatorKey: rootKey,
              pageBuilder: (context, state) => SheetPage<void>(
                key: state.pageKey,
                child: const InitialBalanceSheet(),
              ),
            ),
          ],
        ),
      ],
    );
