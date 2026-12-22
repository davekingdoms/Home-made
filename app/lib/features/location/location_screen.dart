import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/location_scene.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/location/city_list.dart';
import 'package:homemade/features/location/location_access.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the first phase.
const locationTitle = 'Il cielo sopra la tua casa';
const locationText =
    'Per mostrare il cielo e il meteo sopra la tua casa, Home-made usa la '
    'posizione approssimativa (circa 10 km). Resta su questo dispositivo: non '
    'viene salvata né mostrata agli altri membri.';
const allowLabel = 'Consenti';
const chooseCityLabel = 'Scegli una città';
const locationLaterText = 'Puoi cambiarlo quando vuoi dalle impostazioni.';

/// Texts of the second phase.
const cityTitle = 'Scegli una città';
const citySearchLabel = 'Cerca una città';
const clearSearchLabel = 'Cancella la ricerca';
const cityResultsLabel = 'Città trovate';
const noCityFound = 'Nessuna città trovata.';
const cityLoadFailed = 'Non è stato possibile caricare le città. Riprova.';
const retryLabel = 'Riprova';
const cityLaterText =
    'La città resta sul dispositivo. Puoi sceglierla anche più tardi dalle '
    'impostazioni.';
const skipLabel = 'Salta';

/// Location (A11, `docs/spec/accesso.md`, section 9): the last step of the
/// first start, once per device, in two phases on the same route.
///
/// "Il cielo sopra la tua casa" asks for the approximate location with
/// "Consenti", or moves to the cities with "Scegli una città". Granted (now
/// or already): the step is done. Denied, denied for good, or a failure of
/// the plugin: the phase of the cities. There a city of the list, or
/// "Salta", ends the step; back returns to the first phase without saving.
///
/// The log says only the step and its outcome: never a city nor a position.
class LocationScreen extends ConsumerStatefulWidget {
  const new({super.key});

  /// Height of "Consenti".
  static const double allowHeight = 56;

  /// Height of "Scegli una città".
  static const double chooseHeight = 52;

  /// Space above the content of the first phase.
  static const double topPadding = 64;

  /// Height of the search field.
  static const double searchHeight = 56;

  @override
  ConsumerState<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends ConsumerState<LocationScreen> {
  /// Whether the phase of the cities shows.
  bool _choosingCity = false;

  /// While the request of the system is open.
  bool _asking = false;

  /// While the choice is being saved: the router leaves the screen next.
  bool _done = false;

  Future<void> _allow() async {
    if (_asking || _done) return;
    setState(() => _asking = true);
    final result = await ref
        .read(locationAccessProvider)
        .request(onError: (code) => _log('permission failed: $code'));
    _log('permission ${result.logCode}');
    if (!mounted) return;
    setState(() => _asking = false);
    if (result.isGranted) {
      await _finish(LocationChoice.device(savedAt: _now()));
    } else {
      setState(() => _choosingCity = true);
    }
  }

  Future<void> _choose(City city) => _finish(
    LocationChoice.city(
      ChosenCity(
        id: city.id,
        name: city.name,
        detail: city.detail,
        latitude: city.latitude,
        longitude: city.longitude,
      ),
      savedAt: _now(),
    ),
  );

  Future<void> _finish(LocationChoice choice) async {
    if (_done) return;
    setState(() => _done = true);
    final outcome = choice.kind == LocationChoiceKind.device
        ? 'granted'
        : choice.kind.name;
    _log('done $outcome');
    await ref.read(startupGateProvider).chooseLocation(choice);
  }

  DateTime _now() => ref.read(wallClockProvider)();

  static void _log(String message) =>
      developer.log('location $message', name: 'location');

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_choosingCity,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _choosingCity && !_done) {
        setState(() => _choosingCity = false);
      }
    },
    child: _choosingCity
        ? CitySearchPhase(
            enabled: !_done,
            onBack: () => setState(() => _choosingCity = false),
            onChoose: (city) => unawaited(_choose(city)),
            note: cityLaterText,
            onSkip: () =>
                unawaited(_finish(LocationChoice.skipped(savedAt: _now()))),
          )
        : _AskPhase(
            asking: _asking || _done,
            onAllow: () => unawaited(_allow()),
            onChooseCity: () => setState(() => _choosingCity = true),
          ),
  );
}

/// The first phase: the scene, the title, the text and the two buttons.
class _AskPhase extends StatelessWidget {
  const new({
    required this.asking,
    required this.onAllow,
    required this.onChooseCity,
  });

