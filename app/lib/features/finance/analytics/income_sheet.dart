import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show defaultCategoryIcon, macroIcons;
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The sheet of "Totale della casa" (`docs/spec/analisi.md`, G1.6): a group
/// for each member, the own one open, with their income.
class IncomeSheet extends StatefulWidget {
  const new({
    required this.income,
    required this.overview,
    required this.period,
    super.key,
  });

  final AnalysisIncome income;
  final AnalysisOverview overview;
  final AnalysisPeriod period;

  @override
  State<IncomeSheet> createState() => _IncomeSheetState();
}

class _IncomeSheetState extends State<IncomeSheet> {
  late final Set<String> _open = {widget.overview.memberId};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final income = widget.income;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            SheetTitle(
              'Entrate ${widget.period.ofText}',
              subtitle: 'Totale della casa ${Money(income.cents).format()}',
            ),
            for (final member in income.members)
              _MemberGroup(
                name: incomeMemberName(widget.overview, member.memberId),
                income: member,
                open: _open.contains(member.memberId),
                onTap: () => setState(() {
                  if (!_open.remove(member.memberId)) {
                    _open.add(member.memberId);
                  }
                }),
              ),
            if (income.partial)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: Text(
                  partialIncomeNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A member with the total of their income; [open], the single ones too.
class _MemberGroup extends StatelessWidget {
  const new({
    required this.name,
    required this.income,
    required this.open,
    required this.onTap,
  });

  final String name;
  final MemberIncome income;
  final bool open;
  final VoidCallback onTap;

  static const _rowHeight = 60.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _rowHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 6,
                    ),
                    child: Row(
                      spacing: AppSpacing.sm,
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: withWeight(
                              theme.textTheme.bodyLarge!,
                              FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          Money(income.cents).format(),
                          style: theme.textTheme.bodyLarge?.listAmount,
                        ),
                        Icon(
                          open
                              ? Symbols.expand_less_rounded
                              : Symbols.expand_more_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (open)
            for (final line in income.lines) ...[
              Divider(
                height: 1,
                thickness: 1,
                indent: AppSpacing.md,
                endIndent: AppSpacing.md,
                color: scheme.outlineVariant,
              ),
              _LineRow(line),
            ],
        ],
      ),
    );
  }
}

/// One income: who it comes from, its category and its day.
class _LineRow extends StatelessWidget {
  const new(this.line);

  final IncomeLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final category = line.category;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _MemberGroup._rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 6,
          ),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: AppSizes.listAvatar,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const CircleBorder(),
                      color: scheme.secondaryContainer,
                    ),
                    child: Icon(
                      macroIcons[category?.toLowerCase()] ??
                          defaultCategoryIcon,
                      size: 22,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.counterparty ?? category ?? 'Entrata',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                    Text(
                      [?category, dayMonth(line.date)].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                Money(line.cents).format(sign: MoneySign.always),
                style: theme.textTheme.bodyLarge?.listAmount.copyWith(
                  color: context.appColors.credito,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
