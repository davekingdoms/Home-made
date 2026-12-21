import 'dart:math' as math;

import 'package:homemade/theme/casa_colors.dart';

/// A place on the Earth, in degrees: north and east are positive.
typedef SkyPlace = ({double latitude, double longitude});

/// Where the sun is seen from a place at a moment: how high above the
/// horizon and whether it is still rising.
typedef SunPosition = ({double elevation, bool rising});

/// Within this many degrees above or below the horizon the sun is low:
/// dawn or sunset (`docs/spec/stile.md`, section 9.4; from the civil
/// twilight to 6° above).
const double twilightDegrees = 6;

/// The position of the sun seen from [place] at [time], with the formulas
/// of the Astronomical Almanac: offline, good to a fraction of a degree,
/// which is a minute or two at our latitudes.
SunPosition sunPosition(DateTime time, SkyPlace place) {
  const degrees = math.pi / 180;
  // Days from the epoch J2000.0, noon of 1 January 2000 in UTC.
  final n =
      time.toUtc().millisecondsSinceEpoch / Duration.millisecondsPerDay -
      10957.5;
  final meanLongitude = 280.460 + 0.9856474 * n;
  final anomaly = (357.528 + 0.9856003 * n) * degrees;
  final longitude =
      (meanLongitude +
          1.915 * math.sin(anomaly) +
          0.020 * math.sin(2 * anomaly)) *
      degrees;
  final obliquity = (23.439 - 0.0000004 * n) * degrees;
  final rightAscension = math.atan2(
    math.cos(obliquity) * math.sin(longitude),
    math.cos(longitude),
  );
  final declination = math.asin(math.sin(obliquity) * math.sin(longitude));
  // Sidereal time at Greenwich in degrees, then the hour angle of the sun.
  final sidereal = 280.46061837 + 360.98564736629 * n;
  var hourAngle = (sidereal + place.longitude) * degrees - rightAscension;
  hourAngle = math.atan2(math.sin(hourAngle), math.cos(hourAngle));
  final latitude = place.latitude * degrees;
  final elevation = math.asin(
    math.sin(latitude) * math.sin(declination) +
        math.cos(latitude) * math.cos(declination) * math.cos(hourAngle),
  );
  return (elevation: elevation / degrees, rising: hourAngle < 0);
}

/// The time of the day of the sky at [time] in [place]: night with the sun
/// more than [twilightDegrees] below the horizon, day more than that above,
/// dawn or sunset in between.
CasaTime casaTimeAt(DateTime time, SkyPlace place) {
  final sun = sunPosition(time, place);
  if (sun.elevation < -twilightDegrees) return CasaTime.night;
  if (sun.elevation > twilightDegrees) return CasaTime.day;
  return sun.rising ? CasaTime.dawn : CasaTime.sunset;
}
