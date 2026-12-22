import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/hub/sky/sky_place.dart';
import 'package:homemade/features/hub/sky/sun.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'hub_sky.g.dart';

/// The time of the day of the sky of the hub (`docs/spec/stile.md`, section
/// 9.4). It is checked only when the hub comes into view (the app opens or
/// comes back, another screen closes) and when the place changes: no timer.
///
/// It starts from the fixed point of the time zone, which is right but for
/// some minutes around dawn and sunset, and [refresh] moves it to the place
/// of A11.
@Riverpod(keepAlive: true)
class HubSky extends _$HubSky {
  @override
  CasaTime build() {
    final now = ref.read(wallClockProvider)();
    return casaTimeAt(now, SkyPlaces.fallback(now));
  }

  /// Reads the place and the hour again, then the weather of the place.
  Future<void> refresh() async {
    final now = ref.read(wallClockProvider)();
    final (:place, :known) = await ref.read(skyPlacesProvider).readKnown(now);
    if (!ref.mounted) return;
    state = casaTimeAt(now, place);
    await ref
        .read(hubWeatherProvider.notifier)
        .refresh(known ? place : null, now);
  }
}
