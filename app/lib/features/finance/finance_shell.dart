import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/covered_back.dart';
import 'package:homemade/design/fade_through_stack.dart';
import 'package:homemade/design/section_rail.dart';
import 'package:homemade/features/finance/accounts/accounts_routes.dart';
import 'package:homemade/features/finance/analytics/analysis_screen.dart';
import 'package:homemade/features/finance/analytics/analytics_routes.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/manual_entry/manual_entry_routes.dart';
import 'package:homemade/features/finance/summary/summary_routes.dart';
import 'package:homemade/features/finance/transactions/transactions_routes.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/window_class.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The Finance section: four tabs, each with its own navigation stack, that
/// "fade through" one another.
RouteBase financeRoute(GlobalKey<NavigatorState> rootKey) => StatefulShellRoute(
  parentNavigatorKey: rootKey,
  // The details inside the tabs (E1, E6) leave the back to the sheets
  // above the shell (CoveredBackGuard).
  builder: (context, state, navigationShell) =>
      CoveredShellScope(child: FinanceShell(navigationShell: navigationShell)),
  navigatorContainerBuilder: (context, navigationShell, children) =>
      FadeThroughStack(
        currentIndex: navigationShell.currentIndex,
        children: children,
      ),
  branches: [
    summaryBranch(rootKey),
    transactionsBranch(),
    analyticsBranch(rootKey),
    accountsBranch(rootKey),
  ],
);

/// A tab of the Finance section.
typedef _Tab = ({IconData icon, String label});

/// The four tabs, in the order of the bars: the bottom bar and the side bar
/// both build their destinations from here.
const List<_Tab> _tabs = [
  (icon: Symbols.dashboard_rounded, label: 'Riepilogo'),
  (icon: Symbols.receipt_long_rounded, label: 'Movimenti'),
  (icon: Symbols.insights_rounded, label: 'Analisi'),
  (icon: Symbols.account_balance_rounded, label: 'Conti'),
];

/// Index of Movimenti among the tabs.
const _transactionsTab = 1;

/// Index of Analisi, whose bar has "Report".
const _analysisTab = 2;

/// The icon of [tab], filled when [selected], with the badge of Movimenti
/// on both bars: the number to classify, hidden at 0, "99+" from 100
/// (`docs/spec/movimenti.md`, D1.10).
Widget _tabIcon(_Tab tab, {required bool selected, required int unclassified}) {
  final icon = selected ? Icon(tab.icon, fill: 1) : Icon(tab.icon);
  if (tab != _tabs[_transactionsTab] || unclassified == 0) return icon;
  return Badge(label: Text(countLabel(unclassified)), child: icon);
}

/// What the screen reader says for Movimenti: "Movimenti, 8 da
/// classificare".
String _tabLabel(_Tab tab, int unclassified) =>
    tab == _tabs[_transactionsTab] && unclassified > 0
    ? '${tab.label}, $unclassified da classificare'
    : tab.label;

