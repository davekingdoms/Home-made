import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/location/city_list.dart';

/// An invented city, [id] also its rank by population.
City _city(int id, String name, {List<String> others = const []}) => City(
  id: id,
  name: name,
  otherNames: others,
  region: 'Regione di prova',
  country: 'Italia',
  latitude: 45,
  longitude: 9,
);

/// Invented cities, in order of population.
final _list = CityList([
  _city(1, 'Grande Cittaprova'),
  _city(2, "Sant'Àngelo di Prova"),
  _city(3, 'Cittaprova', others: ['Testburg']),
  _city(4, 'Borgo-Prova Marina'),
  _city(5, 'Città di Prova'),
  _city(6, 'Provincia Bassa'),
]);

List<int> _ids(String text) => [for (final city in _list.search(text)) city.id];

void main() {
  group('the search', () {
    test('needs 2 characters', () {
      expect(_list.search(''), isEmpty);
      expect(_list.search('c'), isEmpty);
      expect(_list.search(" ' "), isEmpty);
      expect(_ids('ci'), isNotEmpty);
    });

    test('ignores case, accents, apostrophes and hyphens', () {
      expect(_ids('CITTÀ'), _ids('citta'));
      expect(_ids('angelo'), [2]);
      expect(_ids("sant'angelo"), [2]);
      expect(_ids('santangelo'), [2]);
      expect(_ids('sant angelo'), [2]);
      expect(_ids('borgo prova'), [4]);
      expect(_ids('borgoprova'), [4]);
      expect(_ids('borgo-prova'), [4]);
    });

    test('finds a word of the name, only from its start', () {
      expect(_ids('marina'), [4]);
      expect(_ids('arina'), isEmpty);
    });

    test('finds the other names too', () {
      expect(_ids('testb'), [3]);
    });

    test('with more words, each begins a word of the name', () {
      expect(_ids('di prova'), [2, 5]);
      expect(_ids('prova citta'), [5]);
      expect(_ids('prova nessuno'), isEmpty);
    });

    test('first the names that begin with the text, then by population', () {
      // "Grande Cittaprova" is larger, but does not begin with "citt".
      expect(_ids('citt'), [3, 5, 1]);
      // Only "Provincia Bassa" begins with "prov"; then a word begins.
      expect(_ids('prov'), [6, 2, 4, 5]);
    });

    test('says nothing found', () {
      expect(_list.search('zz'), isEmpty);
    });

    test('gives at most 20 cities', () {
      final many = CityList([
        for (var i = 0; i < 30; i++) _city(i, 'Provaborgo $i'),
      ]);
      final found = many.search('provab');
      expect(found, hasLength(maxSearchResults));
      expect(found.map((city) => city.id), List.generate(20, (i) => i));
    });

    test('keeps the names that begin first, also beyond 20 others', () {
      final many = CityList([
        for (var i = 0; i < 25; i++) _city(i, 'Grande Provaborgo $i'),
        _city(99, 'Provaborgo Piccola'),
      ]);
      expect(many.search('provab').first.id, 99);
    });
  });

  test('the second line is region and country, or the country alone', () {
    expect(_city(1, 'Cittaprova').detail, 'Regione di prova · Italia');
    expect(
      const City(
        id: 1,
        name: 'Cittaprova',
        region: '',
        country: 'Italia',
        latitude: 0,
        longitude: 0,
      ).detail,
      'Italia',
    );
  });

  group('the list of the asset', () {
    const text =
        'homemade-cities\t1\n'
        'P\tItalia\n'
        'P\tProvania\n'
        'R\t0\tRegione di prova\n'
        'R\t1\t\n'
        'C\t101\tCittaprova\t\t0\t45.46\t9.19\t1200000\n'
        'C\t102\tProvacittà\tProvastadt|Provastadt Alt\t1'
        '\t-12.35\t-0.01\t20000\n';

    test('reads countries, regions and cities', () {
      final cities = parseCityList(text);
      expect(cities, hasLength(2));
      final [first, second] = cities;
      expect(first.id, 101);
      expect(first.name, 'Cittaprova');
      expect(first.otherNames, isEmpty);
      expect(first.detail, 'Regione di prova · Italia');
      expect(first.latitude, 45.46);
      expect(first.longitude, 9.19);
      expect(second.otherNames, ['Provastadt', 'Provastadt Alt']);
      expect(second.detail, 'Provania');
      expect(second.latitude, -12.35);
    });

    test('reads a copy with CRLF line endings the same', () {
      final crlf = parseCityList(text.replaceAll('\n', '\r\n'));
      expect(crlf.map((city) => city.detail), [
        'Regione di prova · Italia',
        'Provania',
      ]);
    });

    test('refuses another format', () {
      expect(() => parseCityList('cities\t1\n'), throwsFormatException);
      expect(
        () => parseCityList('homemade-cities\t2\n'),
        throwsFormatException,
      );
      expect(
        () => parseCityList('homemade-cities\t1\nX\tsomething\n'),
        throwsFormatException,
      );
    });
  });

  test('the words of the search', () {
    expect(searchWords("  L'Àquila-Alta  "), ['l', 'aquila', 'alta']);
    expect(
      foldForSearch('Ærøskøbing Śląsk Straße'),
      'aeroskobing slask strasse',
    );
  });

  test('the asset of the app is a list of this format', () {
    // Only its shape: the real names stay out of the tests.
    final cities = parseCityList(File(cityListAsset).readAsStringSync());
    expect(cities.length, greaterThan(40000));
    expect(cities.map((city) => city.id).toSet(), hasLength(cities.length));
    for (final city in cities) {
      expect(city.name, isNotEmpty);
      expect(city.country, isNotEmpty);
      expect(city.latitude.abs(), lessThanOrEqualTo(90));
      expect(city.longitude.abs(), lessThanOrEqualTo(180));
    }
  });
}
