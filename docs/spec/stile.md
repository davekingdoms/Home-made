# Specifica dello stile

Unica fonte di stile e token dell'app. Da qui si scrive il tema Flutter; i componenti si controllano con i golden test nelle otto combinazioni (4 palette × scuro/chiaro), che fanno anche da catalogo.

Il mockup di riferimento sta fuori dal repository e usa ancora un carattere segnaposto e alcuni colori precedenti: dove differisce, vale questa specifica.

## 1. Principi
- Material 3 con forme **Material 3 Expressive**, look Pixel. **Palette fisse** (niente colori dinamici), scelte da ogni utente: Teal (base), Dollari, Soldi mauriziani, Brescia (bordeaux); tema Automatico, Chiaro o Scuro. La scelta, in Aspetto (I3) insieme alle etichette della casa dell'hub ([`hub.md`](hub.md), sezione 8), vale subito in tutta l'app e si salva nelle preferenze dell'account: `appearance.palette` (`teal`, predefinita, `dollari`, `mauriziani`, `brescia`) e `appearance.theme` (`system`, predefinito, `light`, `dark`), [`schema.md`](schema.md), sezione 3. Una copia sul dispositivo la applica all'avvio a freddo. Nota di Aspetto: "Palette e tema valgono in tutta l'app. Ognuno sceglie i propri: gli altri membri possono usarne altri. Automatico segue il tema del dispositivo. La casa dell'hub resta notturna anche nel tema chiaro."
- Ogni colore è un **ruolo**: le schermate non usano mai codici esadecimali, solo ruoli del `ColorScheme` o dell'estensione `AppColors`.
- **Accessibilità WCAG AA** in tutte e otto le combinazioni, verificata da un test automatico (sezione 11).

## 2. Colori

### 2.1 Ruoli Material 3 per le otto combinazioni
Valori con le correzioni di contrasto della sezione 2.3. `surfaceContainer` è la media in OKLab tra Superficie 1 e 2. `surfaceTint` trasparente: niente tinta di elevazione.

| Ruolo | Teal scuro | Teal chiaro | Dollari scuro | Dollari chiaro | Mauriziani scuro | Mauriziani chiaro | Brescia scuro | Brescia chiaro |
|---|---|---|---|---|---|---|---|---|
| `primary` | #A6EEF6 | #006A73 | #B5E8A9 | #2F6B3E | #D6C2FF | #5B3F8C | #FDB8C4 | #7D1E3A |
| `onPrimary` | #00363C | #FFFFFF | #0E3815 | #FFFFFF | #33175E | #FFFFFF | #4A0E20 | #FFFFFF |
| `primaryContainer` | #00666F | #00666F | #2F6B3E | #2F6B3E | #5B3F8C | #5B3F8C | #7D1E3A | #7D1E3A |
| `onPrimaryContainer` | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF |
| `secondary` | #A6EEF6 | #006A73 | #B5E8A9 | #2F6B3E | #D6C2FF | #5B3F8C | #FDB8C4 | #7D1E3A |
| `onSecondary` | #00363C | #FFFFFF | #0E3815 | #FFFFFF | #33175E | #FFFFFF | #4A0E20 | #FFFFFF |
| `secondaryContainer` | #1F4E53 | #BFE6EA | #2A4F31 | #C6E6C0 | #43345C | #E2D4FB | #572B34 | #FAD2D8 |
| `onSecondaryContainer` | #E3F1F2 | #161D1D | #E5F1E5 | #171D17 | #EDE6F4 | #1D1A22 | #F5E7E9 | #211819 |
| `tertiary` | #A6EEF6 | #A6EEF6 | #B5E8A9 | #B5E8A9 | #D6C2FF | #D6C2FF | #FDB8C4 | #FDB8C4 |
| `onTertiary` | #00363C | #00363C | #0E3815 | #0E3815 | #33175E | #33175E | #4A0E20 | #4A0E20 |
| `tertiaryContainer` | #A6EEF6 | #A6EEF6 | #B5E8A9 | #B5E8A9 | #D6C2FF | #D6C2FF | #FDB8C4 | #FDB8C4 |
| `onTertiaryContainer` | #00363C | #00363C | #0E3815 | #0E3815 | #33175E | #33175E | #4A0E20 | #4A0E20 |
| `error` | #FFB4AB | #BA1A1A | #FFB4AB | #BA1A1A | #FFB4AB | #BA1A1A | #FFB4AB | #BA1A1A |
| `onError` | #690005 | #FFFFFF | #690005 | #FFFFFF | #690005 | #FFFFFF | #690005 | #FFFFFF |
| `errorContainer` | #93000A | #FFDAD6 | #93000A | #FFDAD6 | #93000A | #FFDAD6 | #93000A | #FFDAD6 |
| `onErrorContainer` | #FFDAD6 | #93000A | #FFDAD6 | #93000A | #FFDAD6 | #93000A | #FFDAD6 | #93000A |
| `surface` | #161A1A | #F4FBFA | #161A17 | #F5FBF4 | #18161C | #FBF8FE | #1D1617 | #FEF6F7 |
| `onSurface` | #E3F1F2 | #161D1D | #E5F1E5 | #171D17 | #EDE6F4 | #1D1A22 | #F5E7E9 | #211819 |
| `onSurfaceVariant` | #A9C2C5 | #3F5052 | #AFC4B0 | #41524A | #BDB2CC | #4C4459 | #CEB3B6 | #584044 |
| `surfaceContainerLowest` | #161A1A | #F4FBFA | #161A17 | #F5FBF4 | #18161C | #FBF8FE | #1D1617 | #FEF6F7 |
| `surfaceContainerLow` | #1A2526 | #E7F1F0 | #1B251D | #E8F2E7 | #221E29 | #F0EBF7 | #271C1E | #F9ECEE |
| `surfaceContainer` | #1C2C2E | #E0EDEC | #1E2C21 | #E1EEE0 | #26212E | #EBE4F4 | #2E1F22 | #F6E4E7 |
| `surfaceContainerHigh` | #1E3336 | #DAE9E8 | #213425 | #DBEADA | #2A2434 | #E6DEF1 | #362326 | #F2DDE0 |
| `surfaceContainerHighest` | #24393C | #CBE0DE | #283D2C | #CCE0CB | #332C3F | #DAD0E9 | #422C2F | #EBCFD3 |
| `surfaceDim` | #161A1A | #CBE0DE | #161A17 | #CCE0CB | #18161C | #DAD0E9 | #1D1617 | #EBCFD3 |
| `surfaceBright` | #24393C | #F4FBFA | #283D2C | #F5FBF4 | #332C3F | #FBF8FE | #422C2F | #FEF6F7 |
| `outline` | #5E7477 | #6F8385 | #63776A | #71857A | #6F667E | #7B7289 | #7E6468 | #8A6F73 |
| `outlineVariant` | #24393C | #CBDCDB | #283D2C | #CCDDCB | #332C3F | #DDD5E8 | #422C2F | #EAD5D8 |
| `inverseSurface` | #E3F1F2 | #161D1D | #E5F1E5 | #171D17 | #EDE6F4 | #1D1A22 | #F5E7E9 | #211819 |
| `onInverseSurface` | #161A1A | #F4FBFA | #161A17 | #F5FBF4 | #18161C | #FBF8FE | #1D1617 | #FEF6F7 |
| `inversePrimary` | #00666F | #A6EEF6 | #2F6B3E | #B5E8A9 | #5B3F8C | #D6C2FF | #7D1E3A | #FDB8C4 |
| `shadow` | #000000 | #000000 | #000000 | #000000 | #000000 | #000000 | #000000 | #000000 |
| `scrim` | #000000 | #000000 | #000000 | #000000 | #000000 | #000000 | #000000 | #000000 |
| `surfaceTint` | trasparente | trasparente | trasparente | trasparente | trasparente | trasparente | trasparente | trasparente |
| `testoTerziario` | #8EA1A4 | #566A6C | #94A595 | #566B59 | #938AA2 | #655C73 | #AB9194 | #73585C |
| `banda` | #007781 | #007781 | #387647 | #387647 | #6B4CA0 | #6B4CA0 | #912946 | #912946 |
| `suPrimarioTenue` | #CDF5F9 | #CDF5F9 | #D3F2D6 | #D3F2D6 | #E6DAFB | #E6DAFB | #FEDADF | #FEDADF |
| `avviso` | #E8C872 | #765500 | #E8C872 | #765500 | #E8C872 | #765500 | #E8C872 | #765500 |
| `credito` | #A6EEF6 | #006A73 | #B5E8A9 | #2F6B3E | #D6C2FF | #5B3F8C | #B5E8A9 | #2F6B3E |
| `debito` | #FFB4AB | #BA1A1A | #FFB4AB | #BA1A1A | #FFB4AB | #BA1A1A | #FFB4AB | #BA1A1A |
| `fuoriBilancio` | #FFB072 | #9C4700 | #E9ADE3 | #892784 | #B9D06B | #516000 | #89CEF6 | #025F86 |

