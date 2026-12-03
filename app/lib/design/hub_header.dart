import 'dart:math' as math;

import 'package:homemade/design/account_photo.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/fitted_line.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Header of the hub (`docs/spec/hub.md`): the date, the name of the
/// household, a chip when the numbers are not up to date, and the avatar,
/// which opens the settings.
///
/// Its height depends on the size of the text only ([heightOf]).
class HubHeader extends StatelessWidget {
  const new({
    required this.date,
    required this.householdName,
    required this.name,
    this.photoUrl,
    this.status,
    this.onOpenSettings,
    super.key,
  });

  /// The date, ready to show: "Sab 21 nov".
  final String date;

  /// Empty while it is not known.
  final String householdName;

  /// Name of the account, for the letter of the avatar.
  final String name;
  final String? photoUrl;

  /// Text of the chip, such as "Non aggiornato"; null without one.
  final String? status;

  final VoidCallback? onOpenSettings;

  static const String settingsLabel = 'Impostazioni e profilo';

  static const double _top = AppSpacing.xs;
  static const double _gap = AppSpacing.xxs;
  static const double _chipHeight = 28;

  /// Height of the header with the text size of [context], with the chip or
  /// without.
  static double heightOf(BuildContext context, {required bool hasStatus}) {
    final textTheme = Theme.of(context).textTheme;
    final texts =
        lineHeightOf(context, textTheme.headlineMedium!) +
        _gap +
        lineHeightOf(context, textTheme.titleMedium!) +
        (hasStatus ? 2 * _gap + _chipHeight : 0);
    return _top + math.max(AppSizes.hubAvatar, texts.ceilToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final status = this.status;
    return SizedBox(
      height: heightOf(context, hasStatus: status != null),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, _top, 4, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedLine(
                    date,
                    style: textTheme.headlineMedium!.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: _gap),
                  SizedBox(
                    height: lineHeightOf(context, textTheme.titleMedium!),
                    child: householdName.isEmpty
                        ? null
                        : FittedLine(
                            householdName,
                            style: textTheme.titleMedium!.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 2 * _gap),
                    _StatusChip(status),
                  ],
                ],
              ),
            ),
            _Avatar(name: name, photoUrl: photoUrl, onTap: onOpenSettings),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const new({required this.name, required this.photoUrl, required this.onTap});

  final String name;
  final String? photoUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: HubHeader.settingsLabel,
    // The button says it already.
    excludeFromSemantics: true,
    child: SizedBox.square(
      dimension: AppSizes.hubAvatar,
      child: Stack(
        children: [
          ExcludeSemantics(
            child: AccountPhoto(name: name, url: photoUrl),
          ),
          // Over the photo, so that its states show.
          Positioned.fill(
            child: Pressable(
              onTap: onTap,
              shape: const CookieBorder(),
              semanticLabel: HubHeader.settingsLabel,
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const new(this.text);

  final String text;

  static const double _iconSize = 16;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      height: HubHeader._chipHeight,
      padding: const EdgeInsets.only(left: 10, right: AppSpacing.sm),
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(
            Symbols.cloud_off_rounded,
            size: _iconSize,
            color: scheme.onSurfaceVariant,
          ),
          Flexible(
            child: FittedLine(
              text,
              style: theme.textTheme.labelMedium!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
