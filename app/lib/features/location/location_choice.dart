import 'package:flutter/foundation.dart';

/// The three ways A11 ends (`docs/spec/accesso.md`, sections 9 and 11).
enum LocationChoiceKind {
  /// The permission of the approximate location was granted. In phase 1
  /// nothing else is saved: the sky of phase 1b reads the position itself.
  device,

  /// A city of the list in the app.
  city,

  /// "Salta".
  skipped,
}

/// A city chosen in A11, as the list in the app gives it.
@immutable
class ChosenCity {
  const new({
    required this.id,
    required this.name,
    required this.detail,
    required this.latitude,
    required this.longitude,
  });

  /// Reads what [toJson] wrote; null when [json] is not a city.
  static ChosenCity? fromJson(Object? json) {
    if (json case {
      'id': final int id,
      'name': final String name,
      'detail': final String detail,
      'lat': final num latitude,
      'lon': final num longitude,
    }) {
      return ChosenCity(
        id: id,
        name: name,
        detail: detail,
        latitude: latitude.toDouble(),
        longitude: longitude.toDouble(),
      );
    }
    return null;
  }

  /// Id of GeoNames.
  final int id;

  /// Name shown.
  final String name;

  /// The second line: "Regione · Paese".
  final String detail;

  /// Coordinates, with 2 decimals (about a kilometre).
  final double latitude;
  final double longitude;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'detail': detail,
    'lat': latitude,
    'lon': longitude,
  };

  @override
  bool operator ==(Object other) =>
      other is ChosenCity &&
      other.id == id &&
      other.name == name &&
      other.detail == detail &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(id, name, detail, latitude, longitude);

  /// Never the name nor the coordinates: this may end up in a log.
  @override
  String toString() => 'ChosenCity()';
}

/// The choice of the location on this device: a value of the device, not of
/// the account, saved once A11 ends. "Esci" keeps it, "Elimina account demo"
/// deletes it with the other values of the device. Never on the server, in
/// the logs or in the analytics.
@immutable
class LocationChoice {
  const new _(this.kind, this.savedAt, [this.city]);

  /// The permission was granted.
  const new device({required DateTime savedAt})
    : this._(LocationChoiceKind.device, savedAt);

  /// [city] was chosen.
  const new city(ChosenCity city, {required DateTime savedAt})
    : this._(LocationChoiceKind.city, savedAt, city);

  /// "Salta".
  const new skipped({required DateTime savedAt})
    : this._(LocationChoiceKind.skipped, savedAt);

  /// Version of the saved value, for the changes to come.
  static const version = 1;

  /// Reads what [toJson] wrote; null when [json] is not a choice of this
  /// [version].
  static LocationChoice? fromJson(Object? json) {
    if (json case {
      'v': version,
      'kind': final String kind,
      'savedAt': final String savedAt,
    }) {
      final at = DateTime.tryParse(savedAt)?.toLocal();
      if (at == null) return null;
      return switch (kind) {
        'device' => LocationChoice.device(savedAt: at),
        'skipped' => LocationChoice.skipped(savedAt: at),
        'city' => switch (ChosenCity.fromJson(json['city'])) {
          final city? => LocationChoice.city(city, savedAt: at),
          null => null,
        },
        _ => null,
      };
    }
    return null;
  }

  final LocationChoiceKind kind;

  /// When it was saved.
  final DateTime savedAt;

  /// The city, for [LocationChoiceKind.city].
  final ChosenCity? city;

  Map<String, Object?> toJson() => {
    'v': version,
    'kind': kind.name,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (city case final city?) 'city': city.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is LocationChoice &&
      other.kind == kind &&
      other.savedAt.isAtSameMomentAs(savedAt) &&
      other.city == city;

  @override
  int get hashCode => Object.hash(kind, savedAt.microsecondsSinceEpoch, city);

  /// Only the kind: never the city, which may end up in a log.
  @override
  String toString() => 'LocationChoice(${kind.name})';
}
