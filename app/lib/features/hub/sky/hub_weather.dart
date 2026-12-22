import 'dart:async';
import 'dart:convert';

import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/hub/sky/sky_place.dart';
import 'package:homemade/features/hub/sky/sun.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'hub_weather.g.dart';

/// Where the weather of the sky comes from (`docs/spec/meteo.md`).
abstract interface class WeatherRepository {
  /// The weather now at [place], already rounded to one decimal. Throws
  /// when it is not known.
  Future<CasaWeather> read(SkyPlace place);
}

/// [WeatherRepository] on the Edge Function `weather`, with the JWT of the
/// signed-in user.
class SupabaseWeatherRepository implements WeatherRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<CasaWeather> read(SkyPlace place) async {
    final response = await _client.functions.invoke(
      'weather',
      body: {'latitude': place.latitude, 'longitude': place.longitude},
    );
    if (response.data case {'weather': final String name}) {
      for (final weather in CasaWeather.values) {
        if (weather.name == name) return weather;
      }
    }
    throw StateError('weather answered without a known weather');
  }
}

@Riverpod(keepAlive: true)
WeatherRepository weatherRepository(Ref ref) =>
    throw StateError('weatherRepositoryProvider must be overridden at startup');

/// The weather of the sky of the hub (`docs/spec/meteo.md`, section 3).
///
/// It is asked when the hub comes into view, with the hour of the sky, and
/// at most once an hour: in between the last answer saved on the device
/// holds. After a failure it is asked again after ten minutes. Without a
/// real place, without the network or without an answer the sky is clear.
@Riverpod(keepAlive: true)
class HubWeather extends _$HubWeather {
  /// Key of the last weather, on the device.
  static const savedKey = 'sky.weather';

  /// An answer younger than this is used without asking again.
  static const Duration fresh = Duration(hours: 1);

  /// After a failure, the weather is not asked again before this.
  static const Duration retry = Duration(minutes: 10);

  @override
  CasaWeather build() => CasaWeather.clear;

  /// The weather at [place] at [now]; clear without a place.
  Future<void> refresh(SkyPlace? place, DateTime now) async {
    if (place == null) {
      state = CasaWeather.clear;
      return;
    }
    final cell = SkyPlaces.rounded(place);
    final store = ref.read(localStoreProvider);
    final saved = await _readSaved(store);
    if (!ref.mounted) return;
    if (saved != null && saved.place == cell) {
      final age = now.difference(saved.at);
      final wait = saved.weather == null ? retry : fresh;
      if (!age.isNegative && age < wait) {
        state = saved.weather ?? CasaWeather.clear;
        return;
      }
    }
    CasaWeather? weather;
    try {
      weather = await ref.read(weatherRepositoryProvider).read(cell);
    } on Object {
      // Nothing in the log: the error may hold the request.
      weather = null;
    }
    if (!ref.mounted) return;
    state = weather ?? CasaWeather.clear;
    await _save(store, cell, weather, now);
  }

  Future<({SkyPlace place, CasaWeather? weather, DateTime at})?> _readSaved(
    LocalStore store,
  ) async {
    try {
      final json = await store.read(savedKey);
      if (json == null) return null;
      if (jsonDecode(json) case {
        'lat': final num latitude,
        'lon': final num longitude,
        'weather': final String? name,
        'at': final String at,
      }) {
        final time = DateTime.tryParse(at);
        if (time == null) return null;
        final weather = CasaWeather.values
            .where((weather) => weather.name == name)
            .firstOrNull;
        if (name != null && weather == null) return null;
        return (
          place: (
            latitude: latitude.toDouble(),
            longitude: longitude.toDouble(),
          ),
          weather: weather,
          at: time,
        );
      }
      return null;
    } on Object {
      return null;
    }
  }

  Future<void> _save(
    LocalStore store,
    SkyPlace place,
    CasaWeather? weather,
    DateTime now,
  ) async {
    try {
      await store.write(
        savedKey,
        jsonEncode({
          'lat': place.latitude,
          'lon': place.longitude,
          'weather': weather?.name,
          'at': now.toUtc().toIso8601String(),
        }),
      );
    } on Object {
      // Asked again next time.
    }
  }
}
