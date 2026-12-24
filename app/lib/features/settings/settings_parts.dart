import 'package:homemade/design/content_column.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A screen of the settings: its title and [children] in the centred column,
/// which scrolls.
class SettingsPage extends StatelessWidget {
  const new({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenMargin,
          AppSpacing.xs,
          AppSpacing.screenMargin,
          AppSpacing.xxl,
        ),
        child: ContentColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}

/// A screen of the settings whose data are still to be read.
class SettingsLoading extends StatelessWidget {
  const new(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: title,
    children: const [
      Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: Center(child: CircularProgressIndicator()),
      ),
    ],
  );
}

/// The title of a group of settings.
class SettingsGroupTitle extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxs,
        AppSpacing.sectionGap,
        AppSpacing.xxs,
        AppSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A note under a group of settings.
class SettingsNote extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.xs,
      AppSpacing.md,
      AppSpacing.xs,
      0,
    ),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: context.appColors.testoTerziario),
    ),
  );
}

/// What a choice looks like, [height] high: it does not react, and the screen
/// reader does not find it. Its text does not grow, as its height is fixed.
class SettingsPreview extends StatelessWidget {
  const new({
    required this.height,
    required this.padding,
    required this.child,
    super.key,
  });

  final double height;
  final double padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ExcludeFocus(
      child: IgnorePointer(
        child: MediaQuery.withNoTextScaling(
          child: Container(
            height: height,
            padding: EdgeInsets.all(padding),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadii.hubCard),
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// One choice of [values], as wide as the column; with large text the
/// segments go one under the other when they are more than two. The tick of
/// the chosen one goes when a label would not fit on one line with it: the
/// filled segment still tells it.
class SettingsSegments<T extends Object> extends StatelessWidget {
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
    final stacked =
        values.length > 2 &&
        MediaQuery.textScalerOf(context).scale(1) > AppTextScale.hubMax;
    return LayoutBuilder(
      builder: (context, constraints) => SegmentedButton<T>(
        showSelectedIcon:
            stacked || _labelsFitWithTick(context, constraints.maxWidth),
        // Vertical ones would be as tall as the page.
        expandedInsets: stacked ? null : EdgeInsets.zero,
        direction: stacked ? Axis.vertical : Axis.horizontal,
        style: stacked
            ? SegmentedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.choiceRow),
                ),
              )
            : null,
        segments: [
          for (final value in values)
            ButtonSegment(value: value, label: Text(labelOf(value))),
        ],
        selected: {selected},
        onSelectionChanged: (selection) => onSelected(selection.single),
      ),
    );
  }

  /// Room a segment of Material takes around its label with the tick: the
  /// padding, the icon and the gap, and the border.
  static const double _tickRoom = 12 + 16 + 18 + 8 + 2;

  bool _labelsFitWithTick(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge;
    final room = width / values.length - _tickRoom;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      return values.every((value) {
        painter
          ..text = TextSpan(text: labelOf(value), style: style)
          ..layout();
        return painter.width <= room;
      });
    } finally {
      painter.dispose();
    }
  }
}

/// A card of settings rows, as in the lists of I1, I2, I9 and I12: the rows
/// one under the other, with a line between them.
class SettingsCard extends StatelessWidget {
  const new({required this.children, this.indent = dividerIndent, super.key});

  final List<Widget> children;

  /// Start of the line between two rows, past the icon: [dividerIndent],
  /// or [avatarDividerIndent] past the photos of the members.
  final double indent;

  /// Start of the line between two rows, past the icon.
  static const dividerIndent = 40.0;

  /// Start of the line between two rows, past a photo of 40.
  static const avatarDividerIndent = 56.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: AppSpacing.md + indent,
                  endIndent: AppSpacing.md,
                  color: scheme.outlineVariant,
                ),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

/// A row of a [SettingsCard]: the [leading] icon (or a picture), the
/// [title] with its [subtitle], and the [trailing] icon, the arrow by
/// default. Without [onTap] it reads only, without the arrow.
class SettingsTile extends StatelessWidget {
  const new({
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.note,
    this.trailing,
    this.onTap,
    this.strongTitle = false,
    this.minHeight = AppSizes.listRowMinHeight,
    super.key,
  });

  final IconData? icon;

  /// In place of [icon]: a picture, such as the photo of the account.
  final Widget? leading;

  final String title;
  final String? subtitle;

  /// A third line, smaller and fainter: "La data di inizio non si può
  /// cambiare.".
  final String? note;

  /// On the right: the arrow without it, when the row opens something.
  final Widget? trailing;

  final VoidCallback? onTap;

  /// The title in a medium weight: the row of the account in I1.
  final bool strongTitle;

  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final icon = this.icon;
    final leading =
        this.leading ??
        (icon == null
            ? null
            : Icon(icon, size: AppSizes.icon, color: scheme.primary));
    final trailing =
        this.trailing ??
        (onTap == null
            ? null
            : Icon(
                Symbols.chevron_right_rounded,
                size: AppSizes.iconSmall,
                color: context.appColors.testoTerziario,
              ));
    final subtitle = this.subtitle;
    final note = this.note;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            spacing: AppSpacing.md,
            children: [
              ?leading,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: strongTitle ? FontWeight.w500 : null,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    if (note != null)
                      Text(
                        note,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w400,
                          color: context.appColors.testoTerziario,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// A row of a [SettingsCard] with a switch on the right; the whole row
/// toggles it. Without [onChanged] the switch is off and the row does not
/// react.
class SettingsSwitchTile extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return MergeSemantics(
      child: SettingsTile(
        icon: icon,
        title: title,
        subtitle: subtitle,
        minHeight: 80,
        onTap: onChanged == null ? null : () => onChanged(!value),
        trailing: Switch(value: value, onChanged: onChanged),
      ),
    );
  }
}

/// A dialog with one text field, as "Nome" of I2 and "Nome della casa" of
/// I4: the field with [initial], then "Annulla" and "Salva". It pops the
/// text without the spaces around it, 1 to [maxLength] characters; empty,
/// it says [emptyError] and stays.
class SettingsTextDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.initial,
    required this.help,
    required this.maxLength,
    required this.emptyError,
    this.capitalization = TextCapitalization.sentences,
    super.key,
  });

  final String title;
  final String initial;
  final String help;
  final int maxLength;
  final String emptyError;
  final TextCapitalization capitalization;

  @override
  State<SettingsTextDialog> createState() => _SettingsTextDialogState();
}

class _SettingsTextDialogState extends State<SettingsTextDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = widget.emptyError);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: widget.maxLength,
      textCapitalization: widget.capitalization,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _save(),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      decoration: InputDecoration(
        labelText: widget.title,
        helperText: widget.help,
        helperMaxLines: 2,
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      TextButton(onPressed: _save, child: const Text('Salva')),
    ],
  );
}

/// The row that adds something, last in its card ("Invita un membro" of
/// I4, "Aggiungi un animale" of I4.1): the icon on a round tint, the label
/// in the primary colour. With a [reason] it is off and says why under the
/// label.
class SettingsActionRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.onTap,
    this.reason,
    super.key,
  });

  final IconData icon;
  final String label;
  final String? reason;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reason = this.reason;
    final off = reason != null;
    final color = off ? scheme.onSurface : scheme.primary;
    return Opacity(
      opacity: off ? 0.38 : 1,
      child: InkWell(
        onTap: off ? null : onTap,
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
              spacing: AppSpacing.md,
              children: [
                Container(
                  width: AppSizes.listAvatar,
                  height: AppSizes.listAvatar,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: AppSizes.iconSmall + 2, color: color),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (reason != null)
                        Text(
                          reason,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: color,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
