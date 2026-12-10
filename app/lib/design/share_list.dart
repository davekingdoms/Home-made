import 'package:homemade/design/cookie.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A share of a line, ready to show: the name of the member ("Tu" for the
/// own one), the name its avatar shows the initial of, what is said under
/// it ("ha pagato", "Ex membro") and the amount.
typedef ShareEntry = ({
  String name,
  String avatar,
  String? note,
  String amount,
});

/// The list of the shares of a line in E1 (`docs/spec/dettaglio.md`, E1.2;
/// section 8 of `docs/spec/stile.md`): a cookie avatar 24, the name, the
/// note under it and the amount, one row each.
class ShareList extends StatelessWidget {
  const new({required this.entries, super.key});

  final List<ShareEntry> entries;

  /// Size of the avatars.
  static const avatarSize = 24.0;

  /// Height of a row.
  static const rowHeight = 36.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final variant = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      label: 'Quote',
      container: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xxs,
        children: [
          for (final entry in entries)
            Semantics(
              label: [entry.name, ?entry.note, entry.amount].join(', '),
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: rowHeight),
                child: Row(
                  spacing: 10,
                  children: [
                    CookieAvatar(
                      name: entry.avatar,
                      size: avatarSize,
                      style: text.labelSmall,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.name, style: text.bodyMedium),
                          if (entry.note case final note?)
                            Text(
                              note,
                              style: text.bodySmall?.copyWith(color: variant),
                            ),
                        ],
                      ),
                    ),
                    Text(entry.amount, style: text.bodyMedium?.listAmount),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A member in the list of E3 (`docs/spec/dettaglio.md`, E3; section 8 of
/// `docs/spec/stile.md`): avatar, name, the share in euro with its
/// percentage and the tick. A share written by hand has "a mano", the
/// border in `primary` and the "×" back to automatic; a member who cannot
/// be ticked is dimmed.
class MemberShareTile extends StatelessWidget {
  const new({
    required this.name,
    required this.included,
    required this.amount,
    this.avatar,
    this.note,
    this.percent,
    this.fixed = false,
    this.enabled = true,
    this.onToggle,
    this.onTapAmount,
    this.onAutomatic,
    this.tickLabel,
    super.key,
  });

  final String name;

  /// The name the avatar shows the initial of; [name] by default.
  final String? avatar;

  /// "ha pagato", "Nella casa dal 17 nov", "fuori da questa riga".
  final String? note;

  /// Whether the member has a share of the line.
  final bool included;

  /// "31,20 €", or "—" without a share.
  final String amount;

  /// "50%".
  final String? percent;

  /// Written by hand.
  final bool fixed;

  /// A member who cannot be ticked: dimmed, the tick off.
  final bool enabled;

  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTapAmount;

  /// The "×": back to the automatic share.
  final VoidCallback? onAutomatic;

  /// What the tick says to the screen reader.
  final String? tickLabel;

  /// Height of a row at least.
  static const minHeight = 68.0;

  static const _amountWidth = 84.0;
  static const _amountHeight = 36.0;
  static const _amountRadius = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final variant = scheme.onSurfaceVariant;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 0, 6),
          child: Row(
            spacing: 10,
            children: [
              CookieAvatar(name: avatar ?? name),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: text.bodyLarge),
                    if (note case final note? when note.isNotEmpty)
                      Text(
                        note,
                        style: text.bodySmall?.copyWith(color: variant),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 2,
                children: [
                  Semantics(
                    button: included,
                    label: included
                        ? 'Quota di $name: $amount. Tocca per cambiarla'
                        : 'Nessuna quota per $name',
                    excludeSemantics: true,
                    child: Material(
                      color: included
                          ? scheme.surfaceContainerHighest
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(_amountRadius),
                        side: fixed
                            ? BorderSide(color: scheme.primary)
                            : BorderSide.none,
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(_amountRadius),
                        onTap: included ? onTapAmount : null,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: _amountWidth,
                            minHeight: _amountHeight,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Align(
                              alignment: Alignment.centerRight,
                              widthFactor: 1,
                              child: Text(
                                amount,
                                style: text.bodyLarge?.listAmount.copyWith(
                                  color: included ? scheme.onSurface : variant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      if (fixed)
                        Text(
                          'a mano',
                          style: text.labelSmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      if (percent case final percent?)
                        Text(
                          percent,
                          style: text.labelSmall?.amount.copyWith(
                            color: variant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              SizedBox(
                width: 32,
                child: fixed
                    ? IconButton(
                        tooltip: 'Torna alla quota automatica per $name',
                        iconSize: 18,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        padding: EdgeInsets.zero,
                        color: variant,
                        onPressed: onAutomatic,
                        icon: const Icon(Symbols.close_rounded),
                      )
                    : null,
              ),
              SizedBox(
                width: 44,
                height: AppSizes.minTouchTarget,
                child: Checkbox(
                  semanticLabel: tickLabel,
                  value: included,
                  onChanged: enabled && onToggle != null
                      ? (value) => onToggle!(value ?? false)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
