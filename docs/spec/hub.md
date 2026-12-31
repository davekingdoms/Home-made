# Hub

Specifica dell'hub (B1), la schermata d'ingresso, del foglio degli avvisi (B2) e delle etichette della casa in Aspetto (I3). Colori, misure di base e disegno della casa in [`stile.md`](stile.md); rotte e classi di larghezza in [`navigazione.md`](navigazione.md); funzioni di lettura in [`schema.md`](schema.md), sezione 10. Esempi inventati.

## 1. Principi
- L'hub mostra **solo le sezioni disponibili**, nell'ordine fisso Finanze, Dispensa, Documenti, Animali: oggi solo Finanze, più Animali dove la sua funzione in sviluppo è accesa (sezione 3.3; [`impostazioni.md`](impostazioni.md), I1). I layout per 1, 2, 3 e 4 sezioni sono pronti e provati con sezioni di prova, che stanno solo nei test e nel catalogo dei componenti.
- Dall'alto: **intestazione**, **casa**, **avvisi** quando ce ne sono, **sezioni**. Nessuna barra di navigazione.
- **Senza scorrimento** (unica eccezione nella sezione 5), con il testo di sistema limitato al 130%. Nessuna animazione e nessun "trascina per aggiornare".
- **Righe singole** (data, nome della casa, importi, etichette) che non ci stanno: prima si stringe la larghezza delle lettere (95, 90, 85%), poi la dimensione scende quanto serve, mai sotto i 10 dp, poi si tronca con i puntini. L'altezza della riga non cambia.

