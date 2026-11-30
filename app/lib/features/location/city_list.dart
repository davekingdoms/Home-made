import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'city_list.g.dart';

/// Asset with the cities of A11, made by `tools/geonames/geonames.py` from
/// the data of GeoNames.
const cityListAsset = 'assets/geo/cities.tsv';

/// Least characters written before A11 searches.
const minSearchLength = 2;

/// Most results A11 shows.
const maxSearchResults = 20;

/// A city of the list in the app (`docs/spec/accesso.md`, section 9).
@immutable
class City {
  const new({
    required this.id,
    required this.name,
    required this.region,
    required this.country,
    required this.latitude,
    required this.longitude,
    this.otherNames = const [],
  });

  /// Id of GeoNames.
  final int id;

  /// Name shown: the Italian one when GeoNames has it.
  final String name;

  /// Other names to search by: the local name and the ASCII one.
  final List<String> otherNames;

  /// Region in Italian; empty when GeoNames has none.
  final String region;

  /// Country in Italian.
  final String country;

  /// Coordinates, with 2 decimals.
  final double latitude;
  final double longitude;

  /// The second line of the row: "Regione · Paese", or the country alone.
  String get detail => region.isEmpty ? country : '$region · $country';

  /// Never the name nor the coordinates: this may end up in a log.
  @override
  String toString() => 'City()';
}

/// The cities of the list, in order of population, ready to search.
class CityList {
  new(List<City> cities) : _entries = [for (final city in cities) _Entry(city)];

  final List<_Entry> _entries;

  int get length => _entries.length;

  /// The cities that [text] finds (section 9): none below
  /// [minSearchLength] characters; a city is found when every word written
  /// begins a word of one of its names, ignoring case, accents, apostrophes
  /// and hyphens. First the cities whose name begins with the text, then the
  /// others, each part in order of population; at most [maxSearchResults].
  List<City> search(String text) {
    final words = searchWords(text);
    final whole = words.join();
    if (whole.length < minSearchLength) return const [];
    final first = <City>[];
    final then = <City>[];
    for (final entry in _entries) {
      if (!entry.matches(words)) continue;
      if (entry.startsWith(whole)) {
        first.add(entry.city);
        if (first.length == maxSearchResults) break;
      } else if (then.length < maxSearchResults) {
        then.add(entry.city);
      }
    }
    return [...first, ...then].take(maxSearchResults).toList();
  }
}

/// A city with its names prepared for the search.
class _Entry {
  new(this.city) : _starts = _startsOf(city);

  final City city;

  /// For each name, from each of its words to its end, without separators:
  /// "L'Aquila" gives "laquila" and "aquila".
  final List<List<String>> _starts;

  static List<List<String>> _startsOf(City city) => [
    for (final name in [city.name, ...city.otherNames])
      if (searchWords(name) case final words when words.isNotEmpty)
        [for (var i = 0; i < words.length; i++) words.sublist(i).join()],
  ];

  /// Whether every word of [words] begins a word of the same name.
  bool matches(List<String> words) => _starts.any(
    (starts) =>
        words.every((word) => starts.any((start) => start.startsWith(word))),
  );

  /// Whether a name begins with [whole].
  bool startsWith(String whole) =>
      _starts.any((starts) => starts.first.startsWith(whole));
}

/// The words of [text] for the search: lower case, without accents, split
/// at spaces, apostrophes and hyphens.
List<String> searchWords(String text) =>
    foldForSearch(text)
        .split(_separators)
        .where((word) => word.isNotEmpty)
        .toList();

final _separators = RegExp(r"[\s'’‘`´\-‐‑‒–—―.,]+");

/// [text] in lower case and without accents: "Città" is "citta".
String foldForSearch(String text) {
  final lower = text.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_folded[char] ?? char);
  }
  return buffer.toString();
}

/// Latin letters with accents, and a few ligatures, as plain letters.
final Map<String, String> _folded = () {
  const groups = {
    'a': 'àáâãäåāăąǎǟǡǻȁȃȧạảấầẩẫậắằẳẵặ',
    'c': 'çćĉċčƈ',
    'd': 'ďđɗḍ',
    'e': 'èéêëēĕėęěȅȇȩẹẻẽếềểễệ',
    'g': 'ĝğġģǧǵ',
    'h': 'ĥħḥ',
    'i': 'ìíîïĩīĭįıǐȉȋịỉ',
    'j': 'ĵǰ',
    'k': 'ķǩ',
    'l': 'ĺļľŀł',
    'n': 'ñńņňŉǹṇ',
    'o': 'òóôõöøōŏőơǒǫǭǿȍȏȫȭȯȱọỏốồổỗộớờởỡợ',
    'r': 'ŕŗřȑȓṛ',
    's': 'śŝşšșṣ',
    't': 'ţťŧțṭ',
    'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗụủứừửữự',
    'w': 'ŵẁẃẅ',
    'y': 'ýÿŷȳỳỵỷỹ',
    'z': 'źżžẓ',
  };
  return {
    for (final MapEntry(key: plain, value: accented) in groups.entries)
      for (final rune in accented.runes) String.fromCharCode(rune): plain,
    'ß': 'ss',
    'æ': 'ae',
    'œ': 'oe',
    'þ': 'th',
    'ð': 'd',
  };
}();

/// Reads the list of [cityListAsset]: countries, regions that point to
/// them, cities that point to the regions (the format is in the docstring
/// of the script). Throws [FormatException] when [text] is not that list.
List<City> parseCityList(String text) {
  // LF as committed; a CRLF copy reads the same.
  final lines = const LineSplitter().convert(text);
  if (lines.isEmpty || lines.first != 'homemade-cities\t1') {
    throw const FormatException('Not a list of cities of version 1');
  }
  final countries = <String>[];
  final regions = <(String, String)>[];
  final cities = <City>[];
  for (final line in lines.skip(1)) {
    if (line.isEmpty) continue;
    final fields = line.split('\t');
    switch (fields) {
      case ['P', final name]:
        countries.add(name);
      case ['R', final country, final name]:
        regions.add((countries[int.parse(country)], name));
      case [
        'C',
        final id,
        final name,
        final others,
        final region,
        final latitude,
        final longitude,
        _,
      ]:
        final (country, regionName) = regions[int.parse(region)];
        cities.add(
          City(
            id: int.parse(id),
            name: name,
            otherNames: others.isEmpty ? const [] : others.split('|'),
            region: regionName,
            country: country,
            latitude: double.parse(latitude),
            longitude: double.parse(longitude),
          ),
        );
      default:
        throw const FormatException('Unknown line in the list of cities');
    }
  }
  return cities;
}

/// Where A11 gets its cities. Tests give an invented list.
abstract interface class CitySource {
  /// The list, ready to search. It may take a while: A11 asks for it only
  /// when its second phase opens.
  Future<CityList> load();
}

/// The list in the app: read from [cityListAsset] and prepared away from
/// the thread of the interface. Kept once loaded.
class AssetCitySource implements CitySource {
  Future<CityList>? _list;

  /// A failed load is not kept: "Riprova" reads the list again.
  @override
  Future<CityList> load() => _list ??= _read();

  Future<CityList> _read() async {
    try {
      final text = await rootBundle.loadString(cityListAsset, cache: false);
      return await compute(_prepare, text);
    } on Object {
      _list = null;
      rethrow;
    }
  }

  static CityList _prepare(String text) => CityList(parseCityList(text));
}

/// The cities of A11. Tests override it.
@Riverpod(keepAlive: true)
CitySource citySource(Ref ref) => AssetCitySource();
