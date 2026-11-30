"""Elenco delle città di A11 dai file di GeoNames (docs/spec/accesso.md, sezione 9).

Uso: python3 tools/geonames/geonames.py SORGENTE app/assets/geo/cities.tsv
SORGENTE è la cartella con i file scaricati a mano da GeoNames (README.md):
cities15000.zip, cities1000.zip, admin1CodesASCII.txt, countryInfo.txt e
alternateNamesV2.zip. Solo libreria standard.

Tiene tutte le città di cities15000 e quelle italiane di cities1000, senza i
luoghi storici, abbandonati o distrutti (PPLH, PPLQ, PPLW). Per ogni città: il
nome italiano (sotto), i nomi per la ricerca (nome GeoNames e nome ASCII, se
diversi), la regione e il paese in italiano, latitudine e longitudine a 2
decimali e la popolazione.

Nome italiano (lingua "it" di alternateNames, mai storico né colloquiale): il
nome preferito, e tra più preferiti quello breve; per le sole città, se manca
il preferito, l'unico nome italiano che GeoNames ha (con due o più nomi non
preferiti resta il nome GeoNames). Regioni e paesi: solo il preferito.

Formato dell'asset (UTF-8, righe separate da LF, campi separati da TAB; nel
pacchetto Android il file è compresso):
  homemade-cities<TAB>1
  P<TAB>nome del paese                          una riga per paese
  R<TAB>indice del paese<TAB>nome della regione  una riga per regione (vuoto se manca)
  C<TAB>id<TAB>nome<TAB>altri nomi (separati da |)<TAB>indice della regione
   <TAB>latitudine<TAB>longitudine<TAB>popolazione
Le città sono in ordine di popolazione decrescente (poi id); gli indici
contano da 0 nell'ordine delle righe del loro tipo.
"""
import argparse
import io
import sys
import zipfile
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

FORMAT = "homemade-cities"
VERSION = 1

# Le città del mondo e quelle italiane più piccole.
WORLD_FILE = "cities15000.zip"
ITALY_FILE = "cities1000.zip"
ITALY = "IT"

# Luoghi storici, abbandonati o distrutti.
EXCLUDED_CODES = {"PPLH", "PPLQ", "PPLW"}


def _rows(lines):
    """Righe TAB di GeoNames, senza i commenti."""
    for line in lines:
        line = line.rstrip("\n").rstrip("\r")
        if not line or line.startswith("#"):
            continue
        yield line.split("\t")


def _zip_lines(path):
    """Righe del file .txt con il nome dello zip (cities1000.zip → cities1000.txt)."""
    with zipfile.ZipFile(path) as archive:
        with archive.open(Path(path).stem + ".txt") as raw:
            yield from io.TextIOWrapper(raw, encoding="utf-8")


def _text_lines(path):
    with open(path, encoding="utf-8") as file:
        yield from file


def round2(value):
    """Coordinata a 2 decimali, con il mezzo arrotondato lontano dallo zero."""
    return str(Decimal(value).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))


def read_cities(path, country=None):
    """Città di un file cities*.zip: id → campi utili. Con country, solo quel paese."""
    cities = {}
    for row in _rows(_zip_lines(path)):
        if country is not None and row[8] != country:
            continue
        if row[7] in EXCLUDED_CODES:
            continue
        cities[int(row[0])] = {
            "id": int(row[0]),
            "name": row[1],
            "ascii": row[2],
            "lat": round2(row[4]),
            "lon": round2(row[5]),
            "country": row[8],
            "admin1": row[10],
            "population": int(row[14] or 0),
        }
    return cities


def read_countries(path):
    """Paesi di countryInfo.txt: codice ISO → (nome, geonameid)."""
    return {row[0]: (row[4], int(row[16])) for row in _rows(_text_lines(path)) if row[16]}


def read_regions(path):
    """Regioni di admin1CodesASCII.txt: "IT.09" → (nome, geonameid)."""
    return {row[0]: (row[1], int(row[3])) for row in _rows(_text_lines(path))}


