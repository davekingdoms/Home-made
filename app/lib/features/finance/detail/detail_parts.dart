import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// [style] at weight 400: the values on the right of the entries.
TextStyle? _regular(TextStyle? style) =>
    style == null ? null : withWeight(style, FontWeight.w400);

/// Opens a sheet of E1 (E2, E3, E5, the tags): from the bottom, without a
/// route, as wide as the theme allows (640 dp at most).
Future<T?> showDetailSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool fullHeight = false,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (context) => fullHeight
      ? SizedBox(
          // A strip of the screen stays visible above the sheet.
          height: MediaQuery.sizeOf(context).height - AppSpacing.xl,
          child: builder(context),
        )
      : builder(context),
);

/// The title of a sheet with the line it acts on under it.
class SheetTitle extends StatelessWidget {
  const new(this.title, {this.subtitle, super.key});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleLarge),
          ),
          if (subtitle case final subtitle?)
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// Why a sheet did not save, in `error` with the icon.
class SheetError extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: AppSpacing.xs,
        children: [
          Icon(Symbols.error_rounded, size: AppSizes.iconSmall, color: color),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Entries one under the other with 2 between them, in a group with radius
/// 20 (the lists of E1 and of the sheets).
class EntryGroup extends StatelessWidget {
  const new({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadii.inner),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: children,
    ),
  );
}

/// An entry of a line in E1: icon, title, the value on the right and the
/// arrow; without [onTap] it reads only.
class DetailEntry extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.value,
    this.onTap,
    this.strongValue = false,
    this.disabledNote,
    this.text,
    super.key,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback? onTap;

  /// The value in `onSurface`: a choice still to save.
  final bool strongValue;

  /// Why the entry is off, under its title: "Serve la connessione".
  final String? disabledNote;

  /// A longer text under the title, whole: the note of a line.
  final String? text;

  /// Height of an entry at least.
  static const minHeight = 56.0;

  /// Widest value on the right.
  static const valueWidth = 170.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              6,
              AppSpacing.sm,
              6,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                Icon(icon, size: 22, color: variant),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      if (text case final text?)
                        Text(text, style: theme.textTheme.bodyMedium),
                      if (disabledNote case final note?)
                        Text(
                          note,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: variant,
                          ),
                        ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: valueWidth),
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: _regular(theme.textTheme.labelLarge)?.copyWith(
                      color: strongValue ? scheme.onSurface : variant,
                    ),
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Symbols.chevron_right_rounded,
                    size: 22,
                    color: context.appColors.testoTerziario,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A switch of a line in E1: "Detraibile 730", "Fuori dal bilancio".
class DetailSwitch extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.note,
    super.key,
  });

  final IconData icon;
  final String title;

  /// A line under the title: what the switch acts on, or why it is off.
  final String? note;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            spacing: AppSpacing.sm,
            children: [
              Icon(icon, size: 22, color: scheme.onSurfaceVariant),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      if (note case final note?)
                        Text(
                          note,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small label of E1, under the amount: "Da classificare", "730",
/// "Non salvato".
class DetailLabel extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    this.error = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = error ? scheme.error : scheme.onSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.xxs,
          10,
          AppSpacing.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.xxs,
          children: [
            Icon(icon, size: 14, color: color),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
