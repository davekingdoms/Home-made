import 'package:flutter/foundation.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'transactions_view.g.dart';

/// What Transactions (D1) remembers while the app runs: the view shown, the
/// filters of each view and the row chosen in the double pane. It stays
/// when the window changes class (`docs/spec/movimenti.md`, Tablet).
@immutable
class TransactionsViewState {
  const new({required this.view, required this.filters, this.selectedKey});

  final TransactionsView view;
  final Map<TransactionsView, TransactionFilters> filters;

  /// The row whose detail is open in the double pane.
  final String? selectedKey;

  TransactionFilters get current => filters[view]!;

  TransactionsViewState copyWith({
    TransactionsView? view,
    Map<TransactionsView, TransactionFilters>? filters,
    String? Function()? selectedKey,
  }) => TransactionsViewState(
    view: view ?? this.view,
    filters: filters ?? this.filters,
    selectedKey: selectedKey == null ? this.selectedKey : selectedKey(),
  );
}

/// Keeps [TransactionsViewState], and where each view was scrolled to.
@Riverpod(keepAlive: true)
class TransactionsViewController extends _$TransactionsViewController {
  /// Scroll offset of each view: read when its list is built again, never a
  /// reason to rebuild.
  final _offsets = <TransactionsView, double>{};

  @override
  TransactionsViewState build() {
    final auth = ref.watch(authRepositoryProvider);
    void onSession() {
      if (!auth.hasSession.value) ref.invalidateSelf();
    }

    auth.hasSession.addListener(onSession);
    ref.onDispose(() => auth.hasSession.removeListener(onSession));
    _offsets.clear();
    final today = dateOnly(ref.read(wallClockProvider)());
    return TransactionsViewState(
      view: TransactionsView.inbox,
      filters: {
        for (final view in TransactionsView.values)
          view: TransactionFilters.initial(view, today),
      },
    );
  }

  void show(TransactionsView view) => state = state.copyWith(view: view);

  void setFilters(TransactionFilters filters) {
    _offsets.remove(state.view);
    state = state.copyWith(filters: {...state.filters, state.view: filters});
  }

  /// "Togli i filtri": every day and every account.
  void clearFilters() =>
      setFilters(const TransactionFilters(period: TransactionPeriod.all()));

  double offsetOf(TransactionsView view) => _offsets[view] ?? 0;

  void saveOffset(TransactionsView view, double offset) =>
      _offsets[view] = offset;

  void select(String? key) => state = state.copyWith(selectedKey: () => key);
}
