import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// The periods under a `TrendChart` (`docs/spec/stile.md`, section 8): a row
/// of equal choices, only the one chosen on a pill.
class TrendPeriods<T extends Object> extends StatelessWidget {
  const new({
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    this.highlighted = false,
    super.key,
  });

  final List<T> values;
  final String Function(T value) labelOf;
  final T selected;
  final ValueChanged<T> onSelected;

  /// Inside a `HighlightCard`.
  final bool highlighted;

  static const _pillHeight = 36.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.appColors;
    final (pill, onPill, other) = !highlighted
        ? (
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
            scheme.onSurfaceVariant,
          )
        : (
            colors.suPrimarioTenue,
            scheme.primaryContainer,
            colors.suPrimarioTenue,
          );
    return Row(
      children: [
        for (final value in values)
          Expanded(
            child: Semantics(
              button: true,
              selected: value == selected,
              inMutuallyExclusiveGroup: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => onSelected(value),
                  customBorder: const StadiumBorder(),
                  child: SizedBox(
                    height: AppSizes.minTouchTarget,
                    child: Center(
                      child: Container(
                        height: _pillHeight,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                        ),
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: value == selected ? pill : null,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            labelOf(value),
                            textScaler: AppTextScale.hubScalerOf(context),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: value == selected ? onPill : other,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
