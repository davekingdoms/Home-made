import 'package:homemade/design/cookie.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Colour of the amount of a [PaymentRow]: never the only signal, the sign
/// and the text say who pays.
enum PaymentRowTone {
  /// The own member pays: `debito`, with "−".
  debt,

  /// The own member receives: `credito`, with "+".
  credit,

  /// Between other members, or a settlement of the history: `onSurface`.
  neutral,
}

/// How the action of a [PaymentRow] looks.
enum PaymentActionStyle {
  /// A tonal button: "PayPal", "Segna come pagato".
  tonal,

  /// A text button: "Ricevuto".
  text,
}

/// Riga di pagamento (section 8 of `docs/spec/stile.md`): the cookie 40
/// with the initial, the name, a text under it, the amount and an action on
/// the right; a tap on the row opens the payment (C5). In the card of the
/// settlement of C1, in the plan of C2 and in the histories of C2 and C3.
///
/// Every value arrives ready to show: no business logic here.
class PaymentRow extends StatelessWidget {
  const new({
    required this.name,
    required this.text,
    required this.amount,
    required this.semanticLabel,
    this.avatar,
    this.tone = PaymentRowTone.neutral,
    this.actionLabel,
    this.actionStyle = PaymentActionStyle.tonal,
    this.onAction,
    this.onTap,
    this.note,
    this.noteIcon,
    super.key,
  });

  /// "Bruno"; "Bruno → Carla" between other members, the arrow drawn as an
  /// icon.
  final String name;

  /// "Devi 47,30 €", "Bruno ti deve 12,00 €", "18 nov · Segnato a mano".
  final String text;

  /// The amount with its sign, already formatted.
  final String amount;

  /// The name the cookie shows the initial of; [name] by default.
  final String? avatar;

  final PaymentRowTone tone;

  /// Null without an action: between other members, in the histories.
  final String? actionLabel;
  final PaymentActionStyle actionStyle;

  /// Null with [actionLabel]: the button is there but off (offline).
  final VoidCallback? onAction;

  /// Null: the row does not open anything.
  final VoidCallback? onTap;

  /// A small line under the text: "Serve la connessione", "Collegato al
  /// movimento".
  final String? note;

  /// The icon of [note], as the lock of a linked settlement.
  final IconData? noteIcon;

  /// What the screen reader says of the row, the action apart.
  final String semanticLabel;

  /// The arrow between two members in [name], drawn as an icon: the font of
  /// the app has no "→".
  static const arrow = '→';

  /// Widest action on the right of the row.
  static const actionMaxWidth = 140.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final variant = scheme.onSurfaceVariant;
    final small = textTheme.bodySmall?.copyWith(color: variant);
    // With large text the action goes under the texts.
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;

    final amountText = Text(
      amount,
      style: textTheme.bodyLarge?.listAmount.copyWith(
        color: switch (tone) {
          PaymentRowTone.debt => context.appColors.debito,
          PaymentRowTone.credit => context.appColors.credito,
          PaymentRowTone.neutral => scheme.onSurface,
        },
      ),
    );
    final parts = name.split(arrow);
    final title = Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in parts.indexed) ...[
            if (index > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  Symbols.arrow_forward_rounded,
                  size: AppSizes.iconSmall,
                  color: variant,
                ),
              ),
            TextSpan(text: part),
          ],
        ],
      ),
      style: textTheme.bodyLarge,
    );
    final note = this.note;
    final noteIcon = this.noteIcon;
    final texts = Semantics(
      label: semanticLabel,
      button: onTap != null,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          Text(text, style: small),
          if (note != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.xxs,
              children: [
                if (noteIcon != null) Icon(noteIcon, size: 14, color: variant),
                Flexible(
                  child: Text(
                    note,
                    style: textTheme.labelSmall?.copyWith(color: variant),
                  ),
                ),
              ],
            ),
          if (stacked) amountText,
        ],
      ),
    );

    final actionLabel = this.actionLabel;
    final action = actionLabel == null
        ? null
        : switch (actionStyle) {
            PaymentActionStyle.tonal => FilledButton.tonal(
              style: context.buttonStyles.tonal.merge(
                context.buttonStyles.compact,
              ),
              onPressed: onAction,
              child: Text(actionLabel, textAlign: TextAlign.center),
            ),
            PaymentActionStyle.text => TextButton(
              style: context.buttonStyles.compact,
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          };

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.listRowMinHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              ExcludeSemantics(child: CookieAvatar(name: avatar ?? name)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.xs,
                  children: [texts, if (stacked && action != null) action],
                ),
              ),
              if (!stacked)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(child: amountText),
                    // A long action wraps on two lines instead of squeezing
                    // the name.
                    if (action != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: actionMaxWidth,
                        ),
                        child: action,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
