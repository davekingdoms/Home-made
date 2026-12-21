import 'dart:async';
import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/hub/sky/sun.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sky_place.g.dart';

/// The approximate position of this device, when the location is allowed.
abstract interface class DevicePosition {
  /// The position, or null when it is not allowed or not known. Never asks
  /// for the permission: A11 and the settings do.
  Future<SkyPlace?> read();
}

/// [DevicePosition] with `geolocator`: the last position the system knows,
/// else a new one of low accuracy.
class GeolocatorDevicePosition implements DevicePosition {
  @override
  Future<SkyPlace?> read() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final position =
          await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 10),
            ),
          );
      return (latitude: position.latitude, longitude: position.longitude);
    } on Object {
      // Nothing in the log: not even the error, which may hold a position.
      return null;
    }
  }
}

/// The position of the device. Tests override it.
@Riverpod(keepAlive: true)
DevicePosition devicePosition(Ref ref) => GeolocatorDevicePosition();

/// Where the sky of the hub is (`docs/spec/stile.md`, section 9.4): the
/// choice of A11 on this device, the city or the position of the device.
///
/// The position is rounded to about 10 km and kept on the device only, to
/// be used when it cannot be read; it reaches the server only rounded, to
/// ask the weather, and is never saved there, written in a log or in the
/// analytics. Without any, a fixed point of the time zone.
class SkyPlaces {
  const new(this._store, this._device);

  final LocalStore _store;
  final DevicePosition _device;

  /// Key of the last position of the device, on the device.
  static const lastPositionKey = 'sky.position';

  /// Decimals kept of the position: one, about 10 km.
  static const int decimals = 1;

  /// A position younger than this is used without reading a new one.
  static const Duration fresh = Duration(hours: 1);

  /// Latitude of the fixed point of the time zone.
  static const double fallbackLatitude = 42;

  /// The fixed point of the time zone of [now]: the latitude of the middle
  /// of Italy, and the longitude where the sun is at noon at noon.
  static SkyPlace fallback(DateTime now) =>
      (latitude: fallbackLatitude, longitude: now.timeZoneOffset.inMinutes / 4);

  /// [place] rounded to [decimals].
  static SkyPlace rounded(SkyPlace place) => (
    latitude: double.parse(place.latitude.toStringAsFixed(decimals)),
    longitude: double.parse(place.longitude.toStringAsFixed(decimals)),
  );

  /// The place of the sky at [now].
  Future<SkyPlace> read(DateTime now) async => (await readKnown(now)).place;

  /// The place of the sky at [now], and whether it is a real one: the city
  /// or a position of the device, not the fixed point of the time zone.
  Future<({SkyPlace place, bool known})> readKnown(DateTime now) async {
    final choice = await _readChoice();
    if (choice?.kind == LocationChoiceKind.city) {
      final city = choice!.city!;
      return (
        place: (latitude: city.latitude, longitude: city.longitude),
        known: true,
      );
    }
    ({SkyPlace place, bool known}) lastOrFallback(SkyPlace? last) =>
        last == null
        ? (place: fallback(now), known: false)
        : (place: last, known: true);
    final last = await _readLast();
    if (choice?.kind != LocationChoiceKind.device) {
      return lastOrFallback(last?.place);
    }
    if (last != null && now.difference(last.at) < fresh) {
      return (place: last.place, known: true);
    }
    final read = await _device.read();
    if (read == null) return lastOrFallback(last?.place);
    final place = rounded(read);
    await _write(place, now);
    return (place: place, known: true);
  }

  Future<LocationChoice?> _readChoice() async {
    try {
      final json = await _store.read(StartupGate.locationChoiceKey);
      return json == null ? null : LocationChoice.fromJson(jsonDecode(json));
    } on Object {
      return null;
    }
  }

  Future<({SkyPlace place, DateTime at})?> _readLast() async {
    try {
      final json = await _store.read(lastPositionKey);
      if (json == null) return null;
      if (jsonDecode(json) case {
        'lat': final num latitude,
        'lon': final num longitude,
        'at': final String at,
      }) {
        final time = DateTime.tryParse(at);
        if (time == null) return null;
        return (
          place: (
            latitude: latitude.toDouble(),
            longitude: longitude.toDouble(),
          ),
          at: time,
        );
      }
      return null;
    } on Object {
      return null;
    }
  }

  Future<void> _write(SkyPlace place, DateTime now) async {
    try {
      await _store.write(
        lastPositionKey,
        jsonEncode({
          'lat': place.latitude,
          'lon': place.longitude,
          'at': now.toUtc().toIso8601String(),
        }),
      );
    } on Object {
      // The position is read again next time.
    }
  }
}

/// The places of the sky of the hub.
@Riverpod(keepAlive: true)
SkyPlaces skyPlaces(Ref ref) =>
    SkyPlaces(ref.watch(localStoreProvider), ref.watch(devicePositionProvider));
