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

/// Invented places: one with more decimals than are ever sent.
const SkyPlace _place = (latitude: 40.1234, longitude: 20.1876);
const SkyPlace _cell = (latitude: 40.1, longitude: 20.2);
const SkyPlace _other = (latitude: 41.5, longitude: 21.5);

final DateTime _now = DateTime.utc(2031, 3, 1, 10);

class _NoPosition implements DevicePosition {
  @override
  Future<SkyPlace?> read() async => null;
}

void main() {
  late FakeWeatherRepository weather;
  late MemoryLocalStore store;
  late ProviderContainer container;

  void start({DateTime Function()? clock}) {
    weather = FakeWeatherRepository(weather: CasaWeather.rain);
    store = MemoryLocalStore();
    container = ProviderContainer(
      overrides: [
        weatherRepositoryProvider.overrideWithValue(weather),
        skyEnabledProvider.overrideWithValue(() => true),
        localStoreProvider.overrideWithValue(store),
        devicePositionProvider.overrideWithValue(_NoPosition()),
        if (clock != null) wallClockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(container.dispose);
  }

  HubWeather notifier() => container.read(hubWeatherProvider.notifier);
  CasaWeather state() => container.read(hubWeatherProvider);

  test('starts clear; without a real place it stays clear and asks '
      'nothing', () async {
    start();
    expect(state(), CasaWeather.clear);
    await notifier().refresh(null, _now);
    expect(state(), CasaWeather.clear);
    expect(weather.asked, isEmpty);
  });

  test('asks with one decimal, then holds the answer for an hour', () async {
    start();
    await notifier().refresh(_place, _now);
    expect(state(), CasaWeather.rain);
    expect(weather.asked, [_cell]);
    expect(
      jsonDecode(store.values[HubWeather.savedKey]!),
      containsPair('weather', 'rain'),
    );

    weather.weather = CasaWeather.snow;
    await notifier().refresh(_place, _now.add(const Duration(minutes: 59)));
    expect(state(), CasaWeather.rain);
    expect(weather.asked, hasLength(1));

    await notifier().refresh(_place, _now.add(const Duration(hours: 1)));
    expect(state(), CasaWeather.snow);
    expect(weather.asked, hasLength(2));
  });

  test('another place asks again', () async {
    start();
    await notifier().refresh(_place, _now);
    await notifier().refresh(_other, _now.add(const Duration(minutes: 5)));
    expect(weather.asked, [_cell, _other]);
  });

  test('a failure is a clear sky, asked again after ten minutes', () async {
    start();
    weather.fails = true;
    await notifier().refresh(_place, _now);
    expect(state(), CasaWeather.clear);

    weather
      ..fails = false
      ..weather = CasaWeather.fog;
    await notifier().refresh(_place, _now.add(const Duration(minutes: 9)));
    expect(state(), CasaWeather.clear);
    expect(weather.asked, hasLength(1));

    await notifier().refresh(_place, _now.add(const Duration(minutes: 10)));
    expect(state(), CasaWeather.fog);
    expect(weather.asked, hasLength(2));
  });

  test('a broken saved value is asked again', () async {
    start();
    store.values[HubWeather.savedKey] = '{"lat": "x"}';
    await notifier().refresh(_place, _now);
    expect(weather.asked, hasLength(1));
  });

  test('the sky of the hub asks the weather of the city of A11, not of the '
      'fixed point of the time zone', () async {
    start(clock: () => _now);
    await container.read(hubSkyProvider.notifier).refresh();
    expect(weather.asked, isEmpty);
    expect(state(), CasaWeather.clear);

    store.values[StartupGate.locationChoiceKey] = jsonEncode(
      LocationChoice.city(
        const ChosenCity(
          id: 1,
          name: 'Città di prova',
          detail: 'Provincia di prova',
          latitude: 40.04,
          longitude: 20.01,
        ),
        savedAt: DateTime.utc(2031),
      ).toJson(),
    );
    await container.read(hubSkyProvider.notifier).refresh();
    expect(weather.asked, [(latitude: 40.0, longitude: 20.0)]);
    expect(state(), CasaWeather.rain);
  });
}
