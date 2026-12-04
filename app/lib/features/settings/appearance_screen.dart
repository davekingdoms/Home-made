import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/palette_radio_tile.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Appearance (I3, `docs/spec/stile.md` and `docs/spec/hub.md`): the
/// palette and the theme of the whole app, and the labels of the house of
/// the hub, for this user only.
class AppearanceScreen extends ConsumerWidget {
  const new({super.key});

  static const String themeNote =
      "Palette e tema valgono in tutta l'app. Ognuno sceglie i propri: gli "
      'altri membri possono usarne altri. Automatico segue il tema del '
      "dispositivo. La casa dell'hub resta notturna anche nel tema chiaro.";

  static const String labelsNote =
      'Le sezioni da mostrare in basso si sceglieranno qui quando ce ne sarà '
      'più di una. Ogni stanza si accende quando arriva la sua sezione.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceControllerProvider);
    final controller = ref.read(appearanceControllerProvider.notifier);
    final labels = ref.watch(hubLabelsProvider);
    return SettingsPage(
      title: screenByCode('I3').title,
      children: [
        _Preview(labels: labels),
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
        const SettingsNote(themeNote),
        const SettingsGroupTitle('Etichette nella casa'),
        SettingsSegments(
          values: HubHouseLabels.values,
          labelOf: (value) => switch (value) {
            HubHouseLabels.icons => 'Icone',
            HubHouseLabels.text => 'Testo',
          },
          selected: labels,
          onSelected: ref.read(hubLabelsProvider.notifier).choose,
        ),
        const SettingsNote(labelsNote),
      ],
    );
  }
}

/// The hub in small, in the chosen palette, theme and labels: the house, a
/// bar for the notice, the sections.
class _Preview extends StatelessWidget {
  const new({required this.labels});

  final HubHouseLabels labels;

  static const double _height = 230;
  static const double _gap = 6;
  static const double _barHeight = 20;
  static const double _tilesHeight = 66;
  static const double _cardRadius = 14;
  static const Size _houseSize = Size(358, 300);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget block(Color color, ShapeBorder shape, {Widget? child}) =>
        DecoratedBox(
          decoration: ShapeDecoration(color: color, shape: shape),
          child: child ?? const SizedBox.expand(),
        );
    return SettingsPreview(
      height: _height,
      padding: AppSpacing.sm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          // Drawn at its size and reduced: under 180 dp it would not draw.
          Expanded(
            child: FittedBox(
              child: SizedBox.fromSize(
                size: _houseSize,
                child: HubHouse(unclassified: 8, labels: labels),
              ),
            ),
          ),
          SizedBox(
            height: _barHeight,
            child: block(scheme.surfaceContainerHigh, const StadiumBorder()),
          ),
          SizedBox(
            height: _tilesHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                Expanded(
                  flex: 2,
                  child: block(
                    scheme.primaryContainer,
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(_cardRadius),
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 10),
                        child: Text(
                          'Finanze',
                          style: withWeight(
                            theme.textTheme.labelMedium!,
                            FontWeight.w600,
                          ).copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    spacing: _gap,
                    children: [
                      // The cookie and the pill.
                      Expanded(
                        child: block(
                          scheme.tertiary,
                          const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(
                              Radius.circular(AppRadii.textField),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: block(
                          scheme.surfaceContainerHigh,
                          const StadiumBorder(),
                        ),
                      ),
                    ],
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
