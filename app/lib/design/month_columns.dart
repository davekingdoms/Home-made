import 'dart:math' as math;

import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// A column of [MonthColumns]: how tall it is comes from [value], the texts
/// are ready.
@immutable
class MonthColumn {
  const new({required this.value, required this.amount, required this.label});

  final int value;

  /// "1.684 €", over the column.
  final String amount;

  /// "luglio", "settembre al 18", under it.
  final String label;
}

/// Some months as columns (`docs/spec/stile.md`, section 8), the [selected]
/// one on `primary`; the tallest is [maxHeight] high.
class MonthColumns extends StatelessWidget {
  const new(this.columns, {this.selected, super.key});

  final List<MonthColumn> columns;

  /// Which one stands out; null: the last.
  final int? selected;

  static const maxHeight = 100.0;
  static const _width = 48.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final top = columns.fold(0, (top, column) => math.max(top, column.value));
    Widget row(CrossAxisAlignment alignment, Widget Function(int index) cell) =>
        Row(
          crossAxisAlignment: alignment,
          spacing: AppSpacing.md,
          children: [
            for (var index = 0; index < columns.length; index++)
              Expanded(child: cell(index)),
          ],
        );
    return Semantics(
      container: true,
      label: [for (final column in columns) '${column.label}, ${column.amount}']
          .join('; '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.outline)),
            ),
            child: row(CrossAxisAlignment.end, (index) {
              final value = columns[index].value;
              return Column(
                spacing: 6,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      columns[index].amount,
                      style: theme.textTheme.labelLarge?.amount,
                    ),
                  ),
                  SizedBox(
                    width: _width,
                    // An expense, however small, leaves a mark.
                    height: value <= 0
                        ? 0
                        : math.max(2, maxHeight * value / top),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: index == (selected ?? columns.length - 1)
                            ? scheme.primary
                            : scheme.outline,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(AppRadii.small),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
          const SizedBox(height: 6),
          row(
            CrossAxisAlignment.start,
            (index) => Text(
              columns[index].label,
              // As in the bars: a larger text would break the names.
              textScaler: AppTextScale.hubScalerOf(context),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
