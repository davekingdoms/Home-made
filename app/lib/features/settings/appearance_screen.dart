import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/palette_radio_tile.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Appearance (I3, `docs/spec/stile.md`): the palette and the theme of the
/// whole app, for this user only.
class AppearanceScreen extends ConsumerWidget {
  const new({super.key});

  static const String note =
      "Palette e tema valgono in tutta l'app. Ognuno sceglie i propri: gli "
      'altri membri possono usarne altri. Automatico segue il tema del '
      "dispositivo. La casa dell'hub resta notturna anche nel tema chiaro.";

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceControllerProvider);
    final controller = ref.read(appearanceControllerProvider.notifier);
    return SettingsPage(
      title: screenByCode('I3').title,
      children: [
        const _Preview(),
        const SettingsGroupTitle('Palette'),
        RadioGroup<AppPalette>(
          groupValue: appearance.palette,
          onChanged: (palette) {
            if (palette != null) controller.choosePalette(palette);
          },
          child: Column(
            spacing: AppSpacing.xs,
            children: [
              for (final palette in AppPalette.values)
                PaletteRadioTile(
                  key: ValueKey('palette-${palette.name}'),
                  palette: palette,
                  description: switch (palette) {
                    AppPalette.teal => 'Turchese, la base',
                    AppPalette.dollari => 'Verde banconota',
                    AppPalette.mauriziani => 'Viola',
                  },
                ),
            ],
          ),
        ),
        const SettingsGroupTitle('Tema'),
        SettingsSegments(
          values: ThemeMode.values,
          labelOf: (mode) => mode.label,
          selected: appearance.themeMode,
          onSelected: controller.chooseThemeMode,
        ),
        const SettingsNote(note),
      ],
    );
  }
}

/// The sections of the hub in small, with invented numbers.
class _Preview extends StatelessWidget {
  const new();

  static const double _cell = 64;
  static const double _amountSize = 20;
  static const _band = HighlightBand(
    offset: Offset(90, -60),
    size: Size(56, 220),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final colors = context.appColors;
    return SettingsPreview(
      height: 2 * (_cell + AppSpacing.hubGridCardPadding) + AppSpacing.xs,
      padding: AppSpacing.hubGridCardPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xs,
        children: [
          Expanded(
            flex: 2,
            child: HighlightCard(
              radius: AppRadii.choiceRow,
              padding: const EdgeInsets.all(AppSpacing.hubGridCardPadding),
              band: _band,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Finanze',
                    style: textTheme.titleSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Le tue spese di novembre',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.suPrimarioTenue,
                        ),
                      ),
                      Text(
                        const Money(155330).format(),
                        maxLines: 1,
                        style:
                            withWeight(
                              textTheme.titleLarge!.amount,
                              FontWeight.w600,
                            ).copyWith(
                              fontSize: _amountSize,
                              color: scheme.onPrimaryContainer,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.xs,
              children: [
                const Center(
                  child: CookieCounter(
                    count: 8,
                    semanticLabel: '',
                    size: _cell,
                  ),
                ),
                Expanded(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: scheme.surfaceContainerHigh,
                      shape: const StadiumBorder(),
                    ),
                    child: Center(
                      child: Text(
                        const Money(-4730).format(sign: MoneySign.always),
                        maxLines: 1,
                        style: withWeight(
                          textTheme.bodySmall!.amount,
                          FontWeight.w600,
                        ).copyWith(color: colors.debito),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
