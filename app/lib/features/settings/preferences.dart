import 'package:flutter/foundation.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

/// What the user can turn off in I11 (`docs/spec/notifiche.md`): one switch
/// for the account and one channel of Android each, with the same name.
enum NotificationGroup {
  movements(
    'Nuovi movimenti',
    'Quando gli aggiornamenti automatici ne trovano',
  ),
  shared(
    'Spese condivise',
    'Quando ti aggiungono, ti tolgono o cambiano la tua quota',
  ),
  month('Riassunto del mese', 'Il 1°, quando il mese è chiuso'),
  spending(
    'Categoria sopra il solito',
    'Al massimo una volta al mese per categoria',
  ),
  settlements(
    'Conguagli e saldo iniziale',
    'Pagamenti segnati, ricevuti, modificati o eliminati',
  ),
  banks('Banche', 'Consenso in scadenza o scaduto'),
  household(
    'Casa e membri',
    'Ingressi, uscite, quote predefinite e nome della casa',
  ),
  categories('Categorie e tag', 'Modifiche a quelli condivisi'),
  pets(
    'Animali',
    'Vaccini, visite e promemoria in arrivo',
    feature: DevelopmentFeature.pets,
  ),
  updates("Aggiornamenti dell'app", "Quando c'è una versione da installare");

  new(this.title, this.description, {this.feature});

  final String title;
  final String description;

  /// The feature still being built it belongs to: without it, it does not
  /// show.
  final DevelopmentFeature? feature;

  /// The groups to show with the features [on].
  static List<NotificationGroup> shown(Set<DevelopmentFeature> on) => [
    for (final group in values)
      if (group.feature == null || on.contains(group.feature)) group,
  ];

  /// Key in `preferences`: `off` or `on`; on without it.
  String get key => 'notifications.$name';
}

/// How the Analysis draws the categories (`docs/spec/analisi.md`, G1.4).
enum CategoryChartKind {
  bars('Barre', 'Con gli importi'),
  donutPercent('Ciambella con percentuali', 'Quanto pesa ogni categoria'),
  donutAmount('Ciambella con importi', 'Quanto hai speso in ogni categoria');

  new(this.title, this.description);

  final String title;
  final String description;

  bool get isDonut => this != bars;
}

/// Keys of `preferences` the app knows (`docs/spec/schema.md`).
abstract final class PreferenceKeys {
  static const hubLabels = 'hub.labels';
  static const palette = 'appearance.palette';
  static const theme = 'appearance.theme';
  static const categoryChart = 'analysis.category_chart';

  /// The items of "Per iniziare" of the Summary hidden with "×", separated
  /// by commas: `bank`, `cash` (`docs/spec/riepilogo-saldi.md`, C1.3).
  static const onboardingDismissed = 'finance.onboarding_dismissed';

  static final List<String> all = [
    hubLabels,
    palette,
    theme,
    categoryChart,
    onboardingDismissed,
    for (final group in NotificationGroup.values) group.key,
  ];
}

/// The preferences of the user. An unknown or missing value is the default
/// one.
@immutable
class Preferences {
  const new({
    this.hubLabels = HubHouseLabels.icons,
    this.palette = AppPalette.teal,
    this.themeMode = ThemeMode.system,
    this.categoryChart = CategoryChartKind.bars,
    this.onboardingDismissed = const {},
    this.notificationsOff = const {},
  });

  /// Reads [values], an object of `preferences`.
  factory fromValues(Map<String, Object?> values) {
    T read<T extends Enum>(String key, List<T> options, T fallback) =>
        options.firstWhere(
          (option) => option.name == values[key],
          orElse: () => fallback,
        );
    return Preferences(
      hubLabels: read(
        PreferenceKeys.hubLabels,
        HubHouseLabels.values,
        HubHouseLabels.icons,
      ),
      palette: read(PreferenceKeys.palette, AppPalette.values, AppPalette.teal),
      themeMode: read(PreferenceKeys.theme, ThemeMode.values, ThemeMode.system),
      categoryChart: read(
        PreferenceKeys.categoryChart,
        CategoryChartKind.values,
        CategoryChartKind.bars,
      ),
      onboardingDismissed: switch (values[PreferenceKeys.onboardingDismissed]) {
        final String items => {
          for (final item in items.split(','))
            if (item.isNotEmpty) item,
        },
        _ => const {},
      },
      notificationsOff: {
        for (final group in NotificationGroup.values)
          if (values[group.key] == 'off') group,
      },
    );
  }

  /// How the rooms of the house of the hub are labelled.
  final HubHouseLabels hubLabels;

  final AppPalette palette;
  final ThemeMode themeMode;
  final CategoryChartKind categoryChart;

  /// The items of "Per iniziare" hidden by the user.
  final Set<String> onboardingDismissed;

  /// The notifications turned off by the user.
  final Set<NotificationGroup> notificationsOff;

  @override
  bool operator ==(Object other) =>
      other is Preferences &&
      other.hubLabels == hubLabels &&
      other.palette == palette &&
      other.themeMode == themeMode &&
      other.categoryChart == categoryChart &&
      setEquals(other.onboardingDismissed, onboardingDismissed) &&
      setEquals(other.notificationsOff, notificationsOff);

  @override
  int get hashCode => Object.hash(
    hubLabels,
    palette,
    themeMode,
    categoryChart,
    Object.hashAllUnordered(onboardingDismissed),
    Object.hashAllUnordered(notificationsOff),
  );
}
