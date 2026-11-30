# Elenco delle città (A11)

Lo script `geonames.py` produce l'elenco delle città che A11 cerca sul dispositivo ([`docs/spec/accesso.md`](../../docs/spec/accesso.md), sezione 9): `app/assets/geo/cities.tsv`. Solo libreria standard di Python.

## Fonte

[GeoNames](https://www.geonames.org/), licenza [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Dati scaricati il **28 novembre 2026** da `https://download.geonames.org/export/dump/`:

| File | Cosa |
|---|---|
| `cities15000.zip` | città del mondo con almeno 15.000 abitanti, e le capitali |
| `cities1000.zip` | città con almeno 1.000 abitanti (se ne tengono solo le italiane) |
| `admin1CodesASCII.txt` | regioni (primo livello amministrativo) |
| `countryInfo.txt` | paesi |
| `alternateNamesV2.zip` | nomi in altre lingue, per i nomi italiani |

I file scaricati stanno **fuori dal repository**; nel repository ci sono solo lo script, questo README e l'asset generato. L'asset è un estratto ridotto e convertito dei dati di GeoNames: l'attribuzione sta nelle licenze dell'app (`app/lib/features/location/city_license.dart`).

## Cosa tiene

- Tutte le città di `cities15000` e quelle italiane di `cities1000`, senza i luoghi storici, abbandonati o distrutti (codici `PPLH`, `PPLQ`, `PPLW`); i quartieri con un nome proprio (`PPLX`) restano.
- Per ogni città: id GeoNames, nome mostrato, nomi per la ricerca (nome GeoNames e nome ASCII, se diversi da quello mostrato), regione e paese, latitudine e longitudine a 2 decimali (il mezzo lontano dallo zero), popolazione. In ordine di popolazione decrescente.
- **Nome italiano** (lingua `it` di `alternateNamesV2`, mai storico né colloquiale): il nome preferito (tra più preferiti quello breve); per le sole città, se manca il preferito, l'unico nome italiano che GeoNames ha ("Monaco di Baviera"); con due o più nomi non preferiti resta il nome GeoNames. Regioni e paesi: solo il preferito, altrimenti il nome GeoNames.

Formato del file nella docstring di `geonames.py`.

## Comandi

Dalla radice del repository, con i file di GeoNames in una cartella fuori dal repository:

```
python3 tools/geonames/geonames.py <cartella dei file di GeoNames> app/assets/geo/cities.tsv
python3 -m unittest discover -s tools/geonames
```

I test usano file di GeoNames inventati (pochi record): campi, soglia, nomi italiani e arrotondamento.

## Misure (dati del 28 novembre 2026)

43.650 città (10.113 italiane), 2.800 regioni, 244 paesi; 1.116 nomi italiani diversi dal nome GeoNames. Asset di 2.048.071 byte, circa 0,96 MB compresso nell'APK.
