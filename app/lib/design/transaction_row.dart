import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A small label of a [TransactionRow] (labelSmall with an icon 14):
/// "Automatico", "Rata 2/3", "Da inviare"; [error] in `error`, as
/// "Non salvato"; [offBudget] in `fuoriBilancio`, "Fuori dal bilancio".
@immutable
class RowTag {
  const new(
    this.icon,
    this.label, {
    this.error = false,
    this.offBudget = false,
  });

  final IconData icon;
  final String label;
  final bool error;
  final bool offBudget;

  @override
  bool operator ==(Object other) =>
      other is RowTag &&
      other.icon == icon &&
      other.label == label &&
      other.error == error &&
      other.offBudget == offBudget;

  @override
  int get hashCode => Object.hash(icon, label, error, offBudget);
}

/// Colour of the amount of a [TransactionRow]: never the only signal, the
/// sign is always written.
enum TransactionRowTone {
  /// Income, with "+": `credito`.
  income,

  /// Expense, with "−": `onSurface`, never `debito`.
  expense,

  /// Out of the budget, with its sign: `fuoriBilancio`, the title too. The
  /// label "Fuori dal bilancio" says it in words.
  offBudget,

  /// What is not a movement, such as an instalment plan: `onSurfaceVariant`.
  muted,
}

/// The box of a [TransactionRow] in the multiple selection
/// (`docs/spec/movimenti.md`, D1.8), in place of the icon.
enum RowCheck {
  /// Not chosen: an empty circle.
  off,

  /// Chosen: the tick on `primary`, the row on `secondaryContainer`.
  on,

  /// Not to be chosen, as a plan: the row is dimmed.
  disabled,
}

/// Row of a transaction in a list (`docs/spec/movimenti.md`, D1.5; section
/// 8 of `docs/spec/stile.md`): a circle with the icon, the counterparty, a
/// line of details, an optional second line and small labels, the amount
/// with the own share under it.
///
/// Every value arrives ready to show; [semanticLabel] is the one label the
/// screen reader says for the whole row.
class TransactionRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.semanticLabel,
    this.classified = true,
    this.tone = TransactionRowTone.expense,
    this.secondLine,
    this.share,
    this.tags = const [],
    this.selected = false,
    this.check,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  /// Icon of the macro category, or the arrow of a movement to classify.
  final IconData icon;

  /// Whether [icon] is the one of a category (`secondaryContainer`) or the
  /// arrow of a movement to classify (`surfaceContainerHighest`).
  final bool classified;

  /// The counterparty.
  final String title;

  /// "Alimentari · Banca Uno"; an [arrow] becomes the icon `arrow_forward`,
  /// as in "Giroconto · Banca Uno → PayPal".
  final String subtitle;

  /// "Condivisa con Bruno", or the purchase of a plan.
  final String? secondLine;

  /// The amount, already formatted with its sign.
  final String amount;

  final TransactionRowTone tone;

  /// "tua quota 41,20 €".
  final String? share;

  /// Small labels: "Automatico", "Rata 2/3", "Non salvato"…
  final List<RowTag> tags;

  final String semanticLabel;

  /// The row chosen in the double pane: `secondaryContainer`.
  final bool selected;

  /// The box of the multiple selection, in place of the icon; null outside
  /// the selection.
  final RowCheck? check;

  final VoidCallback? onTap;

  /// Starts the multiple selection.
  final VoidCallback? onLongPress;

  /// Opacity of a row that cannot be chosen.
  static const disabledOpacity = 0.6;

  /// The arrow of a transfer in [subtitle], drawn as an icon.
  static const arrow = '→';

  /// Size of the icons of the small labels and of the [arrow].
  static const tagIconSize = 14.0;

  /// Size of the icon in the circle.
  static const iconSize = 22.0;

  /// Space between the circle and the texts.
  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final variant = scheme.onSurfaceVariant;
    final small = text.bodySmall?.copyWith(color: variant);
    final amountText = Text(
      amount,
      style: text.bodyLarge?.listAmount.copyWith(
        color: switch (tone) {
          TransactionRowTone.income => context.appColors.credito,
          TransactionRowTone.expense => scheme.onSurface,
          TransactionRowTone.offBudget => context.appColors.fuoriBilancio,
          TransactionRowTone.muted => variant,
        },
      ),
    );
    final shareText = share == null ? null : Text(share!, style: small?.amount);
    // With large text the amount goes under the title, so that it does not
    // squeeze the counterparty into a narrow column.
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    // The arrow of a transfer is an icon: the font of the app has no
    // "→".
    Widget line(String value, {int maxLines = 1}) => Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in value.split(arrow).indexed) ...[
            if (index > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  Symbols.arrow_forward_rounded,
                  size: tagIconSize,
                  color: variant,
                ),
              ),
            TextSpan(text: part),
          ],
        ],
      ),
      style: small,
      maxLines: stacked ? null : maxLines,
      overflow: stacked ? null : TextOverflow.ellipsis,
    );

    Color tagColor(RowTag tag) => tag.error
        ? scheme.error
        : tag.offBudget
        ? context.appColors.fuoriBilancio
        : variant;

    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: tone == TransactionRowTone.offBudget
              ? text.bodyLarge?.copyWith(color: context.appColors.fuoriBilancio)
              : text.bodyLarge,
          maxLines: stacked ? null : 1,
          overflow: stacked ? null : TextOverflow.ellipsis,
        ),
        if (stacked) ...[amountText, ?shareText],
        // The name of the account goes on a second line, not cut.
        line(subtitle, maxLines: 2),
        if (secondLine case final second?) line(second),
        if (tags.isNotEmpty)
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              for (final tag in tags)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.xxs,
                  children: [
                    Icon(tag.icon, size: tagIconSize, color: tagColor(tag)),
                    Text(
                      tag.label,
                      style: text.labelSmall?.copyWith(color: tagColor(tag)),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );

    final check = this.check;
    final chosen = selected || check == RowCheck.on;
    final circle = switch (check) {
      null => DecoratedBox(
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color: classified
              ? scheme.secondaryContainer
              : scheme.surfaceContainerHighest,
        ),
        child: Icon(
          icon,
          size: iconSize,
          color: classified ? scheme.onSecondaryContainer : variant,
        ),
      ),
      RowCheck.on => DecoratedBox(
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color: scheme.primary,
        ),
        child: Icon(
          Symbols.check_rounded,
          size: iconSize,
          color: scheme.onPrimary,
        ),
      ),
      RowCheck.off => Icon(
        Symbols.radio_button_unchecked_rounded,
        size: iconSize,
        color: variant,
      ),
      RowCheck.disabled => Icon(
        Symbols.block_rounded,
        size: iconSize,
        color: scheme.outline,
      ),
    };

    final row = Material(
      color: chosen ? scheme.secondaryContainer : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSizes.listRowMinHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              spacing: _gap,
              children: [
                SizedBox.square(dimension: AppSizes.listAvatar, child: circle),
                Expanded(child: texts),
                if (!stacked)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [amountText, ?shareText],
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    return Semantics(
      label: semanticLabel,
      button: onTap != null,
      selected: chosen,
      checked: check == null ? null : check == RowCheck.on,
      enabled: check == RowCheck.disabled ? false : null,
      excludeSemantics: true,
      child: check == RowCheck.disabled
          ? Opacity(opacity: disabledOpacity, child: row)
          : row,
    );
  }
}
