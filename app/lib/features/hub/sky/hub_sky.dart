import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/hub/sky/sky_place.dart';
import 'package:homemade/features/hub/sky/sun.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hub_sky.g.dart';

/// The time of the day of the sky of the hub (`docs/spec/stile.md`, section
/// 9.4). It is checked only when the hub comes into view (the app opens or
/// comes back, another screen closes) and when the place changes: no timer.
///
/// With the switch "Cielo e meteo" of I3 off (also after "Salta" in A11)
/// it is the clear night of phase 1. On, it starts from the fixed point of
/// the time zone, which is right but for some minutes around dawn and
/// sunset, and [refresh] moves it to the place of A11 or of I3.
@Riverpod(keepAlive: true)
class HubSky extends _$HubSky {
  @override
  CasaTime build() {
    if (!ref.read(skyEnabledProvider)()) return CasaTime.night;
    final now = ref.read(wallClockProvider)();
    return casaTimeAt(now, SkyPlaces.fallback(now));
  }

  /// Reads the switch, the place and the hour again, then the weather of
  /// the place.
  Future<void> refresh() async {
    final now = ref.read(wallClockProvider)();
    if (!ref.read(skyEnabledProvider)()) {
      state = CasaTime.night;
      await ref.read(hubWeatherProvider.notifier).refresh(null, now);
      return;
    }
    final (:place, :known) = await ref.read(skyPlacesProvider).readKnown(now);
    // Turned off meanwhile: that refresh has set the night.
    if (!ref.mounted || !ref.read(skyEnabledProvider)()) return;
    state = casaTimeAt(now, place);
    await ref
        .read(hubWeatherProvider.notifier)
        .refresh(known ? place : null, now);
  }
}

/// Whether the switch "Cielo e meteo" of I3 is on, on this device
/// ([StartupGate.skyOn]). Tests override it.
@Riverpod(keepAlive: true)
bool Function() skyEnabled(Ref ref) =>
    () => ref.read(startupGateProvider).skyOn;