  final bool asking;
  final VoidCallback onAllow;
  final VoidCallback onChooseCity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final insets = MediaQuery.paddingOf(context);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: ContentColumn.sidePadding(constraints.maxWidth, insets)
                    .copyWith(
                      top: math.max(
                        LocationScreen.topPadding,
                        insets.top + AppSpacing.md,
                      ),
                      bottom: AppSpacing.xl + insets.bottom,
                    ),
                child: ContentColumn(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LocationScene(colors: context.casaColors),
                      const SizedBox(height: AppSpacing.xl),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xxs,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: AppSpacing.xs,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                locationTitle,
                                style: theme.textTheme.headlineMedium,
                              ),
                            ),
                            Text(
                              locationText,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: AppSpacing.xl),
                      FilledButton.icon(
                        style: const ButtonStyle(
                          minimumSize: WidgetStatePropertyAll(
                            Size.fromHeight(LocationScreen.allowHeight),
                          ),
                        ),
                        onPressed: asking ? null : onAllow,
                        icon: const Icon(Symbols.near_me_rounded),
                        label: const Text(allowLabel),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton.icon(
                        style: const ButtonStyle(
                          minimumSize: WidgetStatePropertyAll(
                            Size.fromHeight(LocationScreen.chooseHeight),
                          ),
                        ),
                        onPressed: asking ? null : onChooseCity,
                        icon: const Icon(Symbols.location_city_rounded),
                        label: const Text(chooseCityLabel),
                      ),
                      const SizedBox(height: AppSpacing.sm + AppSpacing.xxs),
                      Text(
                        locationLaterText,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.appColors.testoTerziario,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The search among the cities of the list: the second phase of A11, and
/// "Scegli una città" of Posizione (I3.1).
class CitySearchPhase extends ConsumerStatefulWidget {
  const new({
    required this.enabled,
    required this.onBack,
    required this.onChoose,
    required this.note,
    this.onSkip,
    super.key,
  });

  final bool enabled;
  final VoidCallback onBack;
  final ValueChanged<City> onChoose;

  /// The text at the bottom.
  final String note;

  /// "Salta", only in A11.
  final VoidCallback? onSkip;

  @override
  ConsumerState<CitySearchPhase> createState() => _CitySearchPhaseState();
}

class _CitySearchPhaseState extends ConsumerState<CitySearchPhase> {
  final _search = TextEditingController();

  CityList? _cities;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final cities = await ref.read(citySourceProvider).load();
      if (mounted) setState(() => _cities = cities);
    } on Object catch (error) {
      developer.log(
        'location cities failed: ${error.runtimeType}',
        name: 'location',
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final insets = MediaQuery.paddingOf(context);
    return Scaffold(
      appBar: AppBar(
        // The title 56 from the edge, as in A8 and A10.
        titleSpacing: 0,
        leading: BackButton(onPressed: widget.onBack),
        title: const Text(cityTitle),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: ContentColumn.sidePadding(constraints.maxWidth, insets)
                    .copyWith(
                      top: AppSpacing.xs,
                      bottom: AppSpacing.xl + insets.bottom,
                    ),
                child: ContentColumn(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SearchField(
                        controller: _search,
                        enabled: widget.enabled,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _results(theme, scheme),
                      const Spacer(),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        widget.note,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.appColors.testoTerziario,
                        ),
                      ),
                      if (widget.onSkip case final onSkip?) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Center(
                          child: TextButton(
                            style: const ButtonStyle(
                              minimumSize: WidgetStatePropertyAll(
                                Size(
                                  AppSizes.minTouchTarget,
                                  AppSizes.minTouchTarget,
                                ),
                              ),
                              padding: WidgetStatePropertyAll(
                                EdgeInsets.symmetric(horizontal: AppSpacing.md),
                              ),
                            ),
                            onPressed: widget.enabled ? onSkip : null,
                            child: const Text(skipLabel),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results(ThemeData theme, ColorScheme scheme) {
    if (_failed) {
      return Column(
        spacing: AppSpacing.xs,
        children: [
          Text(
            cityLoadFailed,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          TextButton(
            onPressed: () => unawaited(_load()),
            child: const Text(retryLabel),
          ),
        ],
      );
    }
    final cities = _cities;
    if (cities == null) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.md),
        child: Center(
          child: SizedBox.square(
            dimension: AppSizes.icon,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final text = _search.text;
    if (searchWords(text).join().length < minSearchLength) {
      return const SizedBox.shrink();
    }
    final found = cities.search(text);
    if (found.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Text(
          noCityFound,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: cityResultsLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final city in found)
            _CityRow(
              city: city,
              onTap: widget.enabled ? () => widget.onChoose(city) : null,
            ),
        ],
      ),
    );
  }
}

/// The search field of the board: a pill 56 high in
/// `surfaceContainerHighest`, with the search icon and, with some text, the
/// button that clears it.
class _SearchField extends StatelessWidget {
  const new({required this.controller, required this.enabled});

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: LocationScreen.searchHeight),
      padding: const EdgeInsetsDirectional.only(
        start: AppSpacing.md,
        end: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(LocationScreen.searchHeight / 2),
      ),
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          Icon(Symbols.search_rounded, color: scheme.onSurfaceVariant),
          Expanded(
            // The label is for the screen reader only, as in the board.
            child: Semantics(
              label: citySearchLabel,
              child: TextField(
                controller: controller,
                enabled: enabled,
                autofocus: true,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurface,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: clearSearchLabel,
              color: scheme.onSurfaceVariant,
              onPressed: enabled ? controller.clear : null,
              icon: const Icon(Symbols.close_rounded),
            )
          else
            const SizedBox(width: AppSpacing.xxs),
        ],
      ),
    );
  }
}

/// A city found: icon, name and "Regione · Paese", read as one button.
class _CityRow extends StatelessWidget {
  const new({required this.city, required this.onTap});

  final City city;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.fab),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.listRowMinHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                spacing: AppSpacing.md,
                children: [
                  Icon(
                    Symbols.location_on_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          city.name,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          city.detail,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
