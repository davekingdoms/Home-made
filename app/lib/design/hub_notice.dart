import 'dart:math' as math;

import 'package:homemade/design/fitted_line.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// What a notice of the hub is about. Its icon and the name the screen
/// reader says first: the colour is never the only signal.
enum HubNoticeKind {
  syncFailed('Errore', Symbols.error_rounded),
  consentExpired('Errore', Symbols.error_rounded),
  screenLock('Avviso', Symbols.lock_rounded),
  consentExpiring('Avviso', Symbols.event_upcoming_rounded),
  appRelease('Avviso', Symbols.system_update_rounded);

  new(this.label, this.icon);

  /// Italian name, read before the title.
  final String label;

  final IconData icon;

  bool get _isError => this == syncFailed || this == consentExpired;
}

/// A notice of the hub, ready to show.
@immutable
class HubNoticeData {
  const new({
    required this.kind,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
  }) : assert(
         (actionLabel == null) == (onAction == null),
         'The action needs both its label and its callback',
       );

  final HubNoticeKind kind;
  final String title;
  final String subtitle;

  /// Opens the screen of the problem.
  final VoidCallback? onTap;

  final String? actionLabel;
  final VoidCallback? onAction;

  /// Hides the notice: the "×" at its end, only for what is not a problem.
  final VoidCallback? onDismiss;
}

/// A notice of the hub (`docs/spec/hub.md`): icon, title, subtitle and an
/// optional pill or "×". A tap on the pill is its action, anywhere else the
/// one of the notice.
///
/// In the hub each text takes one line ([FittedLine]) and the height depends
/// on the size of the text only ([heightOf]); [expanded], in the sheet, the
/// texts wrap.
class HubNotice extends StatelessWidget {
  const new(this.notice, {this.expanded = false, super.key});

  final HubNoticeData notice;
  final bool expanded;

  static const double _minHeight = 64;
  static const double _verticalPadding = 10;
  static const double _startPadding = 16;
  static const double _endPadding = 10;
  static const double _iconSize = 22;
  static const double _textGap = 1;

  /// Height in the hub, with the text size of [context].
  static double heightOf(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final texts =
        lineHeightOf(context, textTheme.titleSmall!) +
        _textGap +
        lineHeightOf(context, textTheme.bodySmall!);
    return math.max(_minHeight, (2 * _verticalPadding + texts).ceilToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final kind = notice.kind;
    final actionLabel = notice.actionLabel;
    final titleStyle = theme.textTheme.titleSmall!.copyWith(
      color: scheme.onSurface,
    );
    final subtitleStyle = theme.textTheme.bodySmall!.copyWith(
      color: scheme.onSurfaceVariant,
    );
    Widget line(String text, TextStyle style) =>
        expanded ? Text(text, style: style) : FittedLine(text, style: style);

    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: expanded ? _minHeight : heightOf(context),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Under the texts and the pill, which is a button of its own.
          Positioned.fill(
            child: Pressable(
              onTap: notice.onTap,
              color: scheme.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.card),
              ),
              semanticLabel:
                  '${kind.label}, ${notice.title}, ${notice.subtitle}',
              child: const SizedBox.expand(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(
              left: _startPadding,
              right: _endPadding,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                Expanded(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: _verticalPadding,
                        ),
                        child: Row(
                          spacing: AppSpacing.sm,
                          children: [
                            Icon(
                              kind.icon,
                              size: _iconSize,
                              color: switch (kind) {
                                HubNoticeKind.appRelease => scheme.primary,
                                _ when kind._isError => scheme.error,
                                _ => context.appColors.avviso,
                              },
                            ),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: _textGap,
                                children: [
                                  line(notice.title, titleStyle),
                                  line(notice.subtitle, subtitleStyle),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (actionLabel != null)
                  // 44 high, with a touch target of 48.
                  FilledButton(
                    style: context.buttonStyles.compact.copyWith(
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    onPressed: notice.onAction,
                    child: Text(actionLabel),
                  ),
                if (notice.onDismiss case final onDismiss?)
                  IconButton(
                    tooltip: 'Nascondi',
                    onPressed: onDismiss,
                    icon: const Icon(Symbols.close_rounded),
                    color: scheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The notices of the hub, the most important first: up to [maxVisible],
/// and "+N" for the others.
class HubNotices extends StatelessWidget {
  const new({
    required this.notices,
    required this.maxVisible,
    this.onShowAll,
    super.key,
  });

  final List<HubNoticeData> notices;
  final int maxVisible;

  /// Opens the sheet with all the notices.
  final VoidCallback? onShowAll;

  static const double _gap = AppSpacing.xs;

  /// Height of the zone with [count] notices; zero without any.
  static double heightOf(
    BuildContext context, {
    required int count,
    required int maxVisible,
  }) {
    final rows = math.min(count, maxVisible);
    return rows == 0 ? 0 : rows * (HubNotice.heightOf(context) + _gap) - _gap;
  }

  @override
  Widget build(BuildContext context) {
    final visible = notices.take(maxVisible).toList();
    final others = notices.length - visible.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        for (final (index, notice) in visible.indexed)
          if (others > 0 && index == visible.length - 1)
            Row(
              spacing: _gap,
              children: [
                Expanded(child: HubNotice(notice)),
                HubMoreNotices(count: others, onTap: onShowAll),
              ],
            )
          else
            HubNotice(notice),
      ],
    );
  }
}

/// The round "+N" of the notices that do not fit.
class HubMoreNotices extends StatelessWidget {
  const new({required this.count, this.onTap, super.key});

  final int count;
  final VoidCallback? onTap;

  String get _label => count == 1 ? 'Altro 1 avviso' : 'Altri $count avvisi';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Tooltip(
      message: _label,
      // The button says it already.
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: AppSizes.minTouchTarget,
        child: Pressable(
          onTap: onTap,
          shape: const CircleBorder(),
          color: scheme.surfaceContainerHigh,
          semanticLabel: _label,
          child: Center(
            child: Text(
              '+$count',
              maxLines: 1,
              style: withWeight(
                theme.textTheme.titleSmall!,
                FontWeight.w600,
              ).copyWith(color: scheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}