/// Top bar with "‹ Finanze", navigation bar and "+" button around the
/// Finance tabs. The bar is at the bottom on a compact window and at the
/// side from the medium class (`docs/spec/navigazione.md`, section 5). On
/// an expanded window the top bar is next to the side bar, which goes up to
/// the top of the window on every tab.
///
/// The details of Movimenti (E1, E6) are inside its tab: below the expanded
/// class they cover the whole screen, so the bars and the "+" button hide.
class FinanceShell extends ConsumerWidget {
  const new({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  /// Tabs with the "+" button: Summary and Transactions.
  static const _tabsWithAddButton = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = navigationShell.currentIndex;
    final windowClass = WindowClass.of(context);
    final finance = ref.watch(financeControllerProvider);
    final views = ref.watch(transactionsViewControllerProvider);
    final unclassified = finance.unclassified ?? 0;
    final detail =
        windowClass != WindowClass.expanded &&
        index == _transactionsTab &&
        isTransactionsDetail(shownPath(context));
    final sideBar = windowClass.hasSideBar && !detail;
    // The search and the selection of Transactions (D1.8, D1.9).
    final onList = index == _transactionsTab && !detail;
    final selecting = onList && views.selecting;
    // On an expanded window the side bar starts at the top of the window, in
    // the same place on every tab, and the top bar is next to it; in the
    // double pane of Movimenti the list has "‹ Finanze" at its top.
    final fullSideBar = windowClass == WindowClass.expanded;
    final ownBar = fullSideBar && index == _transactionsTab;
    final addButton = !detail && !selecting && index < _tabsWithAddButton
        ? FloatingActionButton(
            tooltip: 'Aggiungi',
            onPressed: () => openNewMovement(context, ref),
            child: const Icon(Symbols.add_rounded),
          )
        : null;

    void select(int selected) => navigationShell.goBranch(
      selected,
      // Tapping the current tab goes back to its first screen.
      initialLocation: selected == index,
    );

    final transactions = ref.read(transactionsViewControllerProvider.notifier);
    final sectionBar = AppBar(
      automaticallyImplyLeading: false,
      titleSpacing: 4,
      title: const Align(
        alignment: AlignmentDirectional.centerStart,
        child: FinanceBackButton(),
      ),
      actions: [
        if (index == _analysisTab)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.xxs),
            child: TextButton(
              onPressed: () => context.go(reportsPath),
              child: const Text('Report'),
            ),
          ),
      ],
    );
    return PopScope(
      // Back ends the selection or the search of Transactions, then goes
      // from the other tabs to the first one, and from there to the hub.
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (onList && views.selecting) {
          if (!views.classifying) transactions.endSelection();
        } else if (onList && views.searching) {
          transactions.closeSearch();
        } else {
          navigationShell.goBranch(0);
        }
      },
      // Without a bar under the status bar nobody else sets its icons.
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (Theme.of(context).brightness == Brightness.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(statusBarColor: Colors.transparent),
        child: Scaffold(
          appBar: detail || fullSideBar
              ? null
              : index == _transactionsTab
              ? const TransactionsBar(inShell: true)
              : sectionBar,
          // The tabs stay in the same place of the tree, with or without the
          // side bar next to them: when the window changes class their
          // navigators and stacks are kept.
          body: SafeArea(
            // Without the top bar the side bar goes up to the status bar; a
            // detail has a bar of its own.
            top: fullSideBar,
            bottom: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sideBar)
                  SectionRail(
                    selectedIndex: index,
                    onDestinationSelected: select,
                    action: addButton,
                    destinations: [
                      for (final tab in _tabs)
                        NavigationRailDestination(
                          icon: _tabIcon(
                            tab,
                            selected: false,
                            unclassified: unclassified,
                          ),
                          selectedIcon: _tabIcon(
                            tab,
                            selected: true,
                            unclassified: unclassified,
                          ),
                          label: Semantics(
                            label: _tabLabel(tab, unclassified),
                            excludeSemantics: true,
                            child: Text(tab.label),
                          ),
                        ),
                    ],
                  ),
                Expanded(
                  child: Column(
                    children: [
                      if (fullSideBar && !ownBar)
                        SizedBox(
                          height: AppSizes.topBarHeight,
                          child: sectionBar,
                        ),
                      Expanded(child: navigationShell),
                    ],
                  ),
                ),
              ],
            ),
          ),
          floatingActionButton: sideBar ? null : addButton,
          bottomNavigationBar: selecting && !ownBar
              ? const TransactionsSelectionBottom()
              : sideBar || detail
              ? null
              : NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: select,
                  destinations: [
                    for (final tab in _tabs)
                      NavigationDestination(
                        icon: _tabIcon(
                          tab,
                          selected: false,
                          unclassified: unclassified,
                        ),
                        selectedIcon: _tabIcon(
                          tab,
                          selected: true,
                          unclassified: unclassified,
                        ),
                        label: tab.label,
                        tooltip: _tabLabel(tab, unclassified),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
