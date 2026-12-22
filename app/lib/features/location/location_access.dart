import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'location_access.g.dart';

/// How a request of the approximate location ended (A48-3).
enum LocationAccessResult {
  /// Granted now, also "Solo questa volta".
  granted('granted'),

  /// Granted already: the system showed nothing.
  alreadyGranted('granted'),

  /// Denied: the system may ask again next time.
  denied('denied'),

  /// Denied for good: the system no longer shows its request.
  deniedForever('denied_forever'),

  /// The plugin failed.
  failed('error');

  new(this.logCode);

  /// What the log says: the outcome alone, never a position.
  final String logCode;

  bool get isGranted => this == granted || this == alreadyGranted;
}

/// The permission of the approximate location (`ACCESS_COARSE_LOCATION`,
/// never in the background). In phase 1 the app only checks and asks: it
/// never reads the position.
abstract interface class LocationAccess {
  /// Asks for the permission, unless it is granted already. [onError] gets
  /// the code of a failure of the plugin, for the log.
  Future<LocationAccessResult> request({void Function(String code)? onError});

  /// Opens the page of the app in the settings of Android, where a
  /// permission denied for good can be granted.
  Future<void> openSettings();
}

/// [LocationAccess] with `geolocator`, which asks only for the permissions of
/// the manifest: the approximate location alone.
class GeolocatorLocationAccess implements LocationAccess {
  @override
  Future<LocationAccessResult> request({
    void Function(String code)? onError,
  }) async {
    try {
      final current = await Geolocator.checkPermission();
      if (_granted(current)) return LocationAccessResult.alreadyGranted;
      final asked = await Geolocator.requestPermission();
      return switch (asked) {
        LocationPermission.whileInUse ||
        LocationPermission.always => LocationAccessResult.granted,
        LocationPermission.denied => LocationAccessResult.denied,
        LocationPermission.deniedForever => LocationAccessResult.deniedForever,
        LocationPermission.unableToDetermine => _failed(
          onError,
          'unable_to_determine',
        ),
      };
    } on PlatformException catch (error) {
      return _failed(onError, error.code);
    } on Object catch (error) {
      return _failed(onError, error.runtimeType.toString());
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await Geolocator.openAppSettings();
    } on Object {
      // Nothing to do: the page stays as it is.
    }
  }

  static bool _granted(LocationPermission permission) =>
      permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;

  static LocationAccessResult _failed(
    void Function(String code)? onError,
    String code,
  ) {
    onError?.call(code);
    return LocationAccessResult.failed;
  }
}

/// The permission of the location. Tests override it.
@Riverpod(keepAlive: true)
LocationAccess locationAccess(Ref ref) => GeolocatorLocationAccess();