**Corrispondenza con i nomi del mockup:** Sfondo = `surface`; Superficie 1 (card) = `surfaceContainerLow`; Superficie 2 (avvisi, rilievo) = `surfaceContainerHigh`; Superficie 3 (elementi interni) = `surfaceContainerHighest`; Primario pieno = `primaryContainer`; Decorazione su primario = `AppColors.banda`; Testo tenue su primario = `AppColors.suPrimarioTenue`; Accento (riempimenti tenui) = `tertiary`/`tertiaryContainer`; Accento per icone, bottoni pieni, interruttori = `primary`; Indicatore selezione = `secondaryContainer`; Testo, secondario, terziario = `onSurface`, `onSurfaceVariant`, `AppColors.testoTerziario`; Bordi = `outline`; Divisori = `outlineVariant`.

**Colori fissi, uguali per tutte le palette:** testo su primario pieno #FFFFFF; badge del contatore #FFB4AB con testo #690005 nel tema scuro, `error`/`onError` nel chiaro; nastro del cantiere #FFC83D / #1F1F1F; codice QR con i moduli #161A1A su fondo #FFFFFF in entrambi i temi (le fotocamere lo leggono meglio).

**Ciambella delle categorie** (`AppColors.ciambella`, solo in [`analisi.md`](analisi.md), G1.4): cinque colori fissi, uguali per tutte le palette, in ordine di importo; "Altre" in `outline`. Almeno 3:1 sulle card e distinguibili per i daltonici.

| Spicchio | Scuro | Chiaro |
|---|---|---|
| `ciambella1` | #338CED | #1F6FCF |
| `ciambella2` | #E76624 | #C9500F |
| `ciambella3` | #00A888 | #008A70 |
| `ciambella4` | #D28E05 | #A87000 |
| `ciambella5` | #E24D8B | #CF3F7F |

