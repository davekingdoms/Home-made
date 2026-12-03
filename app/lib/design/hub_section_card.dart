import 'dart:math' as math;

import 'package:homemade/design/fitted_line.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// One of the two quick facts of a [HubSectionCard]: a value with a short
/// caption, both ready to show.
@immutable
class HubQuickFact {
  const new({required this.value, required this.label});

  final String value;
  final String label;
}

/// Card of a section in the hub: round icon, name, state and up to two
/// quick facts (section 8 of `docs/spec/stile.md`).
///
/// With [onTap] the section is active; without, it is "In arrivo" and cannot
/// be opened.
class HubSectionCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.name,
    this.status,
    this.facts = const [],
    this.fitted = false,
    this.onTap,
    super.key,
  });

  /// Text shown in place of the state of a section that is not built yet.
  static const comingSoonLabel = 'In arrivo';

  final IconData icon;
  final String name;

  /// State of an active section, such as "Tutto in ordine".
  final String? status;

  /// Only the first two are shown.
  final List<HubQuickFact> facts;

  /// Whether the card fills a cell of the grid of the hub: its texts stay on
  /// one line each and adapt to the room.
  final bool fitted;

  final VoidCallback? onTap;

  Widget _icon(ColorScheme scheme) {
    final active = onTap != null;
    // The subdued accent is a fill only (section 2.2).
    return SizedBox.square(
      dimension: AppSizes.hubAvatar,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color: active ? scheme.tertiary : scheme.surfaceContainerHigh,
        ),
        child: Icon(
          icon,
          color: active ? scheme.onTertiary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// The content in a cell: icon and texts at the top, facts at the bottom.
  Widget _fittedContent(BuildContext context, String? status) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final active = onTap != null;
    final nameStyle = textTheme.titleMedium!.copyWith(
      color: active ? scheme.onSurface : scheme.onSurfaceVariant,
    );
    final statusStyle = textTheme.bodySmall!.copyWith(
      color: active
          ? scheme.onSurfaceVariant
          : context.appColors.testoTerziario,
    );
    final valueStyle = textTheme.titleSmall!.amount.copyWith(
      color: scheme.onSurface,
    );
    final labelStyle = textTheme.labelMedium!.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Builder(
      // Inside the limit of the text of the hub.
      builder: (context) => FittedBlock(
        naturalHeight:
            math.max<double>(
              AppSizes.hubAvatar,
              lineHeightOf(context, nameStyle) +
                  (status == null ? 0 : lineHeightOf(context, statusStyle)),
            ) +
            AppSpacing.sm +
            lineHeightOf(context, valueStyle) +
            lineHeightOf(context, labelStyle),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              spacing: AppSpacing.sm,
              children: [
                _icon(scheme),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedLine(name, style: nameStyle),
                      if (status != null)
                        FittedLine(status, style: statusStyle),
                    ],
                  ),
                ),
              ],
            ),
            if (active && facts.isNotEmpty)
              Row(
                spacing: AppSpacing.sm,
                children: [
                  for (final fact in facts.take(2))
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedLine(fact.value, style: valueStyle),
                          FittedLine(fact.label, style: labelStyle),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final active = onTap != null;
    final status = active ? this.status : comingSoonLabel;

    final card = Pressable(
      onTap: onTap,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.hubCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.hubGridCardPadding),
        child: fitted
            ? _fittedContent(context, status)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    spacing: AppSpacing.sm,
                    children: [
                      _icon(scheme),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: textTheme.titleMedium?.copyWith(
                                color: active
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                            if (status != null)
                              Text(
                                status,
                                style: textTheme.bodySmall?.copyWith(
                                  color: active
                                      ? scheme.onSurfaceVariant
                                      : context.appColors.testoTerziario,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (active && facts.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.sm,
                      children: [
                        for (final fact in facts.take(2))
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  fact.value,
                                  style: textTheme.titleSmall?.amount,
                                ),
                                Text(
                                  fact.label,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
      ),
    );
    // A section that cannot be opened is read as one sentence. The card lives
    // in the hub, whose text stops at 130% (section 7).
    return AppTextScale.clamp(
      maxScaleFactor: AppTextScale.hubMax,
      child: active ? card : MergeSemantics(child: card),
    );
  }
}
