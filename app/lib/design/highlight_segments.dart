import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// The choice between a few values inside a `HighlightCard`
/// (`docs/spec/stile.md`, section 8): a pill as wide as the card, the value
/// chosen on `primary`, or on `suPrimarioTenue` in the light theme, where
/// `primary` is too close to the card. The labels go to a new line with a
/// large text.
class HighlightSegments<T extends Object> extends StatelessWidget {
  const new({
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<T> values;
  final String Function(T value) labelOf;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (chosen, onChosen) = theme.brightness == Brightness.dark
        ? (scheme.primary, scheme.onPrimary)
        : (context.appColors.suPrimarioTenue, scheme.primaryContainer);
    const radius = BorderRadius.all(
      Radius.circular(AppSizes.minTouchTarget / 2),
    );
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: context.appColors.suPrimarioTenue),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final value in values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: value == selected,
                  inMutuallyExclusiveGroup: true,
                  child: Ink(
                    color: value == selected ? chosen : null,
                    child: InkWell(
                      onTap: () => onSelected(value),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppSizes.minTouchTarget,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.xxs,
                            ),
                            child: Text(
                              labelOf(value),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: value == selected
                                    ? onChosen
                                    : scheme.onPrimaryContainer,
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
        ),
      ),
    );
  }
}
