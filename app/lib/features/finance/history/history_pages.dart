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

/// One of the totals: its amount as written, and its line when there is.
typedef HistoryPage = ({HistoryKind kind, String total, HistoryLine? line});

/// The totals over time, a page each to swipe, with the periods and the
/// dots: in the card of H1 and in the one of G1.
class HistoryPages extends StatefulWidget {
  const new({
    required this.pages,
    required this.titleStyle,
    required this.totalStyle,
    this.accountsNote,
    this.highlighted = false,
    super.key,
  });

  final List<HistoryPage> pages;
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
  int _page = 0;

  void _open(int page) => setState(() => _page = page);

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
            for (final (:kind, :total, :line) in pages)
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
                  if (line != null) ...[
                    HistoryChange(
                      line,
                      withoutPayments: kind == HistoryKind.investments,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    HistoryLineChart(
                      line,
                      highlighted: widget.highlighted,
                      dragReads: pages.length == 1,
                    ),
                  ],
                ],
              ),
          ],
        ),
        HistoryPeriods(highlighted: widget.highlighted),
        if (pages.length > 1)
          PageDots(
            labels: [for (final page in pages) historyTotalTitle(page.kind)],
            page: page,
            onPage: _open,
          ),
        if (pages[page].line case final line?) HistoryNote(line),
      ],
    );
  }
}

/// The card of the totals in Personale of G1, or nothing without a line
/// long enough. The amounts are the last ones of the lines, the same of H1.
class HistoryTotalsCard extends ConsumerWidget {
  const new({super.key});

  /// Whether [state] has something for the card.
  static bool has(HistoryState state) => _pagesOf(state).isNotEmpty;

  static List<HistoryPage> _pagesOf(HistoryState state) {
    HistoryLine? lineOf(HistoryKind kind) =>
        state.lines[(kind: kind, id: null)];
    // Without investments left, everything is the accounts again.
    final invested = (lineOf(HistoryKind.investments)?.cents.last ?? 0) != 0;
    final kinds = [
      HistoryKind.accounts,
      if (invested) ...[HistoryKind.investments, HistoryKind.netWorth],
    ];
    if (!kinds.any((kind) => state.chart(kind) != null)) return const [];
    return [
      for (final kind in kinds)
        if (lineOf(kind) case final line?)
          (
            kind: kind,
            total: Money(line.cents.last).format(),
            line: state.chart(kind),
          ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pages = _pagesOf(ref.watch(historyControllerProvider));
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
