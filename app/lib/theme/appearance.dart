import 'package:homemade/features/settings/preferences.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'appearance.g.dart';

/// Palette and theme chosen by the user (section 1 of
/// `docs/spec/stile.md`).
@immutable
class Appearance {
  const new({
    this.palette = AppPalette.teal,
    this.themeMode = ThemeMode.system,
  });

  final AppPalette palette;

  /// Automatico ([ThemeMode.system]), Chiaro or Scuro.
  final ThemeMode themeMode;

  Appearance copyWith({AppPalette? palette, ThemeMode? themeMode}) =>
      Appearance(
        palette: palette ?? this.palette,
        themeMode: themeMode ?? this.themeMode,
      );

  @override
  bool operator ==(Object other) =>
      other is Appearance &&
      other.palette == palette &&
      other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(palette, themeMode);
}

/// Italian names of the theme modes.
extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
    ThemeMode.system => 'Automatico',
    ThemeMode.light => 'Chiaro',
    ThemeMode.dark => 'Scuro',
  };
}

/// The appearance of the whole app: Teal and Automatico until the user
/// chooses otherwise.
///
/// A choice is saved with the preferences of the account; a preview stays
/// in memory, for the component catalog.
@Riverpod(keepAlive: true)
class AppearanceController extends _$AppearanceController {
  @override
  Appearance build() {
    final store = ref.watch(preferencesStoreProvider);
    var saved = _of(store.value);
    void follow() {
      final next = _of(store.value);
      if (next == saved) return;
      state = saved = next;
    }

    store.addListener(follow);
    ref.onDispose(() => store.removeListener(follow));
    return saved;
  }

  static Appearance _of(Preferences preferences) => Appearance(
    palette: preferences.palette,
    themeMode: preferences.themeMode,
  );

  void choosePalette(AppPalette palette) {
    ref.read(preferencesStoreProvider).choosePalette(palette);
    previewPalette(palette);
  }

  void chooseThemeMode(ThemeMode themeMode) {
    ref.read(preferencesStoreProvider).chooseThemeMode(themeMode);
    previewThemeMode(themeMode);
  }

  /// Shows [palette] without saving it.
  void previewPalette(AppPalette palette) {
    state = state.copyWith(palette: palette);
  }

  /// Shows [themeMode] without saving it.
  void previewThemeMode(ThemeMode themeMode) {
    state = state.copyWith(themeMode: themeMode);
  }
}
