"""Test dello script dell'elenco delle città, con file di GeoNames inventati.

Uso: python3 -m unittest discover -s tools/geonames
"""
import tempfile
import unittest
import zipfile
from pathlib import Path

import geonames


def city(geoname, name, ascii_, lat, lon, country, admin1, population, code="PPL"):
    """Riga di cities*.txt: id, nome, ascii, alternativi, lat, lon, classe, codice,
    paese, altri paesi, admin1-4, popolazione, quota, dem, fuso, data."""
    return "\t".join([str(geoname), name, ascii_, "", lat, lon, "P", code, country, "",
                      admin1, "", "", "", str(population), "", "0", "Europe/Rome",
                      "2026-01-01"])


def alternate(row_id, geoname, lang, name, preferred="", short="", colloquial="",
              historic=""):
    """Riga di alternateNamesV2.txt."""
    return "\t".join([str(row_id), str(geoname), lang, name, preferred, short,
                      colloquial, historic, "", ""])


WORLD = [
    city(101, "Cittaprova", "Cittaprova", "45.4649", "9.1895", "IT", "01", 1200000),
    city(102, "Provastadt", "Provastadt", "48.135", "11.585", "XD", "02", 1500000),
    city(103, "Villeprove", "Villeprove", "-12.3456", "-0.005", "XF", "", 20000),
    city(104, "Cittaprova Marina", "Cittaprova Marina", "45.1", "9.2", "IT", "01", 30000),
]

ITALY = WORLD + [
    city(105, "Cittaprova Alta in Val di Prova", "Cittaprova Alta in Val di Prova",
         "46.0", "11.0", "IT", "02", 1500),
    city(106, "Borgo di Prova", "Borgo di Prova", "44.0", "10.0", "IT", "02", 999),
    city(107, "Provadorf", "Provadorf", "47.0", "12.0", "XD", "02", 5000),
    city(108, "Rovine di Prova", "Rovine di Prova", "43.0", "12.0", "IT", "02", 2000,
         code="PPLH"),
    city(109, "Doppiavilla", "Doppiavilla", "42.0", "12.0", "IT", "02", 1800),
]

COUNTRIES = [
    "#ISO\tISO3\tISO-Numeric\tfips\tCountry\tCapital\tArea\tPopulation\tContinent\ttld\t"
    "CurrencyCode\tCurrencyName\tPhone\tPostal\tRegex\tLanguages\tgeonameid\tneighbours\tfips2",
    "IT\tITA\t380\tIT\tItaly\t\t1\t1\tEU\t.it\tEUR\tEuro\t39\t\t\tit\t201\t\t",
    "XD\tXDD\t998\tXD\tTestland\t\t1\t1\tEU\t\tEUR\tEuro\t0\t\t\tde\t202\t\t",
    "XF\tXFF\t999\tXF\tProveland\t\t1\t1\tEU\t\tEUR\tEuro\t0\t\t\tfr\t203\t\t",
]

REGIONS = [
    "IT.01\tRegione di prova\tRegione di prova\t301",
    "IT.02\tAltra regione di prova\tAltra regione di prova\t302",
    "XD.02\tTest Region\tTest Region\t303",
]

ALTERNATE = [
    alternate(1, 102, "it", "Provacittà di Baviera"),
    alternate(2, 202, "it", "Provania", preferred="1"),
    alternate(3, 202, "it", "Repubblica di Provania", preferred="1"),
    alternate(4, 202, "it", "Provania breve", preferred="1", short="1"),
    alternate(5, 303, "it", "Regione Prova", preferred="1"),
    alternate(6, 203, "it", "Provelandia antica", preferred="1", historic="1"),
    alternate(7, 203, "de", "Proveland auf Deutsch", preferred="1"),
    alternate(8, 201, "it", "Italia", preferred="1", short="1"),
    alternate(9, 104, "it", "Cittaprova sul Mare", preferred="1", colloquial="1"),
    alternate(10, 109, "it", "Villa Doppia"),
    alternate(11, 109, "it", "Villa Due"),
    alternate(12, 302, "it", "Seconda regione"),
]


