import 'dart:math' as math;

import 'package:homemade/design/month_columns.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// The last months of one thing as small columns beside its row
/// (`docs/spec/stile.md`, section 8), the last one on `primary`: how it
/// grows, without the amounts, that only the screen reader says.
class MiniMonthColumns extends StatelessWidget {
  const new(
    this.columns, {
    required this.semanticLabel,
    this.selected,
    super.key,
  });

  final List<MonthColumn> columns;

  /// What the amounts are: "Accantonato a fine mese".
  final String semanticLabel;

  /// Which one stands out; null: the last.
  final int? selected;

  static const width = 24.0;
  static const maxHeight = 32.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final top = columns.fold(0, (top, column) => math.max(top, column.value));
    final amounts = [
      for (final column in columns) '${column.label} ${column.amount}',
    ];
    return Semantics(
      label: '$semanticLabel: ${amounts.join(', ')}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 6,
        children: [
          for (final (index, column) in columns.indexed)
            Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.xxs,
              children: [
                SizedBox(
                  width: width,
                  height: column.value <= 0
                      ? 0
                      : math.max(2, maxHeight * column.value / top),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: index == (selected ?? columns.length - 1)
                          ? scheme.primary
                          : scheme.outline,
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                    ),
                  ),
                ),
                Text(
                  column.label,
                  textScaler: AppTextScale.hubScalerOf(context),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
