import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The bar of the multiple selection (`docs/spec/stile.md`, section 8;
/// `docs/spec/movimenti.md`, D1.8), in place of the top bar: "✕" ends the
/// selection, "N selezionati", "Tutti" chooses every row of the list.
class SelectionBar extends StatelessWidget {
  const new({
    required this.count,
    required this.onClose,
    required this.onAll,
    super.key,
  });

  final int count;
  final VoidCallback? onClose;

  /// Null while the rows cannot be chosen.
  final VoidCallback? onAll;

  /// "3 selezionati", "1 selezionato".
  static String title(int count) =>
      count == 1 ? '1 selezionato' : '$count selezionati';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: SizedBox(
        height: AppSizes.topBarHeight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xxs,
            0,
            AppSpacing.xs,
            0,
          ),
          child: Row(
            spacing: AppSpacing.xxs,
            children: [
              IconButton(
                tooltip: 'Annulla la selezione',
                onPressed: onClose,
                icon: const Icon(Symbols.close_rounded),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    title(count),
                    style: theme.textTheme.titleLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              TextButton(onPressed: onAll, child: const Text('Tutti')),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bottom of the multiple selection, in place of the navigation bar:
/// "Classifica N movimenti", and under it a [note] such as "Seleziona solo
/// uscite o solo entrate".
class SelectionActionBar extends StatelessWidget {
  const new({
    required this.label,
    required this.onPressed,
    this.note,
    super.key,
  });

  final String label;

  /// Null when the rows chosen cannot be classified together.
  final VoidCallback? onPressed;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
                ),
                onPressed: onPressed,
                icon: const Icon(Symbols.category_rounded),
                label: Text(label),
              ),
              if (note case final note?)
                Text(
                  note,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The total row of Transactions (`docs/spec/movimenti.md`, D1.7): "Tua
/// quota: 812,00 €" and, on the right, "24 movimenti"; under it when
/// [stacked], for the longer "Totale 412,00 € · Tua quota 206,00 €".
class TotalRow extends StatelessWidget {
  const new({
    required this.label,
    required this.count,
    this.stacked = false,
    super.key,
  });

  final String label;
  final String count;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final amount = Text(label, style: theme.textTheme.titleMedium?.amount);
    final number = Text(
      count,
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [amount, number],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: AppSpacing.sm,
                  children: [
                    Expanded(child: amount),
                    number,
                  ],
                ),
        ),
      ),
    );
  }
}
