import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/palette_radio_tile.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/hub/pets_section.dart';
import 'package:homemade/features/hub/sky/hub_sky.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/settings/location_settings_screen.dart';
import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/appearance.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Title of the choice of the chart of the Analysis.
const categoryChartTitle = 'Grafico delle categorie';

/// Appearance (I3, `docs/spec/stile.md` and `docs/spec/hub.md`): the
/// palette and the theme of the whole app, and the labels of the house of
/// the hub and the chart of the Analysis, for this user only; the sky of the
/// house, for this device.
class AppearanceScreen extends ConsumerWidget {
  const new({super.key});

  static const String themeNote =
      "Palette e tema valgono in tutta l'app. Ognuno sceglie i propri: gli "
      'altri membri possono usarne altri. Automatico segue il tema del '
      "dispositivo. La casa dell'hub non segue il tema: ha il cielo dell'ora "
      'e del meteo, o la notte senza Cielo e meteo.';

  static const String skyNote =
      "Il cielo della casa segue l'ora e il meteo del luogo scelto. Il luogo "
      'resta su questo dispositivo: per il meteo arriva al server solo '
      'approssimato (circa 10 km), senza essere salvato.';

  static const String labelsNote =
      'Le sezioni da mostrare in basso si sceglieranno qui quando ce ne sarà '
      'più di una. Ogni stanza si accende quando arriva la sua sezione.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceControllerProvider);
    final controller = ref.read(appearanceControllerProvider.notifier);
    final labels = ref.watch(hubLabelsProvider);
    final gate = ref.watch(startupGateProvider);
    final preferences = ref.watch(preferencesStoreProvider);
    return SettingsPage(
      title: screenByCode('I3').title,
      children: [
        _Preview(
          labels: labels,
          time: ref.watch(hubSkyProvider),
          weather: ref.watch(hubWeatherProvider),
          kennelOpen: ref.watch(hubHasPetsProvider),
        ),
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
                    AppPalette.brescia => 'Bordeaux',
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
        const SettingsGroupTitle('Cielo'),
        ListenableBuilder(
          listenable: gate,
          builder: (context, _) => SettingsCard(
            children: [
              SettingsSwitchTile(
                icon: Symbols.partly_cloudy_day_rounded,
                title: skySwitchLabel,
                value: gate.skyOn,
                onChanged: (on) => unawaited(_switchSky(context, ref, on: on)),
              ),
              SettingsTile(
                icon: Symbols.location_on_rounded,
                title: screenByCode(locationSettingsCode).title,
                subtitle: locationChoiceLabel(gate.locationChoice),
                onTap: () => unawaited(_openLocation(context, ref)),
              ),
            ],
          ),
        ),
        const SettingsNote(skyNote),
        const SettingsGroupTitle('Analisi'),
        ListenableBuilder(
          listenable: preferences,
          builder: (context, _) => SettingsCard(
            children: [
              SettingsTile(
                icon: Symbols.bar_chart_rounded,
                title: categoryChartTitle,
                subtitle: preferences.value.categoryChart.title,
                onTap: () => unawaited(_chooseChart(context, preferences)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// On without a place opens Posizione, where a choice turns it on.
  Future<void> _switchSky(
    BuildContext context,
    WidgetRef ref, {
    required bool on,
  }) async {
    final gate = ref.read(startupGateProvider);
    final sky = ref.read(hubSkyProvider.notifier);
    final kind = gate.locationChoice?.kind;
    if (on &&
        kind != LocationChoiceKind.device &&
        kind != LocationChoiceKind.city) {
      await _openLocation(context, ref);
      return;
    }
    await gate.chooseSky(on: on);
    await sky.refresh();
  }

  Future<void> _chooseChart(
    BuildContext context,
    PreferencesStore preferences,
  ) async {
    final chosen = await showDetailSheet<CategoryChartKind>(
      context,
      (context) => CategoryChartSheet(preferences.value.categoryChart),
    );
    if (chosen != null) preferences.chooseCategoryChart(chosen);
  }

  Future<void> _openLocation(BuildContext context, WidgetRef ref) async {
    final sky = ref.read(hubSkyProvider.notifier);
    await context.push(locationSettingsPath);
    // The preview shows the sky of the new choice.
    await sky.refresh();
  }
}

/// The sheet "Grafico delle categorie" (`docs/spec/analisi.md`, G1.4): it
/// pops the one chosen, at once.
class CategoryChartSheet extends StatelessWidget {
  const new(this.selected, {super.key});

  final CategoryChartKind selected;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHigh;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            const SheetTitle(categoryChartTitle),
            RadioGroup<CategoryChartKind>(
              groupValue: selected,
              onChanged: (kind) => Navigator.of(context).pop(kind ?? selected),
              child: EntryGroup(
                children: [
                  for (final kind in CategoryChartKind.values)
                    Material(
                      color: color,
                      child: RadioListTile<CategoryChartKind>(
                        value: kind,
                        // The one chosen closes the sheet too.
                        toggleable: true,
                        controlAffinity: ListTileControlAffinity.trailing,
                        contentPadding: const EdgeInsets.only(
                          left: AppSpacing.md,
                          right: AppSpacing.xs,
                        ),
                        title: Text(kind.title),
                        subtitle: Text(kind.description),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The hub in small, in the chosen palette, theme and labels: the house
/// under the sky of the hub, a bar for the notice, the sections.
class _Preview extends StatelessWidget {
  const new({
    required this.labels,
    required this.time,
    required this.weather,
    required this.kennelOpen,
  });

  final HubHouseLabels labels;
  final CasaTime time;
  final CasaWeather weather;

  /// With the section Animali there is no tape in front of the kennel.
  final bool kennelOpen;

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
                child: HubHouse(
                  unclassified: 8,
                  labels: labels,
                  time: time,
                  weather: weather,
                  kennelOpen: kennelOpen,
                ),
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