### 2.2 Regole d'uso
- **Accento tenue** (`tertiary`): solo come riempimento (biscotto, segnaposti, icona di Finanze) con sopra `onTertiary`. Nel tema chiaro non è mai testo, icona o unico segnale di stato.
- **Testo terziario**: solo su `surface`, `surfaceContainerLow` e `surfaceContainerHigh`; mai su `surfaceContainerHighest` (usare `onSurfaceVariant`).
- **Card in evidenza** (`primaryContainer` con banda diagonale `AppColors.banda`): testo bianco o `suPrimarioTenue`, leggibili anche sopra la banda. È la card del numero principale di una pagina: hub, Analisi, "Il tuo saldo" (C1 e C2), "I tuoi conti" (H1). Dentro, `credito`, `debito` e `onSurface` diventano bianchi, `onSurfaceVariant` e i bottoni di testo `suPrimarioTenue`, il bottone tonale `suPrimarioTenue` con testo `primaryContainer`.
- **Credito e debito:** credito = `AppColors.credito` (= `primary`: accento tenue nel tema scuro, accento pieno nel chiaro; **in Brescia è verde**, #B5E8A9 e #2F6B3E, perché il bordeaux accanto a `debito` si leggerebbe come un debito); debito = `AppColors.debito` (= `error`). Vale per barre e importi dei Saldi e per il conguaglio. **In Movimenti** gli importi seguono il segno: entrate in `credito` con "+", uscite in `onSurface` con "−", **mai `debito`** (una spesa non è un debito); il piano a rate, che non è un movimento, in `onSurfaceVariant` ([`movimenti.md`](movimenti.md), sezione 2). **Il colore non è mai l'unico segnale:** sempre segno +/− e testo ("Devi", "Ti devono", per gli anticipi "Condiviso con Bruno").
- **Fuori dal bilancio** (`AppColors.fuoriBilancio`): titolo, importo ed etichetta delle righe fuori dal bilancio negli elenchi di movimenti. Cambia con la palette, in un colore opposto all'accento e lontano da `credito`, `debito` e `avviso`: arancione in Teal, orchidea in Dollari, verde lime in Soldi mauriziani, azzurro in Brescia. L'etichetta "Fuori dal bilancio" lo dice sempre a parole.
- **Avviso** (`AppColors.avviso`): icone e testi di avvertimento; #E8C872 nel tema scuro, #765500 nel chiaro.

### 2.3 Correzioni rispetto al mockup
- Testo terziario scuro: Teal #7F9598 → #8EA1A4; Dollari #839784 → #94A595.
- Banda decorativa: Teal #007A84 → #007781; Dollari #3B7D4B → #387647.
- Avviso nel tema chiaro: #E8C872 → #765500.
- Token in più usati nel prototipo dell'hub (`text3` #C2D6D8, `mutedVal`, `casaBg`) non diventano ruoli: titoli attenuati = `onSurfaceVariant`; sezioni "in arrivo" = `testoTerziario`; sfondo della casa = colori della casa (sezione 9).

## 3. Carattere e scala tipografica
- **Google Sans Flex** (SIL Open Font License 1.1, uso commerciale consentito), **incluso negli asset**, non scaricato. Licenza OFL in Info › Licenze (`LicenseRegistry`).
- **File:** `app/assets/fonts/GoogleSansFlex.ttf` è un'istanza del file variabile ufficiale (repository google/fonts, `ofl/googlesansflex`) con tre assi fissati ai valori predefiniti, **opsz 18, ROND 0, slnt 0**; restano variabili **`wght`** (pesi del testo) e **`wdth`** (adattamento dell'hub) con gli intervalli interi. Stessi caratteri, stesso nome del file e della famiglia, licenza `OFL.txt` invariata (ammette le versioni modificate; nessun Reserved Font Name). Circa 0,44 MB invece di 3,9. Si rigenera dal file ufficiale con fonttools (4.69.1 l'ultima volta), anche se l'app comincia a usare un altro asse:

  ```
  fonttools varLib.instancer <file ufficiale>.ttf opsz=18 ROND=0 slnt=0 -o app/assets/fonts/GoogleSansFlex.ttf
  ```

  I golden test non devono cambiare: se cambiano, Flutter usava uno dei tre assi fissati.
- **Pesi:** 400, 500, 600. In Flutter si imposta sia `fontWeight` sia `fontVariations: [FontVariation('wght', …)]`.
- **Scala** (dimensione/interlinea in dp, peso):

| Ruolo `TextTheme` | Valori | Uso |
|---|---|---|
| displaySmall | 40/48, 500 | Importo nel Nuovo movimento |
| headlineLarge | 32/40, 500 | Titolo delle schede |
| headlineMedium | 28/36, 500 | Data nell'hub, importi grandi nelle card |
| headlineSmall | 24/32, 500 | Importi nelle card dell'hub con 2 sezioni |
| titleLarge | 22/28, 500 | Titolo dei dettagli e delle sottopagine |
| titleMedium | 17/24, 500 | Nome delle card, controparte |
| titleSmall | 15/20, 500 | Intestazioni di sezione (in `onSurfaceVariant`) |
| bodyLarge | 16/24, 400 | Voci di elenco |
| bodyMedium | 15/22, 400 | Corpo |
| bodySmall | 13/18, 400 | Sottotitoli, descrizioni |
| labelLarge | 14/20, 600 | Bottoni |
| labelMedium | 12/16, 500 | Didascalie, etichette della barra |
| labelSmall | 11/16, 600 | Badge, etichette della casa |

- **Importi:** sempre cifre tabellari (`FontFeature.tabularFigures()`), peso 600 negli elenchi; segno meno tipografico (−).
- **Adattamento senza scorrimento (hub):** prima si stringe la larghezza (`wdth` fino all'85%), poi si riduce la dimensione entro un minimo, poi si tronca con i puntini. Soglie in [`hub.md`](hub.md), sezione 1.
- **Da verificare nei golden test:** peso sull'asse `wght`, cifre tabellari, presenza dell'asse grade.

## 4. Spaziature, raggi, dimensioni
- **Griglia da 4 dp:** 4, 8, 12, 16, 20, 24, 32. Margine laterale delle schermate 16; spazio tra card 12; padding delle card 16 (14 nelle card della griglia dell'hub); spazio tra sezioni 22–24.
- **Raggi (scala M3 Expressive):** 8 barre, chip, piccoli elementi; 12 campi di testo; **16 FAB**; 20 elementi interni; 24 righe di scelta (palette); **28 card, avvisi, gruppi di voci**; **32 card dell'hub e casa**; pillola (metà altezza) per bottoni, chip, segmenti, tessere.
- **Dimensioni:** area toccabile minima 48; bottoni a pillola alti 44 (compatti) o 52–56 (principali); FAB 56; righe di elenco minimo 60–64; barra in alto 64; avatar 48 (hub), 40 (elenchi).
- **Forme fatte a mano:** biscotto (cerchio con 12 lobi) per avatar e contatori; bande diagonali arrotondate.

## 5. Icone
- **Material Symbols Rounded**, peso 400, grado 0, dimensione ottica 24, **contorno**; **piene** solo sulla scheda attiva della barra. Un solo set di icone.
- Dimensioni 24 (barra, voci), 20 (dentro bottoni e tessere), 18 (segnaposti della casa).
- **Da verificare:** pacchetto Flutter e riduzione automatica del font alle sole icone usate nella build di rilascio.

## 6. Animazioni
- Solo Flutter e Material 3, nessuna libreria esterna di animazione.
- **Durate:** 150 ms (stati, piccoli cambi), 300 ms (fogli, espansioni), 500 ms (transizioni di schermata e della casa). Curva "emphasized" di Material 3 (`Easing.emphasizedDecelerate` in entrata, `emphasizedAccelerate` in uscita).
- **Transizioni:** "fade through" tra le schede della barra; "shared axis" orizzontale verso i dettagli; i fogli salgono dal basso. **Indietro predittivo** di Android attivo.
- **Riduci animazioni:** se il telefono lo chiede (`MediaQuery.disableAnimations`), le transizioni diventano dissolvenze brevi e la casa resta ferma.

## 7. Accessibilità
- Contrasto AA: testo ≥ 4,5, testo grande e componenti ≥ 3. Verificato su tutti i ruoli (sezione 11).
- **Testo di sistema:** fino al 200% nelle schermate con scorrimento; nell'hub limitato al 130% (`TextScaler.clamp`).
- Area toccabile minima 48 × 48; etichette `Semantics` su icone e numeri (es. "8 transazioni da classificare"); il colore non è mai l'unico segnale.
- Lettore di schermo: la casa ha un'etichetta descrittiva e ogni stanza toccabile la sua.

## 8. Componenti
Stati per tutti: normale, premuto (livello di stato 10%), focus (10% più anello), disattivato (contenuto `onSurface` al 38%, contenitore al 12%), errore dove ha senso. I livelli di stato sono quelli standard di Material 3.

| Componente | In Flutter | Varianti | Note |
|---|---|---|---|
| Barra di navigazione | `NavigationBar` | 4 schede, badge | Indicatore a pillola `secondaryContainer`, etichette sempre visibili, badge su Movimenti |
| Barra laterale | `NavigationRail` | 4 schede, "+" in cima | Da 600 dp; indicatore a pillola `secondaryContainer`, etichette sempre visibili |
| Barra in alto | `AppBar` | "‹ Finanze" (livello 1), freccia indietro (livello 2) | Avatar solo nell'hub |
| Bottone principale | `FilledButton` | normale, compatto 44 | `primary`/`onPrimary` |
| Bottone tonale | `FilledButton.tonal` | — | `surfaceContainerHighest` con testo `primary` (es. Promemoria) |
| Bottone con contorno | `OutlinedButton` | normale, distruttivo | Bordo `outline`; distruttivo con testo `error` (es. Esci) |
| Bottone di testo | `TextButton` | — | Link "Saldi", "Report" |
| FAB "+" | `FloatingActionButton` | — | 56, raggio 16 |
| Segmented button | `SegmentedButton` | 2–3 segmenti | Pillola, selezione `secondaryContainer` con la spunta; nelle impostazioni la spunta si toglie se un'etichetta non ci starebbe su una riga, e con il testo oltre il 130% tre segmenti vanno uno sotto l'altro |
| Chip filtro | `FilterChip` / `ActionChip` | con freccia | Periodo, conti, filtri |
| Interruttore | `Switch` | — | Acceso `primary` |
| Radio | `Radio` | riga palette con tre pallini, con o senza descrizione | — |
| Campo di testo | `TextField` | normale, errore | Raggio 12 |
| Foglio dal basso | `showModalBottomSheet` | — | Raggio 28 in alto |
| Avviso | personalizzato (`Card` + `ListTile`) | errore, avviso, info | Icona colorata, titolo, sottotitolo, azione a pillola; sfondo `surfaceContainerHigh` |
| Avviso dell'hub | personalizzato | errore, avviso; una riga per testo, a capo nel foglio; con o senza azione | Alto almeno 64, padding 10 (16 a sinistra), raggio 28, `surfaceContainerHigh`; icona 22 per tipo, `titleSmall` e `bodySmall` con 1 tra loro, 12 tra gli elementi; azione a pillola alta 44 `primary`/`onPrimary`; la nuova versione ha l'icona in `primary` e, al posto della pillola, "×" in `onSurfaceVariant` (tocco 48). Accanto, il tasto "+N": tondo 48, `surfaceContainerHigh`, testo `onSurface` 15 peso 600 ([`hub.md`](hub.md), sezione 7) |
| Card | `Card` | normale (`surfaceContainerLow`), in evidenza (`primaryContainer` + banda) | Raggio 28 (32 nell'hub) |
| Card sezione dell'hub | personalizzata | attiva, "in arrivo"; nella griglia con 3 o 4 sezioni | Icona tonda, nome, stato, 2 dati rapidi; nella griglia riempie la cella e i testi si adattano ([`hub.md`](hub.md), sezione 3) |
| Card Finanze dell'hub | personalizzata | normale, "Per iniziare", prima della data di inizio, caricamento | Card in evidenza con una banda a 45° e il grafico a barre degli ultimi 6 mesi ([`hub.md`](hub.md), sezione 3.1) |
| Tessere rapide | personalizzate | biscotto con numero, pillola con valore | Riempiono la cella: biscotto `tertiary` il più grande che ci sta; pillola `surfaceContainerHigh` con tre righe, etichetta, valore e testo ([`hub.md`](hub.md), sezione 3.2) |
| Tessera numerica | personalizzata | — | Etichetta piccola + importo |
| Riga movimento | `ListTile` personalizzato | normale, da classificare, scelta (doppio pannello) | Alta almeno 64, margini 16 (8 in verticale); cerchio 40 con l'icona 22 della macrocategoria su `secondaryContainer`/`onSecondaryContainer`, da classificare su `surfaceContainerHighest`/`onSurfaceVariant`; 14 tra cerchio e testi. Titolo `bodyLarge` su una riga; sottotitolo (fino a due righe) ed eventuale seconda riga (una, con i puntini) `bodySmall` in `onSurfaceVariant`; etichette piccole ("Automatico", "Rata 2/3", "Fuori dal bilancio", "730") `labelSmall` in `onSurfaceVariant` con icona 14; fuori dal bilancio titolo, importo ed etichetta in `fuoriBilancio` (sezione 2.2); la freccia dei giroconti ("Banca Uno → PayPal") è l'icona `arrow_forward` 14, perché il carattere non ha "→". A destra l'importo `bodyLarge` 600 a cifre tabellari, colorato secondo il segno (sezione 2.2), e sotto "tua quota" `bodySmall` in `onSurfaceVariant`. Oltre il 130% di testo l'importo va sotto il titolo. Un'etichetta unica per il lettore di schermo; la riga scelta ha sfondo `secondaryContainer`. Etichette della coda offline: "Da inviare" (icona `schedule`, `onSurfaceVariant`), "Non salvato" e, per un movimento nuovo rifiutato, "Non inviato" (icona `error`, icona e testo in `error`), [`dettaglio.md`](dettaglio.md), sezione 1, e [`inserimento.md`](inserimento.md). Testi in [`movimenti.md`](movimenti.md), D1.5 |
| Barra di selezione | personalizzata | in alto, in basso | La selezione multipla di Movimenti ([`movimenti.md`](movimenti.md), D1.8). **In alto**, al posto della barra e del titolo: alta 64, `surfaceContainerHigh`, "✕" (48) che annulla, **"3 selezionati"** `titleLarge`, a destra il bottone di testo **"Tutti"**. Le righe hanno al posto del cerchio dell'icona una casella: tonda vuota (`radio_button_unchecked` in `onSurfaceVariant`), scelta (cerchio 40 `primary` con la spunta `onPrimary`, riga su `secondaryContainer`), non selezionabile (`block` in `outline`, riga al 60%). **In basso**, al posto della barra di navigazione e del FAB: su `surfaceContainer` il bottone principale alto 52 a tutta larghezza con l'icona `category`, **"Classifica 3 movimenti"**, e sotto una nota `bodySmall` in `onSurfaceVariant` ("Seleziona solo uscite o solo entrate" con il bottone disattivato; "Il piano a rate non si seleziona: si classifica dal suo dettaglio."). Nella classe estesa il contenuto del foglio "Classifica N movimenti" sta nel pannello destro, con il bottone in fondo a destra; niente barra in basso |
| Riga di totale | personalizzata | — | In Movimenti sopra l'elenco (D1.7): su `surfaceContainerLow`, raggio 20, padding 12/16; a sinistra "Tua quota: 812,00 €" (o "Totale: …") `titleMedium` a cifre tabellari, a destra "24 movimenti" `bodySmall` in `onSurfaceVariant`; con i due numeri ("Totale 412,00 € · Tua quota 206,00 €") il conteggio va sotto |
| Grafico delle categorie | personalizzato | barre, ciambella con percentuali, ciambella con importi | [`analisi.md`](analisi.md), G1.4. **Barre:** nome `bodyLarge` e importo 600, sotto la barra alta 8, raggio 4, `primary` su `surfaceContainerHighest`, eventuale nota `bodySmall` in `onSurfaceVariant` con la freccia; righe alte almeno 52. **Ciambella:** 128 di lato, anello di 22, spicchi `ciambella` separati, elenco a destra con il pallino da 10 e righe da 48; sotto i 360 dp o con il testo oltre il 130% l'elenco va sotto. In fondo "Altre N categorie" |
| Colonne dei mesi | personalizzate | — | [`analisi.md`](analisi.md), G1.5: colonne larghe 48 e alte al massimo 100, raggio 8 in alto, quella in cui finisce il periodo `primary`, le altre `outline`; importo sopra (`labelLarge`), mese sotto (`bodySmall`) |
| Colonne dei mesi piccole | personalizzate | — | [`analisi.md`](analisi.md), G1.9: accanto a una riga, colonne larghe 24 e alte al massimo 32, raggio 4, distanza 6, quella in cui finisce il periodo `primary`, le altre `outline`; mese sotto (`labelSmall`), nessun importo: li legge TalkBack |
| Avatar sovrapposti | personalizzati | — | [`riepilogo-saldi.md`](riepilogo-saldi.md), C4: avatar a biscotto da 28 con anello da 2 del colore di sfondo, ognuno 8 sopra il precedente; oltre quattro gli ultimi diventano "+N" |
| Grafico di andamento | personalizzato | normale, nella card in evidenza | [`grafici.md`](grafici.md), sezione 3: alto 168, 40 in alto per ciò che si legge con il dito; linea 2,5 `primary` a curva che non supera mai i valori, sfumatura sotto dal 42% a zero, punto finale di raggio 5,5 con anello 2 del fondo; tratto stimato punteggiato; seconda linea tratteggiata 1,5 `onSurfaceVariant`, con la legenda; valori tondi a sinistra (`labelMedium`, `onSurfaceVariant`) con linee al 28%. Nella card in evidenza tutto `suPrimarioTenue` |
| Pagine da scorrere | personalizzate | — | Seguono il dito, alte quanto la più alta, 300 ms; pallini da 8 `onSurface`, gli altri al 38%, toccabili |
| Scelta nella card in evidenza | personalizzata | — | Due voci in una pillola alta 48 con il bordo `suPrimarioTenue`; quella scelta `primary`/`onPrimary` nel tema scuro, `suPrimarioTenue`/`primaryContainer` nel chiaro |
| Conferma con tasto rosso | `AlertDialog` | normale, con casella, bloccata | Per azioni distruttive o difficili da annullare: titolo `headlineSmall`, testo `bodyMedium`, eventuale casella; "Annulla" bottone di testo, tasto d'azione `error`/`onError`; la bloccata dice il motivo in `error` (icona `error`) e tiene il tasto disattivato ([`dettaglio.md`](dettaglio.md), E1.10). Variante **normale**, con il tasto d'azione `primary`/`onPrimary`, per una modifica non distruttiva: il cambio di data di un movimento manuale ([`inserimento.md`](inserimento.md)) |
| Elenco delle quote | personalizzato | — | Sotto la voce Ripartizione di E1: per riga biscotto 24 con l'iniziale (`labelSmall`), nome `bodyMedium` ("Tu" per sé), sotto `bodySmall` in `onSurfaceVariant` ("ha pagato", "Ex membro"), importo `bodyMedium` 600 a cifre tabellari; righe alte almeno 36, 4 tra loro; un'etichetta per riga per il lettore di schermo |
| Elenco dei membri con spunta e quota | personalizzato | normale, quota a mano, membro non disponibile | La riga di E3: alta almeno 68, biscotto 40, nome `bodyLarge` e nota `bodySmall` in `onSurfaceVariant`; la quota è un tasto largo almeno 84 e alto 36, raggio 12, su `surfaceContainerHighest`, `bodyLarge` 600 a cifre tabellari; sotto la percentuale `labelSmall` in `onSurfaceVariant` e, per la quota a mano, "a mano" `labelSmall` in `primary` con il bordo in `primary` e la "×" (32) per tornare automatica; a destra la casella (44 × 48). Il membro non disponibile è al 50% con la casella disattivata ([`dettaglio.md`](dettaglio.md), E3) |
| Barra dei Saldi | personalizzata | credito, debito | Divisa al centro; `credito`/`debito` su traccia `surfaceContainerHighest` |
| Riga di pagamento | personalizzata | devi (PayPal o "Segna come pagato"), ti deve ("Ricevuto"), tra altri membri (solo testo) | Card del conguaglio di C1 e piano di C2 ([`riepilogo-saldi.md`](riepilogo-saldi.md)): biscotto 40 con l'iniziale, nome `bodyLarge`, sotto il testo `bodySmall` in `onSurfaceVariant` ("Devi 47,30 €", "Bruno ti deve 12,00 €"), importo a cifre tabellari in `debito` o `credito` con il segno, azione a destra (tasto tonale "PayPal" o "Segna come pagato", tasto di testo "Ricevuto"; l'azione larga al massimo 140, su due righe se serve); offline l'azione disattivata e sotto "Serve la connessione"; tra altri membri "Carla → Bruno" con la freccia come icona; nello storico la data e sotto "Segnato a mano" o, con il lucchetto, "Collegato al movimento"; tocco sulla riga → C5. Alta almeno 64 |
| Campo importo | `TextField` in un riquadro | vuoto, attivo, entrata, disattivato | Importi nei fogli e in F2: riquadro `surfaceContainerHigh`, raggio 20, bordo 2 `primary` quando si scrive; importo al centro `headlineMedium` (in F2 e nei salvadanai `displaySmall`) 600 a cifre tabellari con "€" dopo, vuoto "0,00" in `onSurfaceVariant`, entrata in `credito` con "+". Si scrive con la **tastiera numerica del telefono**: tutto il riquadro apre la tastiera, anche quando l'indietro di Android l'ha chiusa e il campo è ancora attivo; l'importo già presente è selezionato e si sostituisce scrivendo. Testo al massimo al 130% |
| Trascina per aggiornare | `RefreshIndicator` | — | — |
| Biscotto (forma) | `ShapeBorder` personalizzato | avatar, contatore | 12 lobi |
| Banda diagonale | decorazione personalizzata | card in evidenza, card dell'hub | — |
| Codice QR | `CustomPainter` (pacchetto `qr`) | — | Riquadro bianco con raggio 16 e margine 8, moduli scuri (colori fissi, sezione 2.1); correzione d'errore media, nessuna immagine al centro |
| Casa dell'hub | `CustomPainter` | etichetta a icona (36, 40 nella classe estesa) o a testo, badge | Disegno e colori nella sezione 9, comportamento in [`hub.md`](hub.md); raggio 32, ferma (si muovono solo il meteo e il cane); toccabile solo lo studio |
| Scena della posizione | `CustomPainter` | — | La scena di A11 (sezione 9.2): casa sulla collina sotto il cielo notturno, luna, stelle e segnaposto sopra il tetto; alta 200, raggio 32, ferma e nascosta al lettore di schermo |

## 9. Casa dell'hub e cielo

### 9.1 Casa
- **Disegno vettoriale nel codice** (`CustomPainter`), eventuali animazioni con Flutter: nessun file immagine e nessuna libreria esterna. Unica eccezione gli **animali della casa**: la loro camminata è un'immagine WebP presa da un generatore di video (sotto, "Cane"). Comportamento, etichette e lettore di schermo in [`hub.md`](hub.md).
- **Un unico sorgente:** un modello 3D, in unità proprie, da cui vengono forme, stanze, zone toccabili e agganci delle etichette. Ogni forma ha un **ruolo colore**; ogni stanza un identificativo e una zona (il suo rettangolo sulla facciata), e quella di una sezione disponibile anche l'aggancio dell'etichetta.
- **Casa delle bambole:** la facciata è aperta e si vede di fronte; la profondità va a 45° verso destra e in alto, ridotta a **0,34** (proiezione obliqua). Il punto (x, y, z) del modello si disegna in (x + (56 − z)·0,34, −y − (56 − z)·0,34).
- **Misure:** interno 200 × 56, muri e tramezzo spessi 8, fondazione alta 6, due piani alti 66 con solai da 8, tramezzo al centro; tetto a due falde a 38° con il colmo lungo la profondità, sporgenza 8 e spessore 5; camino sulla falda di destra.
- **Stanze:** `studio` (in alto a sinistra) = Finanze; `camera` (in alto a destra) libera; `cucina` (in basso a sinistra); `ingresso` (in basso a destra, con la porta). In giardino la cuccia, senza stato, e due alberi. Davanti alla cuccia il **nastro del cantiere** finché la sezione Animali è in lavorazione: due paletti (`mobileScuro`) e un nastro `nastroGiallo` con sette strisce oblique `nastroNero`, un po' più basso a destra; non reagisce al tocco. Dove la sezione è aperta ([`hub.md`](hub.md), sezione 9) il nastro non si disegna e la cuccia si tocca.
- **Luce = la sezione esiste.** La stanza di una sezione disponibile è **accesa e arredata, sempre**; le altre sono buie e vuote, senza arredi. "Qualcosa da fare" non si vede nella casa: sta nel badge e nei dati rapidi della sezione.
- **Luce gialla, uguale in tutte le palette:** #FFC94D. Fondo, lato e pavimento della stanza accesa = ruoli `buioFondo`, `buioLato`, `buioPav` mescolati in OKLab con la luce al 50%, 40% e 58%; vetro acceso #FFF0C2; alone della luce al 18% di notte, al 12% all'alba e al tramonto, all'8% di giorno; paralume #FFD978. Monitor e salvadanaio restano in `accento`.
- **Arredi dello studio:** finestra, tappeto, scrivania con monitor, lampada e salvadanaio, sedia girata verso la scrivania, pianta nell'angolo.
- **Tocco** solo sulle stanze delle sezioni disponibili. Nella fase 1 nessuna animazione oltre lo stato premuto.
- **Scena a livelli**, dal fondo: cielo, stelle e luna di notte oppure il sole, collina, alberi lontani, prato, fascia davanti, ciuffi, casa, cane, cuccia con il nastro e albero davanti, zone toccabili, etichette. Su una card larga L e alta A (dp):
  - **Casa:** scalata di s = min((L − 168) / larghezza del corpo, 0,74·A / altezza della casa col giardino), mai negativa; corpo centrato in orizzontale, base della casa a 0,07·A dal fondo. Il corpo è la casa senza alberi e cuccia, con 6 unità per lato.
  - **Cielo:** disegnato 358 × 300, copre la card ed è centrato; sfumatura dal cielo dell'ora in alto a quello in basso (sezione 9.4; di notte dal cielo notturno al cielo notturno basso); due bande diagonali a 45° larghe 130, la seconda al 70%, tutte e due più leggere di giorno, all'alba e al tramonto.
  - **Stelle** (`stelle`): a densità costante, L · (altezza del cielo sopra la collina) / 7000 arrotondato per difetto; a 10 dp dai lati e dall'alto, 12 sopra la collina, 30 tra loro, lontane dalla luna più di 18 oltre il suo raggio; raggi da 1,1 a 1,6.
  - **Luna:** agganciata alla card e mai tagliata: centro in (0,74·L, max(40, 0,11·A)), raggio 13·max(1, lato corto/406); disco `accento` con lo spicchio tagliato da un disco `banda1`.
  - **Sole** (sezione 9.4), dello stesso raggio: di giorno dove di notte sta la luna; all'alba a 0,26·L e al tramonto a 0,74·L, più basso: y = max(y della luna, min(0,36·A, cima del tetto − 2,4 raggi)), così non finisce mai dietro la casa. Due aloni, di 2,1 e 1,45 raggi, al 18% e al 22%.
  - **Terreno:** tre onde da bordo a bordo: collina (`collina`), prato (`terra`), fascia davanti (`terraFronte` al 60%). Ombre a terra al 45%.
  - **Ciuffi** (`verdeLuce`): uno ogni 2600 dp² di prato arrotondato per difetto, mai dietro la casa, ad almeno 26 dp tra loro. **Alberi lontani** (`pianta`, tronco `mobileScuro`) sulla collina ai due lati della casa, ad almeno 44 dp tra loro, al più max(2, L/130 arrotondato per difetto): quelli che trovano posto.
  - Le posizioni di stelle, ciuffi e alberi lontani vengono da un generatore deterministico che parte dalla misura della card: stessa misura, stessa scena.
  - **Etichette** in dp, non scalate con la casa, **fuori dalla stanza**: a sinistra per le stanze di sinistra, a destra per quelle di destra, centrate sull'altezza della stanza e a 8 dp dal muro.
- **Cane** (dalla PR 12.4b; regole in [`animali.md`](animali.md), sezione 3): il cane della casa, se ha una camminata, **a ogni ora, con il sereno, il nuvoloso o la nebbia** (che sta dietro la casa; non con pioggia o neve); di notte cammina anche lui, con i colori della notte, finché non c'è la posa che dorme.
  - **Immagine:** una per mantello, senza e con il peluche, con i fotogrammi di un ciclo del passo (26, con il peluche 33) in 8 colonne, il cane di profilo verso destra con le zampe sul bordo basso del fotogramma (`app/assets/pets/`, scritte da `tools/animali/sprite.py`).
  - **Misura e posto:** fotogramma alto 30 unità del modello (il cane è alto quanto la cuccia), zampe a terra (y = −6) alla profondità z = 60, poco davanti alla facciata: passa davanti alla casa e dietro la cuccia, il nastro e l'albero davanti.
  - **Passo:** i fotogrammi cambiano 24 volte al secondo (un ciclo dura poco più di un secondo); a ognuno il cane avanza di 0,0327 altezze del fotogramma, 0,02 con il peluche: quanto arretrano le zampe a terra, che così non scivolano. Entra da sinistra appena fuori dalla card, la attraversa ed esce a destra; resta fuori da 20 a 40 secondi, a caso, poi torna da destra a sinistra, specchiato, e così via. Fuori scena, con il cielo fermo, nessuna animazione.
  - **Colori:** quelli dell'immagine di giorno; all'alba e al tramonto ogni canale moltiplicato verso l'arancio del cielo `casaSunsetSky` al 12% (1 − 0,12·(1 − canale dell'arancio / canale più alto)); di notte luminosità al 55% per il Miele, al 145% per il Nero e al 105% per il Marrone (quelli scuri si schiariscono, o sparirebbero sulle stanze buie); con il peluche Nero e Marrone vanno invece al 60% e ogni canale sale del 14% e del 10% del massimo, così si schiarisce il cane e non il bianco del peluche; saturazione al 60% e ogni canale moltiplicato al 25% verso il cielo notturno basso della palette (stessa formula); con il nuvoloso o la nebbia, di giorno, all'alba e al tramonto, saturazione al 75%.
  - Il cane non reagisce al tocco e il lettore di schermo non lo legge.
- **Sotto 180 dp di altezza** la card non disegna nulla.
- Il disegno si ripensa quando arrivano stanze o moduli nuovi.

### 9.2 Colori della casa (regola decisa, valori da rifinire)
- **Base: ruoli Teal notturni.** Le altre combinazioni si **calcolano nel codice**:
  - **Palette:** rotazione della tinta in OKLCH di (tinta del primario della palette − tinta del primario Teal), luminosità e croma invariate (croma ridotta se esce dal gamut sRGB); i ruoli quasi grigi (croma < 0,008) non si ruotano.
  - **Giorno:** L' = 0,20 + 0,80·L, croma invariata.
  - **Alba e tramonto:** media in OKLab tra notte e giorno, poi 12% verso #E07A3C.
- **Ruoli (Teal, notte):** ombra #0A1011 · terra #173B3E · terraFronte #0D2729 · terraLato #0A1F21 · collina #162A2C · muro #1E3A3D · muroOmbra #162D30 · muroLuce #2B4A4E · cornice #3E6A6F · ringhiera #6E979B · tetto #00666F · tettoOmbra #003D44 · timpano #00525A · buioFondo #1A2A2C · buioLato #152325 · buioPav #203335 · accFondo #2F7177 · accLato #28656B · accPav #3A8A90 · vetroAcceso #D2F7FB · alone #A6EEF6 · arredo #2A4245 · arredoOmbra #203538 · arredoChiaro #3A5558 · arredoLuce #4E6B6E · mobile #0F3337 · mobileScuro #0B2427 · vetroSpento #24393C · vetroScuro #0F2326 · porta #00525A · accento #A6EEF6 · accento2 #7FD4DE · verde #1F5A5F · verdeLuce #2A6E73 · pianta #1F4A4E · cucciaTetto #245A5F · banda1 #00444B · banda2 #005A63 · stelle #C2D6D8.
- **Cielo notturno:** Teal #111718, Dollari #121712, Soldi mauriziani #141218, Brescia #181112.
- **Cielo notturno basso:** Teal #112629, Dollari #18261A, Soldi mauriziani #231D2D, Brescia #2E1A1D.
- **Nel codice** il cielo notturno è un token per palette (`casaNightSky` in `lib/theme/tokens.dart`), portato da `CasaColors` come `nightSky`; un test lo confronta con la riga sopra. Lo stesso vale per il cielo notturno basso (`casaNightSkyLow`, portato come `nightSkyLow`). La luce gialla della sezione 9.1 è nei token `casaLight`, `casaLitGlass` e `casaLampShade`, con le quantità `casaLitBackAmount`, `casaLitSideAmount`, `casaLitFloorAmount` e `casaGlowOpacity` (con `casaGlowOpacityDawn` e `casaGlowOpacityDay` per l'alba e il giorno); l'arancio del cielo della sezione 9.4 è `casaSunsetSky`, la neve `casaSnowDay`, `casaSnowDusk` e `casaSnowNight`. `CasaColors.of(palette, ora, meteo)` porta i colori di un'ora e di un meteo: il cielo (`CasaSky`: alto, basso, due bande e la loro opacità), il sole, l'opacità dell'alone, i colori del meteo (`CasaWeatherColors`); il tema porta la notte serena e l'hub chiede ora e meteo con `at`; `CasaColors` calcola da lì `litBack`, `litSide` e `litFloor`. Li usa la **casa dell'hub**. Oggi non sono usati dalla casa dell'hub i ruoli `terraLato`, `ringhiera`, `arredo`, `arredoOmbra`, `accFondo`, `accLato`, `accPav`, `vetroAcceso`, `alone` e `vetroScuro`: restano per la regola e per la fase 1b.
- Il cielo notturno lo usa già la **scena della posizione** (A11), sempre notturna, anche nel tema chiaro, con i ruoli della palette dell'utente: cielo → cielo notturno; stelle e luna → `stelle` (lo spicchio tagliato con il colore del cielo); collina → `terra`; muro → `muro`; tetto → `tetto`; finestra → `vetroAcceso`; porta → `porta`; segnaposto → `accento`, con il foro in `tettoOmbra`. La scena misura 358 × 200 dp e resta a misura fissa e centrata: più larga, cielo e collina si estendono a tutta la larghezza e le stelle si spostano in proporzione; più stretta, la scena si riduce. Ferma, nessuna animazione.
- Le tabelle delle 9 combinazioni (3 palette × notte, alba, giorno) si generano dalla regola e diventano golden test. Il tramonto ha i colori dell'alba.

### 9.3 Fase 1
Nella fase 1 la casa era **solo notturna**, anche nel tema chiaro, con lo studio acceso e arredato e le altre stanze buie e vuote. Il permesso di posizione si chiede già dalla fase 1 (sezione 9.4). Il cielo con l'ora reale arriva per primo; finché non arriva il meteo il cielo è sempre sereno.

### 9.4 Cielo variabile (fase 1b)
- Il cielo segue l'**ora reale**, non il tema dell'app; cambia all'alba e al tramonto.
- **Le ore** vengono dall'altezza del sole sull'orizzonte nel luogo del cielo: **notte** sotto −6° (crepuscolo civile), **giorno** sopra +6°, in mezzo **alba** se il sole sale e **tramonto** se scende. Così la notte polare e il sole di mezzanotte vengono da sé.
- **Quando si controlla:** solo quando l'hub torna in vista (apertura dell'app, ritorno in primo piano, chiusura della schermata sopra l'hub); nessun timer. Il cambio dell'ora mentre l'hub è aperto si vede al prossimo ingresso.
- **Sempre in palette:** notte = cielo scuro con bande, luna e stelle; giorno = stessa tinta delle bande più chiara (OKLCH: luminosità 0,60 e croma 0,055 in alto, 0,80 e 0,036 in basso; bande 0,64/0,05 e 0,69/0,045 al 50%), sole e bande accennati; alba e tramonto = a metà in OKLab tra notte e giorno, poi verso l'arancio #E8804A (10% in alto, 22% in basso, 12% e 16% sulle bande, bande al 70%), sole basso e un bagliore arancio sull'orizzonte (gradiente radiale dal punto della collina sotto il sole, arancio al 34% verso lo 0%, raggio 0,9 del lato lungo).
- **Sole:** l'`accento` dell'ora mescolato in OKLab al 55% con il bianco; all'alba e al tramonto poi al 35% con l'arancio.
- **Meteo:** sereno, nuvoloso, pioggia, nebbia, neve (da dove arriva e quando si chiede: [`meteo.md`](meteo.md)). Con qualunque meteo che non sia sereno il cielo tiene il 40% della croma (in OKLab, stessa luminosità) e le bande metà della loro opacità.
- **Colori del meteo**, dal cielo già ingrigito: nuvole lontane = metà tra alto e basso del cielo +0,05 di luminosità, al 70%; nuvole vicine = alto del cielo +0,10 (+0,08 di notte), al 95%; gocce = basso del cielo con metà della croma, +0,22 (+0,14 di giorno), al 75%; nebbia = basso del cielo +0,12 (+0,07 di giorno); luminosità mai sopra 0,97. Neve: `casaSnowDay` #F2F5F5, `casaSnowDusk` #E6E2DE all'alba e al tramonto, `casaSnowNight` #C9CFCF; in ombra il 35% e sui fianchi il 55% verso l'alto del cielo; i fiocchi al 90%.
- **Cosa si vede:** luna, sole e stelle solo con sereno e nuvoloso (con il nuvoloso un terzo delle stelle, il bagliore dell'orizzonte al 20% e una nuvola in più sotto la luna o il sole); nuvole con nuvoloso, pioggia e neve (quattro lontane e tre vicine, quattro vicine con pioggia e neve); la nebbia è un velo dalla collina in giù e quattro banchi; pioggia e neve coprono la card.
- **Pioggia, neve e nebbia stanno dietro la casa**, mai davanti; la neve si posa su falda destra del tetto, camino, prato, collina, cuccia e alberi, e il prato si vede appena. Pioggia e neve cadono, nuvole e nebbia si spostano piano, a **24 fotogrammi al secondo**; **mai ferme**, nemmeno con "riduci animazioni". Pioggia: un periodo di 48 dp ogni 0,5 s, un po' obliqua; neve: 36 dp ogni 3 s e un'oscillazione di ±3 dp in 4 s; nuvole vicine ±24 dp in 60 s, lontane ±18 dp in 90 s; nebbia ±30 dp in 30 s, avanti e indietro. Al massimo circa 200 gocce o fiocchi su una card del telefono. Le animazioni, anche quella del cane (sezione 9.1), si fermano quando l'hub è coperto da un'altra schermata o l'app è in background; con il sereno il cielo non ha animazioni. La casa non cambia misura con il meteo.
- **Alba e tramonto** calcolati sul telefono (formula astronomica, offline).
- **Posizione del telefono**, per utente. Approssimativa (`ACCESS_COARSE_LOCATION`), mai in background; permesso chiesto al primo avvio (creazione o ingresso nella casa) già dalla fase 1, modificabile in Aspetto › Posizione (I3.1, [`hub.md`](hub.md), sezione 8.1); se negato, città scelta a mano.
- **Luogo del cielo**, dalla scelta di A11 su questo dispositivo: la **città** scelta; oppure la **posizione del dispositivo**, letta senza mai chiedere il permesso (l'ultima nota al sistema, altrimenti una nuova a bassa precisione), arrotondata a un decimale e salvata sul dispositivo con l'ora; se ha meno di un'ora non si rilegge. Senza permesso o senza posizione (anche dopo "Solo questa volta") vale l'ultima salvata; senza nessuna, un **punto fisso del fuso orario**: latitudine 42°, longitudine = scarto dal tempo universale in minuti / 4. Il punto fisso vale anche per il primo disegno dell'hub, prima che il luogo sia letto.
- **"Cielo e meteo"** (Aspetto, I3, dalla 12.3; [`hub.md`](hub.md), sezione 8): spento, o con A11 saltata o "Nessuna" in Posizione, la casa resta nella **notte serena** della fase 1, senza leggere ora, posizione e meteo. Acceso con la posizione o una città.
- **Privacy:** coordinate arrotondate (circa 10 km), solo sul telefono e verso la Edge Function del meteo, che le arrotonda di nuovo e le passa a MET Norway; **mai salvate su Supabase** né scritte nei log. Da dichiarare nella sezione sulla sicurezza dei dati di Google Play dal primo rilascio.
- **Meteo: MET Norway** (Locationforecast 2.0): gratuito anche per uso commerciale (CC BY 4.0), nessuna chiave, User-Agent con nome dell'app e contatto obbligatorio (mai un'email personale nel codice), attribuzione in Info › Licenze. Al massimo una richiesta l'ora, con l'ultimo dato salvato nel frattempo; senza rete o senza dato, cielo sereno. I termini chiedono che le app mobili non chiamino l'API direttamente: il telefono chiede il meteo alla **Edge Function `weather`**, con una cache, che riceve la posizione arrotondata a un decimale e non la salva; lo User-Agent con il contatto è il secret `MET_USER_AGENT` della funzione. Dettagli in [`meteo.md`](meteo.md).

## 10. Corrispondenza con Flutter
- `ThemeData(useMaterial3: true, colorScheme: …, textTheme: …, extensions: [AppColors(…), CasaColors(…)])`, uno per ciascuna delle otto combinazioni, costruiti da una tabella in `lib/theme/tokens.dart` copiata dalla sezione 2.1.
- `ColorScheme(brightness: …)` con tutti i ruoli della tabella (nessun `fromSeed`: palette fisse).
- `AppColors extends ThemeExtension`: `testoTerziario`, `banda`, `suPrimarioTenue`, `avviso`, `credito`, `debito`, `fuoriBilancio`, `nastroGiallo`, `nastroNero`, `ciambella`.
- `CasaColors extends ThemeExtension`: i ruoli della casa per palette e ora, calcolati con la regola della sezione 9.2.
- `textTheme` dalla sezione 3 con `fontFamily: 'GoogleSansFlex'`; temi dei componenti (`navigationBarTheme`, `navigationRailTheme`, `cardTheme`, `filledButtonTheme`, `segmentedButtonTheme`, `chipTheme`, `floatingActionButtonTheme`, `bottomSheetTheme`, `inputDecorationTheme`) con raggi e colori delle sezioni 4 e 8.
- `pageTransitionsTheme`: indietro predittivo su Android; transizioni della sezione 6.
- Palette e tema scelti dall'utente stanno in cima all'app (salvati nelle preferenze dell'account, sezione 1) e si applicano subito a tutte le schermate.

## 11. Verifica dei contrasti
Lo script `tools/contrasti/contrasti.py` legge la tabella della sezione 2.1 e calcola il contrasto WCAG su 29 coppie per combinazione, più i cinque colori della ciambella: 272 controlli, tutti superati con i valori attuali. Va eseguito in CI a ogni modifica dei token, insieme ai golden test:

```
python3 tools/contrasti/contrasti.py docs/spec/stile.md
```

## 12. Ancora aperto
- Valori fini della casa e del cielo (luminosità del giorno, quantità di arancio, croma del maltempo): nella fase 1b.
- Verifiche tecniche: font variabile in Flutter, pacchetto delle icone, termini di MET Norway (proxy per le app mobili e uso con molti utenti).

## 13. Logo e icona dell'app
- **Segno:** una casa con gli angoli arrotondati, la porta ritagliata nella base e **una finestra accesa** nella luce gialla dell'hub (`casaLight`, #FFC94D, sezione 9.1). Niente simboli delle finanze: l'app avrà anche le altre sezioni. Geometria unica, nelle 108 unità di un'icona adattiva di Android, in `tools/logo/logo.py`; gli SVG di riferimento in `tools/logo/out/` (anche per iOS e Pages).
- **Logo nell'app** (`AppLogo`): la casa su un biscotto nei ruoli della palette dell'utente, `primary` con la casa in `onPrimary`, nelle card in evidenza `tertiary` con la casa in `onTertiary`; la finestra sempre gialla. La casa è larga il 57,5% del biscotto. Lo usano la schermata d'avvio, A1 e A2.
- **Icona di Android:** icona adattiva con colori fissi della palette Teal, perché l'icona non può seguire la palette di ognuno: fondo `primaryContainer` (#00666F), casa `tertiary` (#A6EEF6), finestra gialla. Per Android 24 e 25 PNG rotondi ricavati dagli stessi SVG.
- **Variante di `dev`:** lo stesso segno con il **nastro del cantiere** (`nastroGiallo` e `nastroNero`) in diagonale sull'angolo in basso a destra, così "Home-made dev" si distingue da "Home-made".
- **Icona monocroma** (icone a tema di Android 13 e successivi): la sola sagoma, con porta e finestra ritagliate; in `dev` il nastro inverte la sagoma dove la attraversa.
- **Schermata di lancio:** fondo `surface` della palette Teal (#F4FBFA nel tema chiaro, #161A1A nello scuro), il colore della prima schermata dell'app; da Android 12 il sistema ci mette al centro l'icona.