## 2. Intestazione
- Margini 8 in alto, 6 a sinistra, 4 a destra dentro il margine dello schermo; a sinistra una colonna con 4 dp tra le righe, a destra l'avatar. Altezza fissa per il testo dato: 72 dp al 100%, 108 con il chip.
- **Data** in `headlineMedium`: "Sab 21 nov" (giorno della settimana abbreviato con l'iniziale maiuscola, giorno, mese di tre lettere minuscolo). È la data locale del telefono; cambia al ritorno in primo piano e alla mezzanotte locale, con un solo timer.
- **Nome della casa** in `titleMedium` e `onSurfaceVariant`, una riga: "Casa Esempio". **Nessun saluto.** Finché non è noto la riga resta vuota.
- **Chip di stato**, solo quando serve (sezione 6): alto 28, raggio 14, `surfaceContainerHigh`, icona `cloud_off` da 16 e testo 12 peso 500 in `onSurfaceVariant`.
- **Avatar** da 48: la foto del profilo nel biscotto; senza foto, o se non si carica, l'iniziale del nome. Finché il profilo non è letto, l'iniziale del nome salvato con lo stato dell'avvio. È un tasto, "Impostazioni e profilo", che apre I1.

## 3. Sezioni
Griglia a 3 colonne con 12 dp tra le celle.

| Sezioni | Layout |
|---|---|
| 1 | card grande (2 colonne × 2 righe) e a destra due tessere, biscotto sopra e pillola sotto |
| 2 | due volte lo stesso layout, uno sotto l'altro, più basso e senza grafico |
| 3 | card sezione su 2 colonne; la terza centrata, larga una colonna |
| 4 | card sezione 2 × 2 |

Con 3 o 4 sezioni ogni card ha icona, nome e due dati rapidi.

### 3.1 Card grande di Finanze
- Card in evidenza, raggio 32, padding 16/18 (20/22 nella classe estesa). Banda: pillola in `AppColors.banda` ruotata di 45°, 90 × 320 a (90, −60) dall'angolo in alto a sinistra (nella estesa 110 × 420 a (150, −80)).
- **"Finanze"** in `titleLarge` e icona `arrow_outward` da 22. Senza banche collegate, sotto il nome, la pillola **"Per iniziare"**. Banca collegata = almeno un proprio conto `bank`, `card` o `paypal` non archiviato.
- **"Le tue spese di dicembre"** (mese della data dei dati) e l'importo: spese condivise più personali del mese, da `my_spending_by_month`. Importo in `headlineMedium` (`headlineLarge` nella estesa).
- **Grafico:** sei barre, dal mese più vecchio, alte al massimo 44 (64 nella estesa) con 8 dp tra loro (10), raggio 8, in `AppColors.banda`; l'ultima in `tertiary`. Altezza = valore / massimo, almeno 6 dp; un mese negativo vale 0. Nascosto se i sei mesi valgono tutti 0, prima della data di inizio e se restano meno di 20 dp.
- Tocco → C1. Lettore di schermo, un solo nodo: "Finanze, Le tue spese di dicembre: 1.553,30 €" (con "Per iniziare" dopo "Finanze", quando c'è).

### 3.2 Tessere
- **Biscotto:** il più grande che sta nella cella, in `tertiary`; numero da `unclassified_count()`, "99+" da 100, e "da classificare", su due righe se non ci sta su una: le parole non si spezzano. Sotto 96 dp di lato solo il numero. Tocco → D1. Lettore: "8 transazioni da classificare" (il numero vero, anche oltre 99; "1 transazione").
- **Pillola:** riempie la cella, `surfaceContainerHigh`, tre righe centrate: etichetta, valore, testo. Lettore: "Il tuo saldo: −47,30 €, Devi".

| Membri attivi | Etichetta | Valore | Testo | Tocco |
|---|---|---|---|---|
| 1 | "I tuoi conti" | `my_accounts_total()`; senza banche, solo se il saldo iniziale dei contanti è indicato, altrimenti "—" | "saldo" | H1 |
| 2 o più | "Il tuo saldo" | proprio saldo netto, con il segno | "Devi" (`debito`), "Ti devono" (`credito`), "In pari" (0,00 €, `onSurface`); in debito con più di un pagamento del piano dei Saldi "Devi · 2 pagamenti" | C2 |

Il numero dei pagamenti viene dal piano dei pagamenti di C2 ([`riepilogo-saldi.md`](riepilogo-saldi.md), sezione 0), calcolato nell'app dai saldi di `member_balances()`.

### 3.3 Animali (in sviluppo)
Solo con la funzione "Animali" accesa ([`animali.md`](animali.md), sezione 4); tutto apre M1. I numeri vengono da `my_pet_summary()` con il giorno e l'ora del telefono, letti con quelli dell'hub e di nuovo a mezzanotte; una lettura fallita lascia i valori di prima, senza un avviso proprio. Non si salvano sul dispositivo: a un nuovo avvio senza rete sono "—".
- **Card:** "Prossima visita" e il giorno ("18 gennaio", con l'anno oltre 330 giorni; "Oggi, 10:30" e "Domani, 10:30" con l'ora, se c'è), o "Nessuna". Senza animali la pillola "Per iniziare".
- **Biscotto:** il numero dei promemoria di oggi e scaduti e delle dosi di oggi con l'ora passata e non segnate, "99+" da 100, e "da fare". Lettore: "Animali, 2 cose da fare".
- **Pillola:** "Prossimo", il giorno del primo promemoria dopo oggi ("4 gen") e il suo nome; "Nessuno" se non ce ne sono.

## 4. Finestre

| Classe | Layout |
|---|---|
| Compatta (< 600) | una colonna: margini 16 (24 in basso), 16 dp tra intestazione, casa, avvisi e sezioni |
| Media (600–839) | la stessa colonna, larga al massimo 720 e centrata; etichetta della casa normale |
| Estesa (≥ 840) | margini 24, 24 dp tra le due parti: a sinistra la casa a tutta altezza, larga il 55%, con l'etichetta grande; a destra intestazione, avvisi a 16 dp, spazio e sezioni. Se la casa non entra, la sola colonna di destra, centrata e larga al massimo 720 |

Nessuna barra laterale. Al cambio di classe i dati restano, senza una nuova lettura.

## 5. Altezze
- **Righe delle sezioni:** `h = clamp(base × H / ref, base, 1,2 × base)`, con `H` l'altezza della finestra meno le aree di sistema. Non dipendono dalla casa né dagli avvisi.

| | `ref` | 1 sezione (tessera) | 2 sezioni (tessera) | 3 o 4 (card) |
|---|---|---|---|---|
| Compatta e media | 844 | 111 | 72 | 156 |
| Estesa | 800 | 150 | 97 | 211 |

- **Casa:** prende lo spazio che resta. **Sotto 180 dp** esce dal layout: lo spazio resta vuoto sopra le sezioni, che stanno in basso alla loro altezza (nella compatta e nella media con gli avvisi 16 dp sopra; nella estesa gli avvisi restano sotto l'intestazione). Nessuna dissolvenza.
- **Senza posto nemmeno così** (finestra bassa, testo grande) le righe scendono insieme fino a `0,75 × base`; sotto, la colonna scorre. Dentro una riga bassa si riduce prima il grafico, poi il contenuto intero.

## 6. Dati e stati
- **Lettura** all'apertura dell'hub, al ritorno sull'hub da un'altra schermata e al ritorno in primo piano, mai a intervalli; durante la lettura restano i valori di prima; al massimo 8 secondi di attesa. L'ultima lettura riuscita resta in memoria, con l'ora, e si salva come **istantanea** nella cache delle finanze dell'account ([`movimenti.md`](movimenti.md), sezione 1), che si cancella quando si esce dall'account o lo si elimina. Senza una lettura in memoria (per esempio a un nuovo avvio senza rete) l'hub mostra l'istantanea, come una lettura in memoria. L'apertura dell'hub aggiorna anche la cache.
- **Da classificare:** il biscotto mostra il numero salvato nella cache, lo stesso del badge di Movimenti; il biscotto apre Movimenti (D1) nella vista "Da classificare".

| Stato | Cosa si vede |
|---|---|
| Caricamento | intestazione e casa subito; nella card e nelle tessere forme piene `surfaceContainerHighest` al posto dei testi, ferme. Card e biscotto si toccano, la pillola no |
| Lettura riuscita | i valori, nessun chip |
| Nessuna rete, con una lettura in memoria o un'istantanea | i valori di quella lettura e "Offline · dati delle 9:40" |
| Errore del server, con una lettura in memoria o un'istantanea | i valori di quella lettura e "Non aggiornato" |
| Nessuna lettura in memoria né istantanea | "—" e "Non aggiornato"; la pillola è "Il tuo saldo", senza testo, e apre C2; nessun grafico |
| Prima della data di inizio della casa | card "La casa parte il" e la data ("1° gennaio", con l'anno se è un altro); biscotto "—"; pillola "—" e "dal 1° gennaio"; nessun badge sulla casa. Lettore: "Finanze, la casa parte il 1° gennaio" e "Da classificare: nessun dato prima della data di inizio" |
| Nessuna banca collegata, primo avvio | "Per iniziare"; gli altri valori come sono, anche zero |

- Il valore "—" si legge "nessun dato".

## 7. Avvisi

### 7.1 Quali
Errori, avvisi e la nuova versione dell'app, **uno per tipo**, in quest'ordine:

| Avviso | Gravità | Icona | Tocco |
|---|---|---|---|
| "Sincronizzazione non riuscita" | errore | `error` in `error` | H1 |
| "Consenso scaduto" | errore | `error` in `error` | H1 |
| "Proteggi Home-made" | avviso | `lock` in `avviso` | impostazioni di sicurezza di Android; pillola "Attiva", con lo stesso effetto |
| "Consenso in scadenza" | avviso | `event_upcoming` in `avviso` | H1 |
| "Nuova versione disponibile" | informazione | `system_update` in `primary` | la pagina da cui installarla, nel browser; **"×"** ("Nascondi") lo toglie |

- **Banche:** dalle proprie `bank_connections`, nella stessa lettura dei numeri. Ogni connessione ha al più un problema, il primo di questi:
  1. **consenso scaduto:** `expired`; oppure `active` con `valid_until` passata; oppure `revoked` con `last_error` = `consent_revoked`;
  2. **sincronizzazione non riuscita:** `error`; oppure `active` con `last_sync_at` presente e `last_success_at` assente o precedente (l'ultima sincronizzazione chiusa non è `ok`, anche `partial`);
  3. **consenso in scadenza:** `active` con `valid_until` entro **7 giorni** di calendario locale (soglia provvisoria).

  `pending` e `revoked` senza quel codice non danno avvisi.
- **Sottotitolo:** "Finanze · Banca Esempio" con una banca, "Finanze · 2 banche" con più. In scadenza con una banca si aggiunge "oggi", "domani" o "tra 5 giorni", dalla scadenza più vicina: "Finanze · Banca Prova tra 5 giorni".
- **Blocco schermo:** lo stesso controllo dello sblocco ([`accesso.md`](accesso.md), sezione 2), ripetuto quando si leggono i numeri; un controllo fallito vale come nessun blocco. Testo: "Attiva il blocco schermo del dispositivo." Non si chiude: sparisce quando il blocco c'è. Finché la prima risposta non arriva, nessun avviso.
- **Nuova versione:** l'ultima di `app_releases` ([`notifiche.md`](notifiche.md), sezione 4), se il suo numero di build è più alto di quello installato. Testo: "Tocca per installare la 1.1.0.". È l'unico avviso che si chiude: "×" lo nasconde su questo dispositivo fino alla versione successiva. Si rilegge quando si apre l'hub e al ritorno in primo piano; senza risposta resta quello che c'era.
- **Stati:** lettura riuscita, gli avvisi nuovi; lettura fallita con una lettura in memoria, quelli in memoria; senza lettura, nessuno delle banche. Il blocco schermo è sempre attuale. Nessun dato delle connessioni si salva sul dispositivo.

### 7.2 Zona
- **Compatta e media:** tra la casa e le sezioni, **1 avviso**. **Estesa:** sotto l'intestazione, **fino a 3**, impilati con 8 dp.
- Se ce ne sono altri, a destra dell'ultimo visibile, a 8 dp, il tasto tondo **"+N"** che apre B2. Lettore: "Altri 2 avvisi", "Altro 1 avviso".
- Senza avvisi la zona non c'è. Lo spazio lo cede la casa, mai le righe delle sezioni.
- Ogni avviso è alto almeno 64 dp, con titolo e sottotitolo su una riga ciascuno. Lettore: un solo tasto, "Errore, Sincronizzazione non riuscita, Finanze · Banca Esempio"; la pillola è un tasto a parte. Misure in [`stile.md`](stile.md), sezione 8.

### 7.3 Foglio degli avvisi (B2)
- Foglio dal basso, senza rotta: "Avvisi" e **tutti** gli avvisi in ordine, anche quelli visibili nell'hub. Qui i testi vanno a capo, fino al 200%, e il foglio scorre.
- Segue l'hub: un avviso risolto sparisce; senza avvisi il foglio si chiude da solo. Un tocco su un avviso chiude il foglio e poi apre la destinazione.

## 8. Aspetto (I3)
Una sola pagina per l'aspetto dell'app e dell'hub; non c'è una pagina delle impostazioni dell'hub a parte.
- **Anteprima** dell'hub, alta 230 dp, non toccabile e nascosta al lettore: la casa vera rimpicciolita, la barra al posto dell'avviso, le sezioni, nella palette, nel tema e con le etichette scelti, con l'ora e il meteo che ha ora l'hub (la notte serena con "Cielo e meteo" spento).
- **"Palette"** e **"Tema"**, con la nota di [`stile.md`](stile.md), sezione 1.
- **"Etichette nella casa":** "Icone" (predefinita) o "Testo". Vale subito nell'anteprima e nell'hub; preferenza `hub.labels` dell'account ([`schema.md`](schema.md), sezione 3).
- Nota: "Le sezioni da mostrare in basso si sceglieranno qui quando ce ne sarà più di una. Ogni stanza si accende quando arriva la sua sezione."
- **"Cielo"** (dalla 12.3), valori di questo dispositivo, non dell'account:
  - **"Cielo e meteo"**, interruttore (`partly_cloudy_day`): acceso, il cielo della casa segue l'ora vera e il meteo del luogo ([`stile.md`](stile.md), sezione 9.4); spento, la notte serena della fase 1, senza ora vera, senza meteo e senza leggere la posizione. È acceso se A11 ha scelto la posizione o una città, spento se A11 è stata saltata. Acceso senza un luogo apre Posizione, e lo accende la scelta di un luogo; spento si salva sul dispositivo (chiave `sky.enabled`, valore `off`) e un luogo scelto dopo lo riaccende.
  - **"Posizione"** (`location_on`): "Questo dispositivo", il nome della città o "Nessuna"; apre I3.1.
  - Nota: "Il cielo della casa segue l'ora e il meteo del luogo scelto. Il luogo resta su questo dispositivo: per il meteo arriva al server solo approssimato (circa 10 km), senza essere salvato."
- **"Analisi"** (dalla 10.2): **"Grafico delle categorie"** (`bar_chart`) con la scelta attuale; apre un foglio con Barre (predefinita), Ciambella con percentuali e Ciambella con importi, che si chiude alla scelta ([`analisi.md`](analisi.md), G1.4). Preferenza `analysis.category_chart` dell'account.
- La nota del tema dice: "Palette e tema valgono in tutta l'app. Ognuno sceglie i propri: gli altri membri possono usarne altri. Automatico segue il tema del dispositivo. La casa dell'hub non segue il tema: ha il cielo dell'ora e del meteo, o la notte senza Cielo e meteo."

### 8.1 Posizione (I3.1)
`/settings/appearance/location`, figlia di I3, con l'indietro. Tre scelte con il pallino, come A11 ([`accesso.md`](accesso.md), sezione 9), valore del dispositivo:
- **"Posizione di questo dispositivo"** (`my_location`, "Approssimativa, circa 10 km"): chiede il permesso come A11. Concesso, la scelta diventa `device`. Negato (anche per sempre, o con un errore) la scelta non cambia e sotto compare "Il permesso della posizione è negato. Puoi darlo dalle impostazioni di Android, oppure scegliere una città." con "Apri impostazioni", che apre le impostazioni dell'app in Android.
- **"Scegli una città"** (`location_city`; scelta, sotto la città con "Regione · Paese"): apre sulla stessa rotta la ricerca delle città di A11, senza "Salta" e con la nota "La città resta sul dispositivo."; l'indietro torna alle scelte senza salvare. Già scelta, riapre la ricerca per cambiarla.
- **"Nessuna"** (`location_off`, "Senza Cielo e meteo: la casa resta di notte"): la scelta diventa `skipped` e il cielo si spegne.
- Nota: "La posizione e la città restano su questo dispositivo e non sono mostrate agli altri membri."
- Cielo e meteo si aggiornano al ritorno su I3 e sull'hub. Nel log solo il passo e l'esito, mai la città o la posizione.

## 9. Casa

### 9.1 Principi
- L'hub mostra **solo le sezioni disponibili** (sezione 1).
- La casa è **ferma**, sotto il **cielo dell'ora reale e del meteo** ([`stile.md`](stile.md), sezione 9.4; [`meteo.md`](meteo.md)): notte, alba, giorno o tramonto, sereno, nuvoloso, pioggia, nebbia o neve, anche nel tema chiaro, nei colori della palette dell'utente. Si muovono solo il meteo (nuvole, pioggia, neve, nebbia) e il cane della casa, a 24 fotogrammi al secondo e anche con "riduci animazioni"; con il sereno e senza il cane in scena nessuna animazione oltre lo stato premuto. Ora e meteo si controllano solo quando l'hub torna in vista.
- **Il cane della casa** di notte dorme nello studio, con qualsiasi meteo; nelle altre ore cammina sul prato davanti alla casa, dietro la cuccia ([`animali.md`](animali.md), sezione 3; disegno in [`stile.md`](stile.md), sezione 9.1), con il sereno, il nuvoloso o la nebbia; non con pioggia o neve. Gli animali si rileggono dal server quando l'hub torna in vista; senza una lettura riuscita il cane non c'è.
- La casa occupa tutta la card che riceve (raggio 32). **Sotto 180 dp di altezza** non si disegna nulla e il lettore di schermo non la trova.

### 9.2 Stanze e luce

| Stanza | Posizione | Sezione | Nella fase 1 |
|---|---|---|---|
| `studio` | in alto a sinistra | Finanze | accesa e arredata, sempre |
| `camera` | in alto a destra | nessuna | buia e vuota |
| `cucina` | in basso a sinistra | nessuna | buia e vuota |
| `ingresso` | in basso a destra, con la porta | nessuna | buia e vuota |

- La luce dice che la sezione **esiste**, non che c'è qualcosa da fare: i movimenti da classificare si vedono nel badge, non nella luce. La cuccia in giardino non ha stato; davanti ha il nastro del cantiere finché il modulo Animali è in lavorazione ([`animali.md`](animali.md)). Dove la funzione "Animali" è accesa il nastro non c'è, anche nell'anteprima di I3.

### 9.3 Etichetta
- Solo sullo studio, **fuori dalla stanza**, a sinistra della casa, centrata sull'altezza della stanza.
- Due forme, a scelta dell'utente (Aspetto, sezione 8; predefinita: icone):
  - **Icone:** segnaposto tondo da 36 dp (icona 18), 40 dp (icona 20) nella classe di larghezza estesa; fondo `tertiary`, icona `onTertiary`, bordo 2 dp nel colore del cielo in alto (di notte il cielo notturno). Badge in alto a destra.
  - **Testo:** pillola "Finanze" alta 20 dp, `onTertiary` su `tertiary`, con il badge dopo il testo.
- **Badge:** il numero di movimenti da classificare, piani compresi. Nascosto con 0; da 100 in su "99+". Colori del badge del contatore (`stile.md`, sezione 2.1).
- **Testo di sistema** limitato al 130%: pillola e badge crescono col testo, il segnaposto tondo no. La pillola ha 8 dp a sinistra; a destra 3 dp con il badge, 8 senza.
- L'etichetta non sta **mai a meno di 8 dp dal bordo sinistro** della card: se non c'è spazio si sposta a destra, sopra il muro.

### 9.4 Tocco
- Lo studio e la sua etichetta aprono Finanze: stato premuto, anello del fuoco, area di almeno 48 × 48 ciascuno. Se lo studio disegnato è più piccolo, la sua area si allarga attorno al centro.
- Con la funzione "Animali" accesa la cuccia apre M1, con le stesse regole; altrimenti non reagisce. Nessuna etichetta.
- Le altre stanze, il cane, il giardino e il cielo non reagiscono.

### 9.5 Lettore di schermo
- La casa è un'immagine: "Casa: lo studio acceso è Finanze, le altre stanze sono vuote"; con gli Animali "Casa: lo studio acceso è Finanze, la cuccia in giardino è Animali, le altre stanze sono vuote" e il tasto "Animali, 2 da fare".
- Un solo tasto per lo studio: "Finanze, 8 da classificare"; "Finanze" quando non c'è niente da classificare. Il numero è quello vero, anche oltre 99.
- Le etichette disegnate sono nascoste al lettore.
