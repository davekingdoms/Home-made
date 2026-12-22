import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/location/city_list.dart';
import 'package:homemade/features/location/location_access.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/location/location_screen.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Code and path of Posizione, under Aspetto.
const locationSettingsCode = 'I3.1';
const locationSettingsPath = '/settings/appearance/location';

/// The name of "Cielo e meteo" in I3.
const skySwitchLabel = 'Cielo e meteo';

/// Texts of Posizione.
const deviceChoiceLabel = 'Posizione di questo dispositivo';
const deviceChoiceText = 'Approssimativa, circa 10 km';
const cityChoiceLabel = 'Scegli una città';
const noChoiceLabel = 'Nessuna';
const noChoiceText = 'Senza Cielo e meteo: la casa resta di notte';
const locationSettingsNote =
    'La posizione e la città restano su questo dispositivo e non sono '
    'mostrate agli altri membri.';
const permissionDeniedText =
    'Il permesso della posizione è negato. Puoi darlo dalle impostazioni '
    'di Android, oppure scegliere una città.';
const openSettingsLabel = 'Apri impostazioni';
const cityKeptText = 'La città resta sul dispositivo.';

/// What "Posizione" of I3 shows of [choice].
String locationChoiceLabel(LocationChoice? choice) => switch (choice?.kind) {
  LocationChoiceKind.device => 'Questo dispositivo',
  LocationChoiceKind.city => choice!.city!.name,
  _ => noChoiceLabel,
};

/// Posizione (I3.1, `docs/spec/impostazioni.md`, I3): where the sky of the
/// hub is, on this device. "Posizione di questo dispositivo" asks for the
/// permission as A11; denied, the page says so and opens the settings of
/// Android. "Scegli una città" opens the search of A11 on the same route.
/// "Nessuna" turns "Cielo e meteo" off. A position or a city turns it on.
///
/// The log says only the step and its outcome: never a city nor a position.
class LocationSettingsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<LocationSettingsScreen> createState() =>
      _LocationSettingsScreenState();
}

class _LocationSettingsScreenState
    extends ConsumerState<LocationSettingsScreen> {
  bool _choosingCity = false;
  bool _asking = false;
  bool _denied = false;

  StartupGate get _gate => ref.read(startupGateProvider);

  DateTime _now() => ref.read(wallClockProvider)();

  Future<void> _chooseDevice() async {
    if (_asking) return;
    setState(() => _asking = true);
    final gate = _gate;
    final device = LocationChoice.device(savedAt: _now());
    final result = await ref
        .read(locationAccessProvider)
        .request(onError: (code) => _log('permission failed: $code'));
    _log('permission ${result.logCode}');
    // Saved also if the page closed meanwhile: the gate outlives it.
    if (result.isGranted) await gate.chooseLocation(device);
    if (!mounted) return;
    setState(() {
      _asking = false;
      _denied = !result.isGranted;
    });
  }

  Future<void> _chooseCity(City city) async {
    await _gate.chooseLocation(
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
    _log('city');
    if (mounted) setState(() => _choosingCity = false);
  }

  Future<void> _chooseNone() async {
    // Without a place the sky is off: a place chosen later turns it on.
    await _gate.chooseLocation(LocationChoice.skipped(savedAt: _now()));
    _log('none');
    if (mounted) setState(() => _denied = false);
  }

  static void _log(String message) =>
      developer.log('location settings $message', name: 'location');

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_choosingCity,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _choosingCity) setState(() => _choosingCity = false);
    },
    child: _choosingCity
        ? CitySearchPhase(
            enabled: true,
            onBack: () => setState(() => _choosingCity = false),
            onChoose: (city) => unawaited(_chooseCity(city)),
            note: cityKeptText,
          )
        : ListenableBuilder(
            listenable: ref.watch(startupGateProvider),
            builder: (context, _) => _choices(context),
          ),
  );

  Widget _choices(BuildContext context) {
    final choice = _gate.locationChoice;
    final kind = choice?.kind;
    return SettingsPage(
      title: screenByCode(locationSettingsCode).title,
      children: [
        RadioGroup<LocationChoiceKind>(
          groupValue: switch (kind) {
            LocationChoiceKind.device || LocationChoiceKind.city => kind,
            _ => LocationChoiceKind.skipped,
          },
          onChanged: (value) {
            switch (value) {
              case LocationChoiceKind.device:
                unawaited(_chooseDevice());
              case LocationChoiceKind.city:
                setState(() => _choosingCity = true);
              case LocationChoiceKind.skipped:
                unawaited(_chooseNone());
              case null:
                break;
            }
          },
          child: SettingsCard(
            children: [
              _ChoiceTile(
                value: LocationChoiceKind.device,
                icon: Symbols.my_location_rounded,
                title: deviceChoiceLabel,
                subtitle: deviceChoiceText,
                enabled: !_asking,
              ),
              _ChoiceTile(
                value: LocationChoiceKind.city,
                icon: Symbols.location_city_rounded,
                title: cityChoiceLabel,
                subtitle: kind == LocationChoiceKind.city
                    ? '${choice!.city!.name}, ${choice.city!.detail}'
                    : null,
                // Chosen again, it opens the search for another city.
                onTapSelected: () => setState(() => _choosingCity = true),
              ),
              const _ChoiceTile(
                value: LocationChoiceKind.skipped,
                icon: Symbols.location_off_rounded,
                title: noChoiceLabel,
                subtitle: noChoiceText,
              ),
            ],
          ),
        ),
        if (_denied) ...[
          const SettingsNote(permissionDeniedText),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () =>
                  unawaited(ref.read(locationAccessProvider).openSettings()),
              child: const Text(openSettingsLabel),
            ),
          ),
        ],
        const SettingsNote(locationSettingsNote),
      ],
    );
  }
}

/// A choice of Posizione: the icon, the texts and the radio.
class _ChoiceTile extends StatelessWidget {
  const new({
    required this.value,
    required this.icon,
    required this.title,
    this.subtitle,
    this.enabled = true,
    this.onTapSelected,
  });

  final LocationChoiceKind value;
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool enabled;

  /// What a tap does when this choice is already the selected one.
  final VoidCallback? onTapSelected;

  @override
  Widget build(BuildContext context) {
    final group = RadioGroup.maybeOf<LocationChoiceKind>(context);
    final selected = group?.groupValue == value;
    return MergeSemantics(
      child: SettingsTile(
        icon: icon,
        title: title,
        subtitle: subtitle,
        onTap: !enabled
            ? null
            : selected && onTapSelected != null
            ? onTapSelected
            : () => group?.onChanged(value),
        trailing: Radio<LocationChoiceKind>(value: value, enabled: enabled),
      ),
    );
  }
}