def italian_names(path, ids, single_ids=frozenset()):
    """Nome italiano per gli id di ids, con la regola del docstring del modulo.

    single_ids sono gli id (le città) per cui, senza un nome preferito, vale
    l'unico nome italiano di GeoNames.
    """
    preferred, others = {}, {}
    for row in _rows(_zip_lines(path)):
        if len(row) < 4 or row[2] != "it":
            continue
        geoname = int(row[1])
        if geoname not in ids:
            continue

        def flag(i):
            return len(row) > i and row[i] == "1"

        if flag(6) or flag(7):
            continue
        if flag(4):
            rank = 0 if flag(5) else 1
            if geoname not in preferred or rank < preferred[geoname][0]:
                preferred[geoname] = (rank, row[3])
        elif geoname in single_ids:
            names = others.setdefault(geoname, [])
            if row[3] not in names:
                names.append(row[3])
    names = {geoname: name for geoname, (_, name) in preferred.items()}
    for geoname, found in others.items():
        if geoname not in names and len(found) == 1:
            names[geoname] = found[0]
    return names


def build(source):
    """Righe dell'asset dalla cartella source, più alcune misure."""
    source = Path(source)
    cities = read_cities(source / WORLD_FILE)
    for geoname, city in read_cities(source / ITALY_FILE, ITALY).items():
        cities.setdefault(geoname, city)
    countries = read_countries(source / "countryInfo.txt")
    regions = read_regions(source / "admin1CodesASCII.txt")

    ids = set(cities)
    ids.update(geoname for _, geoname in countries.values())
    ids.update(geoname for _, geoname in regions.values())
    italian = italian_names(source / "alternateNamesV2.zip", ids, frozenset(cities))

    def localized(name, geoname):
        return italian.get(geoname, name)

    ordered = sorted(cities.values(), key=lambda c: (-c["population"], c["id"]))
    country_index, region_index = {}, {}
    country_lines, region_lines, city_lines = [], [], []
    for city in ordered:
        code = city["country"]
        if code not in country_index:
            name, geoname = countries.get(code, (code, None))
            country_index[code] = len(country_lines)
            country_lines.append(f"P\t{localized(name, geoname)}")
        key = f"{code}.{city['admin1']}"
        if key not in region_index:
            name, geoname = regions.get(key, ("", None))
            region_index[key] = len(region_lines)
            region_name = localized(name, geoname) if name else ""
            region_lines.append(f"R\t{country_index[code]}\t{region_name}")
        shown = localized(city["name"], city["id"])
        others = []
        for other in (city["name"], city["ascii"]):
            if other and other.casefold() != shown.casefold() and other not in others:
                others.append(other)
        fields = [str(city["id"]), shown, "|".join(others), str(region_index[key]),
                  city["lat"], city["lon"], str(city["population"])]
        if any(c in f for f in fields for c in "\t\n\r") or any("|" in o for o in others):
            raise ValueError(f"separatore dentro un campo della città {city['id']}")
        city_lines.append("C\t" + "\t".join(fields))

    lines = [f"{FORMAT}\t{VERSION}", *country_lines, *region_lines, *city_lines]
    stats = {"cities": len(city_lines), "regions": len(region_lines),
             "countries": len(country_lines),
             "italian_cities": sum(1 for c in ordered if c["country"] == ITALY),
             "italian_names": sum(1 for c in ordered
                                  if localized(c["name"], c["id"]) != c["name"])}
    return lines, stats


def write(lines, out):
    """Scrive l'asset; restituisce i byte scritti."""
    data = ("\n".join(lines) + "\n").encode("utf-8")
    Path(out).write_bytes(data)
    return len(data)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("source", help="cartella con i file di GeoNames")
    parser.add_argument("out", help="asset da scrivere (.tsv)")
    args = parser.parse_args(argv)
    lines, stats = build(args.source)
    size = write(lines, args.out)
    print(f"cities {stats['cities']} (Italy {stats['italian_cities']}), "
          f"regions {stats['regions']}, countries {stats['countries']}, "
          f"Italian names that differ {stats['italian_names']}; {size} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