def _zip(path, name, lines):
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("iso-languagecodes.txt", "ignorato\n")
        archive.writestr(name, "\n".join(lines) + "\n")


class BuildTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        src = Path(self.dir.name)
        _zip(src / "cities15000.zip", "cities15000.txt", WORLD)
        _zip(src / "cities1000.zip", "cities1000.txt", ITALY)
        _zip(src / "alternateNamesV2.zip", "alternateNamesV2.txt", ALTERNATE)
        (src / "countryInfo.txt").write_text("\n".join(COUNTRIES) + "\n", encoding="utf-8")
        (src / "admin1CodesASCII.txt").write_text("\n".join(REGIONS) + "\n", encoding="utf-8")
        self.lines, self.stats = geonames.build(src)
        self.countries = [line.split("\t")[1] for line in self.lines if line.startswith("P\t")]
        self.regions = [line.split("\t")[1:] for line in self.lines if line.startswith("R\t")]
        self.order = [int(line.split("\t")[1]) for line in self.lines if line.startswith("C\t")]
        self.cities = {int(f[1]): f[2:] for f in
                       (line.split("\t") for line in self.lines if line.startswith("C\t"))}

    def tearDown(self):
        self.dir.cleanup()

    def test_header(self):
        self.assertEqual(self.lines[0], "homemade-cities\t1")

    def test_threshold(self):
        # Il mondo da cities15000, l'Italia anche da cities1000, senza i luoghi
        # storici; nessun'altra.
        self.assertEqual(sorted(self.cities), [101, 102, 103, 104, 105, 106, 109])

    def test_order_by_population(self):
        self.assertEqual(self.order, [102, 101, 104, 103, 109, 105, 106])

    def test_italian_names_of_cities(self):
        # L'unico nome italiano vale anche se non è preferito, e il nome GeoNames
        # resta per la ricerca.
        self.assertEqual(self.cities[102][0], "Provacittà di Baviera")
        self.assertEqual(self.cities[102][1], "Provastadt")
        # Con due nomi non preferiti resta il nome GeoNames.
        self.assertEqual(self.cities[109][0], "Doppiavilla")
        # Un preferito colloquiale non vale.
        self.assertEqual(self.cities[104][0], "Cittaprova Marina")

    def test_italian_names_of_countries_and_regions(self):
        # Paesi in ordine di comparsa: Testland viene prima. Il preferito breve
        # vince; uno storico o in un'altra lingua no.
        self.assertEqual(self.countries, ["Provania breve", "Italia", "Proveland"])
        self.assertIn(["0", "Regione Prova"], self.regions)
        # Regioni: solo il nome preferito.
        self.assertIn(["1", "Altra regione di prova"], self.regions)

    def test_search_names(self):
        # Solo i nomi diversi da quello mostrato.
        self.assertEqual(self.cities[101][1], "")

    def test_regions_and_countries(self):
        country, region_name = self.regions[int(self.cities[105][2])]
        self.assertEqual(region_name, "Altra regione di prova")
        self.assertEqual(self.countries[int(country)], "Italia")
        # Una città senza regione ha la regione vuota, con il suo paese.
        country, region_name = self.regions[int(self.cities[103][2])]
        self.assertEqual(region_name, "")
        self.assertEqual(self.countries[int(country)], "Proveland")

    def test_rounding(self):
        self.assertEqual(self.cities[101][3:5], ["45.46", "9.19"])
        self.assertEqual(self.cities[102][3:5], ["48.14", "11.59"])
        self.assertEqual(self.cities[103][3:5], ["-12.35", "-0.01"])
        self.assertEqual(geonames.round2("0.125"), "0.13")
        self.assertEqual(geonames.round2("-0.125"), "-0.13")

    def test_population(self):
        self.assertEqual(self.cities[106][5], "999")

    def test_write(self):
        out = Path(self.dir.name) / "out.tsv"
        size = geonames.write(self.lines, out)
        data = out.read_bytes()
        self.assertEqual(size, len(data))
        self.assertTrue(data.endswith(b"\n"))
        self.assertNotIn(b"\r", data)
        self.assertEqual(data.decode("utf-8").splitlines(), self.lines)


if __name__ == "__main__":
    unittest.main()
