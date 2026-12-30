import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/swipe_pages.dart';
import 'package:homemade/features/finance/history/history_chart.dart';
import 'package:homemade/features/finance/history/history_controller.dart';
import 'package:homemade/features/finance/history/history_model.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Titles of the three totals (`docs/spec/grafici.md`, section 1).
const accountsTotalTitle = 'I tuoi conti';
const investmentsTotalTitle = 'Investimenti';
const wealthTitle = 'Patrimonio';

/// The title of a total; [kind] is one of the three.
String historyTotalTitle(HistoryKind kind) => switch (kind) {
  HistoryKind.accounts => accountsTotalTitle,
  HistoryKind.investments => investmentsTotalTitle,
  _ => wealthTitle,
};

/// One of the totals: its amount as written, and the part of its line to
/// draw when there is.
typedef TotalPage = ({HistoryKind kind, String total, HistorySlice? slice});

/// The totals over time, a page each to swipe, with the dots: in the card of
/// H1 and in the one of G1.
class HistoryPages extends StatefulWidget {
  const new({
    required this.pages,
    required this.titleStyle,
    required this.totalStyle,
    this.accountsNote,
    this.highlighted = false,
    super.key,
  });

  final List<TotalPage> pages;
  final TextStyle? titleStyle;
  final TextStyle? totalStyle;

  /// After the title of the accounts: "aggiornato alle 13:10".
  final String? accountsNote;

  /// Inside a `HighlightCard`.
  final bool highlighted;

  @override
  State<HistoryPages> createState() => _HistoryPagesState();
}

class _HistoryPagesState extends State<HistoryPages> {
  /// Kept by the screen: in G1 the card goes and comes back when another
  /// period is read.
  static const _storageKey = 'history.page';

  late int _page =
      PageStorage.maybeOf(context)?.readState(context, identifier: _storageKey)
          as int? ??
      0;

  void _open(int page) {
    setState(() => _page = page);
    PageStorage.maybeOf(context)
        ?.writeState(context, page, identifier: _storageKey);
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    final page = _page.clamp(0, pages.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwipePages(
          page: page,
          onPage: _open,
          children: [
            for (final (:kind, :total, :slice) in pages)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    [
                      historyTotalTitle(kind),
                      if (kind == HistoryKind.accounts) ?widget.accountsNote,
                    ].join(' · '),
                    style: widget.titleStyle,
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(total, style: widget.totalStyle?.amount),
                  ),
                  if (slice != null) ...[
                    HistoryChange(
                      slice,
                      withoutPayments: kind == HistoryKind.investments,
                    ),
                    // On the first day of a period there is no line yet.
                    if (slice.cents.length > 1) ...[
                      const SizedBox(height: AppSpacing.xs),
                      HistoryLineChart(
                        slice,
                        highlighted: widget.highlighted,
                        dragReads: pages.length == 1,
                      ),
                    ],
                  ],
                ],
              ),
          ],
        ),
        if (pages.length > 1)
          PageDots(
            labels: [for (final page in pages) historyTotalTitle(page.kind)],
            page: page,
            onPage: _open,
          ),
        if (pages[page].slice case final slice? when slice.cents.length > 1)
          HistoryNote(slice),
      ],
    );
  }
}

/// The card of the totals in Personale of G1, in the period from [from] to
/// [to]: the amounts are the ones of its last day, or of today.
class HistoryTotalsCard extends ConsumerWidget {
  const new({required this.from, required this.to, super.key});

  final DateTime from;
  final DateTime to;

  /// Whether [state] has something for the card: a line long enough, with
  /// some days of the period.
  static bool has(HistoryState state, DateTime from, DateTime to) =>
      _pagesOf(state, from, to).isNotEmpty;

  static List<TotalPage> _pagesOf(
    HistoryState state,
    DateTime from,
    DateTime to,
  ) {
    HistorySlice? sliceOf(HistoryKind kind) =>
        state.lines[(kind: kind, id: null)]?.within(from, to);
    // Without investments in the period, everything is the accounts again.
    final invested =
        sliceOf(HistoryKind.investments)?.cents.any((cents) => cents != 0) ??
        false;
    final pages = <TotalPage>[
      for (final kind in [
        HistoryKind.accounts,
        if (invested) ...[HistoryKind.investments, HistoryKind.netWorth],
      ])
        if (sliceOf(kind) case final slice?)
          (
            kind: kind,
            total: Money(slice.cents.last).format(),
            slice: state.chart(kind) == null ? null : slice,
          ),
    ];
    return pages.any((page) => page.slice != null) ? pages : const [];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pages = _pagesOf(ref.watch(historyControllerProvider), from, to);
    if (pages.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: HistoryPages(
          pages: pages,
          titleStyle: text.titleMedium,
          totalStyle: text.headlineMedium,
        ),
      ),
    );
  }
}
