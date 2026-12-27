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
  const new({
    required this.view,
    required this.filters,
    this.selectedKey,
    this.query,
    this.chosen,
    this.classifying = false,
  });

  final TransactionsView view;
  final Map<TransactionsView, TransactionFilters> filters;

  /// The row whose detail is open in the double pane.
  final String? selectedKey;

  /// The text searched (D1.9), 250 ms after the last key; null when the
  /// search is closed, empty while nothing is written.
  final String? query;

  /// The keys of the rows chosen in the multiple selection (D1.8); null
  /// outside it.
  final Set<String>? chosen;

  /// Whether "Classifica N movimenti" is sending: the selection is locked.
  final bool classifying;

  TransactionFilters get current => filters[view]!;

  bool get searching => query != null;
  bool get selecting => chosen != null;

  TransactionsViewState copyWith({
    TransactionsView? view,
    Map<TransactionsView, TransactionFilters>? filters,
    String? Function()? selectedKey,
    String? Function()? query,
    Set<String>? Function()? chosen,
    bool? classifying,
  }) => TransactionsViewState(
    view: view ?? this.view,
    filters: filters ?? this.filters,
    selectedKey: selectedKey == null ? this.selectedKey : selectedKey(),
    query: query == null ? this.query : query(),
    chosen: chosen == null ? this.chosen : chosen(),
    classifying: classifying ?? this.classifying,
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

  /// Shows [view]; the selection, only of "Da classificare", ends.
  void show(TransactionsView view) => state = state.copyWith(
    view: view,
    chosen: view == state.view ? null : () => null,
  );

  void setFilters(TransactionFilters filters) {
    _offsets.remove(state.view);
    state = state.copyWith(filters: {...state.filters, state.view: filters});
  }

  /// "Togli i filtri": every day and every account, and nothing of D2.
  void clearFilters() =>
      setFilters(const TransactionFilters(period: TransactionPeriod.all()));

  /// "Condivise (tua quota)" or "Personali" of the Summary (D2.2): "Tutti"
  /// with the current month, Spesa, that sharing and only the lines in the
  /// budget, in place of the filters of "Tutti".
  void openFromSummary(SplitFilter split) {
    final today = dateOnly(ref.read(wallClockProvider)());
    _openAll(
      TransactionFilters(
        period: TransactionPeriod.month(today),
        lines: LineFilters.fromSummary(split),
      ),
    );
  }

  /// A category of the Analysis (`docs/spec/analisi.md`, G1.3): "Tutti" with
  /// the days from [from] to [to], Spesa, the category and only the lines in
  /// the budget; only the shared ones from "Comune" ([split]).
  void openFromAnalysis({
    required DateTime from,
    required DateTime to,
    required String categoryId,
    SplitFilter? split,
  }) => _openAll(
    TransactionFilters(
      period: TransactionPeriod.range(from, to),
      lines: LineFilters(
        split: {?split},
        kinds: const {'expense'},
        categoryIds: {categoryId},
        withExcluded: false,
      ),
    ),
  );

  /// A category of a tag (`docs/spec/analisi.md`, G2.1): its expenses in the
  /// budget with an own share, on every day.
  void openForTag(String tagId, {required String categoryId}) => _openAll(
    TransactionFilters(
      period: const TransactionPeriod.all(),
      lines: LineFilters(
        split: const {SplitFilter.personal, SplitFilter.shared},
        kinds: const {'expense'},
        categoryIds: {categoryId},
        tagIds: {tagId},
        withExcluded: false,
      ),
    ),
  );

  /// A category of the expenses for the 730 of [year] that the member
  /// [paidBy] paid (G2.2). [own] is whether it is the own member: of the
  /// others only the shared ones count, not the ones entered for them. Also
  /// the ones out of the budget and the advances.
  void openForDeductions(
    int year, {
    required String paidBy,
    required String categoryId,
    required bool own,
  }) => _openAll(
    TransactionFilters(
      period: TransactionPeriod.range(DateTime(year), DateTime(year, 12, 31)),
      lines: LineFilters(
        split: own ? const {} : const {SplitFilter.shared},
        paidBy: {paidBy},
        kinds: const {'expense', 'advance'},
        categoryIds: {categoryId},
        only730: true,
      ),
    ),
  );

  /// "Vedi i movimenti" of a recurring expense: every movement of
  /// [counterparty], searched in "Tutti".
  void openForCounterparty(String counterparty) => _openAll(
    const TransactionFilters(period: TransactionPeriod.all()),
    query: counterparty,
  );

  /// "Tutti" with [filters], in place of the ones it had.
  void _openAll(TransactionFilters filters, {String? query}) {
    _offsets.remove(TransactionsView.all);
    state = state.copyWith(
      view: TransactionsView.all,
      chosen: () => null,
      query: () => query,
      filters: {...state.filters, TransactionsView.all: filters},
    );
  }

  /// The account [accountId] was deleted (H2): no filter keeps it.
  void forgetAccount(String accountId) {
    state = state.copyWith(
      filters: {
        for (final MapEntry(key: view, value: filters) in state.filters.entries)
          view: filters.copyWith(
            accountIds: {...filters.accountIds}..remove(accountId),
          ),
      },
    );
  }

  /// "Vedi tutti" of H2: "Tutti" with every day and only the account
  /// [accountId], in place of the filters of "Tutti".
  void openForAccount(String accountId) => _openAll(
    TransactionFilters(
      period: const TransactionPeriod.all(),
      accountIds: {accountId},
    ),
  );

  /// Opens the search, or writes the text searched.
  void search(String query) =>
      state = state.copyWith(query: () => query, chosen: () => null);

  /// Closes the search.
  void closeSearch() => state = state.copyWith(query: () => null);

  /// Starts the multiple selection, with [keys] chosen.
  void startSelection([Set<String> keys = const {}]) =>
      state = state.copyWith(chosen: () => {...keys});

  /// Chooses [keys] when [on], or leaves them.
  void choose(Iterable<String> keys, {required bool on}) {
    final chosen = state.chosen;
    if (chosen == null || state.classifying) return;
    state = state.copyWith(
      chosen: () => on ? {...chosen, ...keys} : ({...chosen}..removeAll(keys)),
    );
  }

  /// Keeps only [keys] among the rows chosen: the others left the list.
  void keepChosen(Set<String> keys) {
    final chosen = state.chosen;
    if (chosen == null || chosen.every(keys.contains)) return;
    state = state.copyWith(chosen: () => chosen.intersection(keys));
  }

  /// Ends the selection.
  void endSelection() =>
      state = state.copyWith(chosen: () => null, classifying: false);

  void setClassifying({required bool on}) =>
      state = state.copyWith(classifying: on);

  double offsetOf(TransactionsView view) => _offsets[view] ?? 0;

  void saveOffset(TransactionsView view, double offset) =>
      _offsets[view] = offset;

  void select(String? key) => state = state.copyWith(selectedKey: () => key);
}
