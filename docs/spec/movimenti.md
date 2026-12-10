# Movimenti

Specifica della scheda Movimenti (D1), del foglio dei filtri (D2) e del doppio pannello Movimenti + dettaglio sul tablet. Dettaglio della transazione (E1–E5) e del piano a rate (E6) in [`dettaglio.md`](dettaglio.md); colori, componenti e riga movimento in [`stile.md`](stile.md); rotte, badge e classi di larghezza in [`navigazione.md`](navigazione.md); tabelle e funzioni in [`schema.md`](schema.md). Esempi inventati.

**Quando:** iterazione 5, in più PR: D1 in sola lettura con la cache e il doppio pannello (5.1); filtri D2, ricerca, riga di totale e selezione multipla (5.4). Le parti non ancora nel codice sono segnate nella sezione 1.

## 1. Dati e cache
- **Online prima, cache in lettura:** l'app legge da Supabase, salva sul dispositivo (drift) e mostra la cache quando la rete manca. Una cache per account; si cancella quando si esce dall'account o lo si elimina.
- **Aggiornamento:** all'apertura di Movimenti o dell'hub e con "trascina per aggiornare". Si leggono le righe cambiate dall'ultimo aggiornamento (con un margine) e poi l'elenco degli id visibili dalla propria data di inizio: le righe che non sono più visibili (quota tolta da un altro membro, riga eliminata) **escono dalla cache**.
- **Da classificare:** il numero viene da `unclassified_count()` ed è salvato con la cache; l'elenco segue la stessa regola sui dati salvati.
- **Ricerca:** sempre sulla cache, anche online.
- **Scritture:** coda offline delle classificazioni: [`dettaglio.md`](dettaglio.md), sezione 1. I numeri di Da classificare (badge, biscotto dell'hub, segmento) sono quello salvato di `unclassified_count()` meno gli elementi che le operazioni in attesa classificano, mai sotto zero, fino all'aggiornamento successivo.

## 2. Regole comuni
- **Niente suggerimenti né regole automatiche:** ogni movimento si classifica a mano; la riga movimento esiste solo nella variante normale ([`stile.md`](stile.md)).
- **Visibilità:** in Movimenti compaiono solo le righe in cui sei coinvolto (pagate da te o con una tua quota). Data, controparte e pagatore si leggono dalle copie sulla riga; **mai il totale della transazione** per chi è solo coinvolto. Le transazioni non classificate sono solo del proprietario.
- **Entrate degli altri membri:** **non compaiono in Movimenti**, nemmeno con l'interruttore "visibili"; si vedono solo in Analisi (iterazione 10).
- **Data:** tutto si ordina, si raggruppa e si filtra per **data della spesa** (`movement_date`). Compaiono solo righe dalla **propria data di inizio** (le quote prima di quella data non esistono: vincolo dello schema).
- **Importi:** cifre tabellari, segno meno tipografico, formato italiano; **entrate (importo positivo) in `credito` con "+"**, **uscite in `onSurface` con "−"** (mai `debito`: non è un debito). Vale anche per giroconti e conguagli secondo il segno.
- **Schema:** nessuna colonna nuova. Filtri su `transaction_lines` (`kind`, `category_id`, `excluded_from_budget`, `deductible_730`, `movement_date`, `counterparty`, `paid_by_member_id`, collegamenti) e su `line_shares`. La classificazione, da E1 e di gruppo, passa da **una sola funzione atomica** del server (tipo, categoria, quote, tag e flag di una o più righe, con `version`): [`schema.md`](schema.md), dalla migrazione dell'iterazione 5.
- **Testo di sistema** fino al 200%, con scorrimento; a 200% la riga va su tre righe di testo (importo sotto il titolo).

## D1 — Movimenti

### D1.1 Scopo
Seconda scheda di Finanze: classificare i movimenti arrivati (Da classificare) e consultare quelli in cui sei coinvolto (Tutti).

### D1.2 Struttura (telefono, classe compatta)
Dall'alto:
1. **Barra in alto** (64): "‹ Finanze" a sinistra; a destra icona **Cerca** (`search`) e, solo in Da classificare, bottone di testo **"Seleziona"**.
2. **Titolo** "Movimenti" (headlineLarge).
3. **Segmented button** a due segmenti: **"Da classificare"** con il numero (badge come la barra) e **"Tutti"**.
4. **Chip** (`FilterChip` con freccia): **Periodo** e **Conti**; in Tutti anche **"Filtri"** (con il numero dei filtri attivi, es. "Filtri · 2") → foglio D2.
5. **Riga di totale** (D1.7), solo quando serve.
6. **Elenco per giorno** (D1.4).
7. **FAB "+"** (56, raggio 16) sopra la barra; barra di navigazione con il badge su Movimenti (D1.10).
- Ogni vista ricorda filtri e scorrimento (regola di navigazione); passare da Da classificare a Tutti non azzera i filtri dell'altra.

### D1.3 Unità dell'elenco
- **Da classificare:** l'unità è la **transazione** (quelle importate nascono con una riga) o il **piano a rate** (D1.6). Elemento = transazione con almeno una riga senza tipo **non collegata a un piano non classificato**, oppure piano attivo, non eliminato, senza categoria.
- **Tutti:** l'unità è la **riga**: una transazione divisa in due righe compare come due voci, con la stessa controparte e ognuna con la sua categoria. Così i filtri per ripartizione e la riga di totale lavorano sulle stesse righe del Riepilogo (C1).

### D1.4 Ordine e raggruppamento
- Per **data della spesa**, dalla più recente; a parità, dalla più recente arrivata.
- **Intestazioni dei giorni** (titleSmall in `onSurfaceVariant`): "Oggi", "Ieri", poi "lun 4 novembre"; quando l'elenco copre più mesi, prima del primo giorno di ogni mese l'intestazione del mese ("Ottobre 2026").
- **Niente totale del giorno** (mescolerebbe importi pieni e quote).
- **Periodo predefinito:** Da classificare = **tutto il periodo** (dalla data di inizio); Tutti = **mese corrente**.

### D1.5 Riga movimento
Componente "Riga movimento" (`ListTile` personalizzato), altezza minima 64, margini 16.
- **A sinistra:** cerchio 40 con l'icona della **macrocategoria** su `secondaryContainer`/`onSecondaryContainer`. **Da classificare:** cerchio `surfaceContainerHighest` con `south_west` (entrata) o `north_east` (uscita) in `onSurfaceVariant` (le stesse icone nel cerchio 56 di E1). Giroconto `swap_horiz`, conguaglio `handshake`, piano a rate `calendar_month`.
  - **Icone delle macro** dell'elenco iniziale ([`categorie.md`](categorie.md), sezioni 7 e 8), per nome: Casa `home`, Cibo `restaurant`, Trasporti `directions_car`, Salute `medication`, Persona `person`, Animali `pets`, Tempo libero `local_activity`, Viaggi `flight`, Regali e donazioni `redeem`, Formazione `school`, Finanza `account_balance`, Varie `more_horiz`; entrate: Stipendio `payments`, Rendimenti `trending_up`, Vendite usato `sell`, Regali ricevuti `card_giftcard`. Una macro rinominata o nuova, o un tipo senza categoria, ha `category` (Risparmio senza categoria `savings`).
- **Al centro:** titolo = **controparte** (bodyLarge, una riga con puntini); senza controparte, nelle proprie transazioni la descrizione della banca, altrimenti "Movimento"; sottotitolo (bodySmall, `onSurfaceVariant`, una riga con puntini) costruito così:
  - tue righe: **"Categoria · conto"** (es. "Alimentari · Banca Uno"); da classificare: **"Da classificare · conto"**;
  - righe di altri membri in cui hai una quota: **"Categoria · Pagata da Bruno"** (il conto degli altri non si vede mai);
  - se la riga coinvolge altri membri, una seconda riga: **"Condivisa con Bruno"** (2 membri) / **"Condivisa · 3 membri"** / **"Per Bruno"** (pagata da te senza tua quota; per più membri **"Per 2 membri"**) / **"Per te"** (pagata da un altro, solo tua quota).
  - **Niente avatar né iniziali nella riga**: solo testo; avatar nell'elenco delle quote di E1. Nessun colore per membro.
- **A destra:** **importo della riga** (bodyLarge 600, cifre tabellari, colore secondo il segno). Sotto, per le righe condivise, **"tua quota 41,20 €"** (bodySmall in `onSurfaceVariant`).
- **Etichette piccole** sotto il sottotitolo, solo quando servono (labelSmall in `onSurfaceVariant` con icona 14): "Automatico" (giroconto o conguaglio creato dal server), "Rata 2/3", "Fuori dal bilancio", "730"; dalla coda offline "Da inviare" e "Non salvato" (in `error`), [`dettaglio.md`](dettaglio.md), sezione 1.
- **Tocco** → E1 (`/finance/transactions/:transactionId`, con `?from=inbox` da Da classificare); per un piano → **E6** Dettaglio del piano a rate (rotta `/finance/plans/:planId`). **Pressione lunga** → selezione multipla (solo Da classificare, D1.8).
- **Gesti: nessuno scorrimento laterale** (nessuna azione sicura da un gesto solo; conflitto con l'indietro predittivo).
- **Accessibilità:** etichetta unica, es. "Mercato Centrale, 82,40 euro in uscita, Alimentari, condivisa con Bruno, tua quota 41,20 euro, 18 novembre".

### D1.6 Piani a rate e giroconti
- **Piano in Da classificare:** una riga con icona `calendar_month`, titolo = esercente, sottotitolo **"Piano in 3 rate · 1/3 pagate · PayPal"**, a destra **"3 × 33,33 €"** in `onSurfaceVariant` (la rata = totale ÷ numero di rate, arrotondata per difetto al centesimo; il piano non è un movimento e non entra nel bilancio). Le sue rate già arrivate e senza tipo **non compaiono a parte**: stanno in E6 e si classificano con il piano (categoria e quote sul piano). Il piano conta **1** nel badge.
- **Piano nato prima della data di inizio:** stessa riga con una seconda riga **"Acquisto del 12 dic, prima dell'inizio"**; "n/3 pagate" conta tutte le rate, comprese quelle prima della data di inizio (`installments_before_start`). Compare anche se nessuna rata è ancora un movimento.
- **In Tutti:** le rate come spese, con l'etichetta **"Rata 2/3"** e la controparte dell'esercente; la **riga del piano** compare alla data dell'acquisto **solo se è dalla data di inizio**; altrimenti si apre dalle rate.
- **Giroconti:** non compaiono mai in Da classificare quando li ha riconosciuti il server; in Tutti sottotitolo **"Giroconto · Banca Uno → PayPal"** (o "PayPal → Conto Due", "Conto → Contanti"), etichetta "Automatico", importo secondo il segno. Senza PayPal collegato l'addebito verso PayPal va in Da classificare come una spesa qualsiasi; l'accredito da PayPal senza PayPal collegato pure (collegamento tardivo con "Trasforma in giroconti" nell'iterazione 9). L'annullamento di un abbinamento automatico si fa da E1.

### D1.7 Riga di totale
- Compare in Tutti **solo quando il filtro Tipo = Spesa è attivo** (sempre quando si arriva da C1): **"Tua quota: 812,00 €"** (titleMedium, cifre tabellari) con il numero delle righe ("24 movimenti"). Somma delle **tue quote** sulle righe filtrate, con le stesse regole del Riepilogo (righe Spesa, nel bilancio, dalla tua data di inizio): **il numero è uguale a quello del Riepilogo**.
- Con un membro: "Totale: 1.234,56 €".

### D1.8 Selezione multipla
- **Dove:** solo in **Da classificare**.
- **Entrata:** pressione lunga su una riga o "Seleziona". La barra in alto diventa la **barra di selezione** ([`stile.md`](stile.md)): "✕" (annulla), **"N selezionati"**, a destra **"Tutti"** (seleziona tutto l'elenco filtrato). Pressione su un'intestazione del giorno = seleziona il giorno. Le righe mostrano una casella al posto dell'icona; le selezionate hanno sfondo `secondaryContainer`.
- **I piani a rate non si selezionano** (casella disattivata): si classificano da E6.
- **In basso** al posto della barra di navigazione: bottone principale **"Classifica"** (con il numero).
- **Uscite ed entrate insieme:** "Classifica" disattivato con la nota **"Seleziona solo uscite o solo entrate"**.
- **Foglio "Classifica N movimenti"** (livello 3, senza rotta propria):
  - **Tipo:** **Spesa** o **Entrata** (con le uscite anche **Risparmio**), segmented button, predefinito Spesa per le uscite, Entrata per le entrate;
  - **Categoria** → foglio E2; categorie condivise se la ripartizione non è Mia;
  - **Ripartizione:** scorciatoie **Mia** / **Con tutti** e "Personalizzata" → E3 con gli stessi pesi per tutte le righe; **i centesimi li calcola il server riga per riga**, con le quote predefinite valide alla **data di ciascuna**; con un membro la scelta non compare;
  - **Tag** facoltativi (solo condivisi se la ripartizione non è Mia); flag 730 dalla categoria;
  - riepilogo "N movimenti · −312,40 €" e bottone **"Classifica"**.
- **Fuori dalla selezione** (uno per uno da E1): giroconto, conguaglio, anticipo, rimborso, divisione in righe, cambio di data.
- **Esito:** le righe classificate escono dall'elenco; snackbar **"12 movimenti classificati"**. Se alcune sono cambiate altrove (conflitto di `version`) o non accettano la categoria: **"2 non classificati: modificati altrove"**, restano selezionate.
- **Offline:** la classificazione va nella coda offline ([`dettaglio.md`](dettaglio.md), sezione 1) con lo stesso esito al ritorno della rete.

### D1.9 Ricerca
- L'icona Cerca sostituisce titolo e barra con un campo ("Cerca movimenti") e la freccia indietro.
- Cerca in **controparte, categoria, tag e importo** (scritto come "82,40" o "82"); nella **descrizione grezza della banca** solo nelle proprie transazioni.
- Cerca in **tutto il periodo** dalla propria data di inizio, ignorando il filtro del mese; tiene gli altri filtri e la vista (Da classificare o Tutti). Risultati con le stesse intestazioni di giorno e mese.
- Nessun risultato: "Nessun movimento trovato per «…»".

### D1.10 Badge di Movimenti
- Numero degli elementi di Da classificare (D1.3: transazioni + piani senza categoria), **lo stesso numero** del dato rapido dell'hub, dell'etichetta dello studio e dell'avviso del Riepilogo. Nascosto a 0; oltre 99 **"99+"**. Etichetta: "Movimenti, 8 da classificare".

### D1.11 Stati
- **Caricamento:** intestazioni e righe segnaposto (forme in `surfaceContainerHighest`).
- **Da classificare vuoto:** icona `task_alt` in `primary`, **"Tutto classificato"** e sotto **"I movimenti nuovi arrivano dalla banca tre volte al giorno."**
- **Filtri o ricerca senza risultati:** **"Nessun movimento con questi filtri"** e bottone di testo **"Togli i filtri"**.
- **Nessuna banca collegata e nessun movimento:** **"Collega la tua banca"** (→ Conti; H4 dall'iterazione 7) e "Oppure aggiungi una spesa con +".
- **Prima della data di inizio:** **"La casa parte il 1° marzo. I movimenti compaiono da quel giorno."**; il piano nato prima della data di inizio compare comunque in Da classificare.
- **Offline:** ultimi dati salvati e chip **"Offline"** nella barra; ricerca e filtri sui dati salvati (la ricerca lavora sempre sulla cache); le classificazioni vanno nella coda ([`dettaglio.md`](dettaglio.md), sezione 1).
- **Errore senza dati salvati:** "Movimenti non disponibili" con "Riprova".
- **Trascina per aggiornare:** rilegge i dati dal server e aggiorna la cache; dall'iterazione 7 avvia anche la sincronizzazione manuale dei propri conti, come nel Riepilogo.
- **Transazioni provvisorie:** funzione futura (notifiche delle app bancarie); quando arriverà: riga in Tutti con l'etichetta **"Provvisoria"**, fuori dal badge, non classificabile finché non arriva il dato della banca. Niente nella fase 1.

### D1.12 Numero di membri
- **1:** nessun testo sulla ripartizione, nessuna "tua quota", nessuna sezione membri in D2; riga di totale "Totale".
- **2:** "Condivisa con Bruno", "Per Bruno", "Pagata da Bruno".
- **3 o più:** "Condivisa · 3 membri" (con i nomi in E1), "Per Carla", "Pagata da Carla"; ex membri come **"Ex membro"**.

## D2 — Filtri (foglio dal basso)

### D2.1 Contenuti
Foglio di livello 3, maniglia, titolo **"Filtri"**, scorrimento interno. Sezioni (chip a scelta multipla salvo dove detto):
1. **Ripartizione:** **Personali** (righe Mia) · **Condivise** (righe con una tua quota e almeno un altro membro coinvolto, comprese quelle pagate da altri per te) · **Per altri membri** (pagate da te senza tua quota). Personali + Condivise = tutte le righe con una tua quota, senza sovrapposizioni, come nel Riepilogo.
2. **Pagato da:** chip dei membri (tu compreso, ex membri come "Ex membro" solo se hanno righe).
3. **Condivisa con:** chip degli altri membri: righe in cui quel membro ha una quota.
4. **Tipo:** Spesa, Entrata, Risparmio, Giroconto, Conguaglio, Anticipo, Rimborso.
5. **Categoria:** riga "Tutte le categorie ›" → foglio E2 **a scelta multipla** (caselle, macro che seleziona le sue sottocategorie, categorie di spesa e di entrata con le intestazioni, sezione "Archiviate", "Azzera" e "Applica (N)": [`dettaglio.md`](dettaglio.md), E2); scelte mostrate come chip con la "✕".
6. **Tag:** come Categoria.
7. **Altro:** interruttori **"Solo detraibili 730"**, **"Solo rimborsabili"**, **"Mostra anche fuori dal bilancio"** (predefinito acceso).
- **In fondo**, fissi: bottone di testo **"Azzera"** e bottone principale **"Mostra N movimenti"** (il numero si aggiorna a ogni scelta).
- Periodo e Conti **non** stanno nel foglio: sono i chip in D1 (Periodo: mese con le frecce o "Tutto il periodo"; Conti: solo i propri, a scelta multipla; con un conto scelto restano solo le tue transazioni).

### D2.2 Regole
- I filtri valgono **solo in Tutti**; in Da classificare ci sono solo Periodo e Conti (il chip "Filtri" non c'è).
- **Aperti dal Riepilogo:** "Condivise (tua quota)" → Tutti con mese corrente, Tipo = Spesa, Ripartizione = Condivise, fuori dal bilancio esclusi; "Personali" → lo stesso con Ripartizione = Personali. **Sostituiscono** i filtri di Tutti; si azzerano con "Azzera" o togliendo i chip.
- Con un membro: niente Ripartizione, Pagato da, Condivisa con.
- **Tablet:** foglio largo al massimo 640 dp (nella classe estesa sopra l'elenco).

## Tablet
- **Compatta (< 600):** layout del telefono.
- **Media (600–839):** layout del telefono centrato, larghezza massima 640 dp, con la barra laterale di Finanze.
- **Estesa (≥ 840): doppio pannello.** Barra laterale (80) | **elenco** largo **360 dp** fino a 1199 dp di finestra, **412 dp** da 1200 | **E1** (o **E6** per un piano) nello spazio che resta, su `surfaceContainerLow` con raggio 28 e margini 16. La rotta di E1 resta dentro la scheda Movimenti; il tasto indietro chiude prima il dettaglio, poi torna a Riepilogo, poi all'hub. Come si presenta E1 nel pannello: [`dettaglio.md`](dettaglio.md).
  - **Pannello vuoto:** icona `receipt_long` in `onSurfaceVariant` e **"Scegli un movimento per vederne il dettaglio."**; con Da classificare vuoto **"Tutto classificato"**. Nessuna selezione automatica.
  - **Riga scelta:** sfondo `secondaryContainer`.
  - **Dopo una classificazione in Da classificare:** il pannello destro passa al **prossimo da classificare** (sotto nella lista), con lo snackbar "Classificato · Annulla" accanto a "Classifica"; se non ce ne sono, pannello vuoto. Lo stesso succede sul telefono.
  - **Selezione multipla:** il pannello destro mostra il contenuto del foglio "Classifica N movimenti" (D1.8) invece del foglio.
  - Il FAB "+" sta in cima alla barra laterale (regola della barra).
- Lo stato (vista, filtri, riga scelta, scorrimento) si conserva quando la finestra cambia classe.
- **Golden test in formato tablet:** classe estesa con un dettaglio aperto e con il pannello vuoto.
