import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/sky/hub_sky.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/hub/sky/sky_place.dart';
import 'package:homemade/features/hub/sky/sun.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/casa_colors.dart';

import 'helpers/fakes.dart';

/// A point on the equator, on the meridian of Greenwich.
const SkyPlace _equator = (latitude: 0, longitude: 0);

/// A point far in the north.
const SkyPlace _arctic = (latitude: 78, longitude: 15);

/// A point in the middle of Europe.
const SkyPlace _europe = (latitude: 45, longitude: 10);

class _FakePosition implements DevicePosition {
  new(this.place);

  SkyPlace? place;
  int reads = 0;

  @override
  Future<SkyPlace?> read() async {
    reads++;
    return place;
  }
}

/// A device that chose its position in A11.
MemoryLocalStore _deviceChoice() => MemoryLocalStore()
  ..values[StartupGate.locationChoiceKey] = jsonEncode(
    LocationChoice.device(savedAt: DateTime.utc(2027)).toJson(),
  );

void main() {
  group('sun', () {
    test('at the equinox the sun is high at noon and low at 6 on the '
        'equator', () {
      final noon = sunPosition(DateTime.utc(2027, 3, 20, 12), _equator);
      expect(noon.elevation, greaterThan(85));

      final morning = sunPosition(DateTime.utc(2027, 3, 20, 6, 10), _equator);
      expect(morning.elevation, inInclusiveRange(0, 6));
      expect(morning.rising, isTrue);

      final evening = sunPosition(DateTime.utc(2027, 3, 20, 18, 10), _equator);
      expect(evening.elevation, inInclusiveRange(-6, 0));
      expect(evening.rising, isFalse);
    });

    test('the times of the day follow the elevation', () {
      expect(casaTimeAt(DateTime.utc(2027, 3, 20, 12), _equator), CasaTime.day);
      expect(casaTimeAt(DateTime.utc(2027, 3, 20), _equator), CasaTime.night);
      expect(
        casaTimeAt(DateTime.utc(2027, 3, 20, 6, 10), _equator),
        CasaTime.dawn,
      );
      expect(
        casaTimeAt(DateTime.utc(2027, 3, 20, 18, 10), _equator),
        CasaTime.sunset,
      );
    });

    test('the polar night and the midnight sun', () {
      for (var hour = 0; hour < 24; hour += 3) {
        expect(
          casaTimeAt(DateTime.utc(2026, 12, 21, hour), _arctic),
          CasaTime.night,
          reason: 'December, $hour',
        );
        expect(
          casaTimeAt(DateTime.utc(2027, 6, 21, hour), _arctic),
          CasaTime.day,
          reason: 'June, $hour',
        );
      }
    });

    test('in Europe the winter day is short and the summer one long', () {
      // 12:00 and 22:00 UTC: about 13 and 23 in the middle of Europe.
      expect(casaTimeAt(DateTime.utc(2026, 12, 21, 12), _europe), CasaTime.day);
      expect(
        casaTimeAt(DateTime.utc(2026, 12, 21, 17), _europe),
        CasaTime.night,
      );
      expect(casaTimeAt(DateTime.utc(2027, 6, 21, 17), _europe), CasaTime.day);
      expect(
        casaTimeAt(DateTime.utc(2027, 6, 21, 22), _europe),
        CasaTime.night,
      );
    });
  });

  group('places', () {
    final now = DateTime.utc(2027, 1, 10, 12);

    test('the city of A11', () async {
      const city = ChosenCity(
        id: 1,
        name: 'Città di prova',
        detail: 'Regione · Paese',
        latitude: 40.5,
        longitude: 20.5,
      );
      final store = MemoryLocalStore()
        ..values[StartupGate.locationChoiceKey] = jsonEncode(
          LocationChoice.city(city, savedAt: now).toJson(),
        );
      final device = _FakePosition(_europe);

      final place = await SkyPlaces(store, device).read(now);

      expect(place, (latitude: 40.5, longitude: 20.5));
      expect(device.reads, 0);
    });

    test('A11 skipped: the fixed point of the time zone', () async {
      final device = _FakePosition(_europe);

      final place = await SkyPlaces(MemoryLocalStore(), device).read(now);

      expect(place, SkyPlaces.fallback(now));
      expect(place.latitude, 42);
      expect(device.reads, 0);
    });

    test('the device: rounded to about 10 km and kept on the device', () async {
      final store = _deviceChoice();
      final device = _FakePosition((latitude: 40.1234, longitude: 20.1876));

      final place = await SkyPlaces(store, device).read(now);

      expect(place, (latitude: 40.1, longitude: 20.2));
      final saved = jsonDecode(store.values[SkyPlaces.lastPositionKey]!);
      expect(saved, {'lat': 40.1, 'lon': 20.2, 'at': now.toIso8601String()});
    });

    test('a position younger than an hour is not read again', () async {
      final store = _deviceChoice();
      final device = _FakePosition((latitude: 40.1234, longitude: 20.1876));
      final places = SkyPlaces(store, device);

      await places.read(now);
      device.place = _arctic;
      final again = await places.read(now.add(const Duration(minutes: 59)));
      expect(again, (latitude: 40.1, longitude: 20.2));
      expect(device.reads, 1);

      final later = await places.read(now.add(const Duration(hours: 1)));
      expect(later, (latitude: 78.0, longitude: 15.0));
      expect(device.reads, 2);
    });

    test('without the position: the last one, else the fixed point', () async {
      final store = _deviceChoice();
      final device = _FakePosition(null);
      final places = SkyPlaces(store, device);

      expect(await places.read(now), SkyPlaces.fallback(now));

      device.place = _europe;
      await places.read(now);
      device.place = null;
      final later = now.add(const Duration(hours: 2));
      expect(await places.read(later), (latitude: 45.0, longitude: 10.0));
    });
  });

  group('hub sky', () {
    test('starts from the time zone and moves to the place', () async {
      var clock = DateTime.utc(2027, 3, 20, 12);
      final container = ProviderContainer(
        overrides: [
          wallClockProvider.overrideWithValue(() => clock),
          skyEnabledProvider.overrideWithValue(() => true),
          localStoreProvider.overrideWithValue(_deviceChoice()),
          devicePositionProvider.overrideWithValue(_FakePosition(_equator)),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(hubSkyProvider), CasaTime.day);

      clock = DateTime.utc(2027, 3, 20, 23);
      // No timer: the sky changes only when it is checked again.
      expect(container.read(hubSkyProvider), CasaTime.day);
      await container.read(hubSkyProvider.notifier).refresh();
      expect(container.read(hubSkyProvider), CasaTime.night);
    });

    test('off: the clear night, without the place nor the weather', () async {
      var on = true;
      final device = _FakePosition(_equator);
      final weather = FakeWeatherRepository(weather: CasaWeather.rain);
      final container = ProviderContainer(
        overrides: [
          wallClockProvider.overrideWithValue(
            () => DateTime.utc(2027, 3, 20, 12),
          ),
          skyEnabledProvider.overrideWithValue(() => on),
          localStoreProvider.overrideWithValue(_deviceChoice()),
          devicePositionProvider.overrideWithValue(device),
          weatherRepositoryProvider.overrideWithValue(weather),
        ],
      );
      addTearDown(container.dispose);
      await container.read(hubSkyProvider.notifier).refresh();
      expect(container.read(hubSkyProvider), CasaTime.day);
      expect(container.read(hubWeatherProvider), CasaWeather.rain);
      final reads = device.reads;

      on = false;
      await container.read(hubSkyProvider.notifier).refresh();
      expect(container.read(hubSkyProvider), CasaTime.night);
      expect(container.read(hubWeatherProvider), CasaWeather.clear);
      expect(device.reads, reads);
      expect(weather.asked, hasLength(1));
    });
  });
}
