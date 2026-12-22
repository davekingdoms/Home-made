import 'package:flutter/foundation.dart';

/// What the licences page says of the weather of the sky of the hub: the
/// attribution that CC BY 4.0 asks for (`docs/spec/meteo.md`).
const weatherLicenseText =
    'Dati meteo: MET Norway (api.met.no), Locationforecast 2.0.\n\n'
    'I dati di MET Norway sono distribuiti con la licenza Creative Commons '
    'Attribuzione 4.0 Internazionale (CC BY 4.0): '
    'https://creativecommons.org/licenses/by/4.0/';

/// Adds the attribution of MET Norway to the licences page. Call it once,
/// before the app starts.
void registerWeatherLicense() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['MET Norway'], weatherLicenseText);
  });
}
