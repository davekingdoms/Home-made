import 'package:flutter/foundation.dart';

/// Date of the data of GeoNames in the list of the cities
/// (`tools/geonames/README.md`).
const cityDataDate = '28 novembre 2026';

/// What the licences page says of the list of the cities: the attribution
/// that CC BY 4.0 asks for.
const cityLicenseText =
    'Elenco delle città di Home-made: dati di GeoNames (geonames.org), '
    'scaricati il $cityDataDate, ridotti e convertiti.\n\n'
    'GeoNames è distribuito con la licenza Creative Commons Attribuzione 4.0 '
    'Internazionale (CC BY 4.0): '
    'https://creativecommons.org/licenses/by/4.0/';

/// Adds the attribution of GeoNames to the licences page
/// (`docs/spec/accesso.md`, section 9). Call it once, before the app starts.
void registerCityLicense() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['GeoNames'], cityLicenseText);
  });
}
