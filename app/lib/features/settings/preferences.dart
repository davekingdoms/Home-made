import 'package:flutter/foundation.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

/// Keys of `preferences` the app knows (`docs/spec/schema.md`).
abstract final class PreferenceKeys {
  static const hubLabels = 'hub.labels';
  static const palette = 'appearance.palette';
  static const theme = 'appearance.theme';

  static const List<String> all = [hubLabels, palette, theme];
}

/// The preferences of the user. An unknown or missing value is the default
/// one.
@immutable
class Preferences {
  const new({
    this.hubLabels = HubHouseLabels.icons,
    this.palette = AppPalette.teal,
    this.themeMode = ThemeMode.system,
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
    );
  }

  /// How the rooms of the house of the hub are labelled.
  final HubHouseLabels hubLabels;

  final AppPalette palette;
  final ThemeMode themeMode;

  @override
  bool operator ==(Object other) =>
      other is Preferences &&
      other.hubLabels == hubLabels &&
      other.palette == palette &&
      other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(hubLabels, palette, themeMode);
}
