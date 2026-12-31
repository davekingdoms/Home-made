# Movimenti

Specifica della scheda Movimenti (D1), del foglio dei filtri (D2) e del doppio pannello Movimenti + dettaglio sul tablet. Dettaglio della transazione (E1–E5) e del piano a rate (E6) in [`dettaglio.md`](dettaglio.md); colori, componenti e riga movimento in [`stile.md`](stile.md); rotte, badge e classi di larghezza in [`navigazione.md`](navigazione.md); tabelle e funzioni in [`schema.md`](schema.md). Esempi inventati.

**Quando:** iterazione 5, in più PR: D1 in sola lettura con la cache e il doppio pannello (5.1); filtri D2, ricerca, riga di totale e selezione multipla (5.4). Le parti non ancora nel codice sono segnate nella sezione 1.

## 1. Dati e cache
- **Online prima, cache in lettura:** l'app legge da Supabase, salva sul dispositivo (drift) e mostra la cache quando la rete manca. Una cache per account; si cancella quando si esce dall'account o lo si elimina.
- **Aggiornamento:** all'apertura di Movimenti o dell'hub e con "trascina per aggiornare". Si leggono le righe cambiate dall'ultimo aggiornamento (con un margine) e poi l'elenco degli id visibili dalla propria data di inizio: le righe che non sono più visibili (`visible_line_ids`: quota tolta da un altro membro, riga eliminata, movimento eliminato o unito a un altro) **escono dalla cache**. La propria rubrica, gli anticipi delle righe visibili e i loro rimborsi si rileggono per intero a ogni aggiornamento.
- **Da classificare:** il numero viene da `unclassified_count()` ed è salvato con la cache; l'elenco segue la stessa regola sui dati salvati.
- **Ricerca:** sempre sulla cache, anche online.
- **Scritture:** coda offline delle classificazioni: [`dettaglio.md`](dettaglio.md), sezione 1. I numeri di Da classificare (badge, biscotto dell'hub, segmento) sono quello salvato di `unclassified_count()` meno gli elementi che le operazioni in attesa classificano, mai sotto zero, fino all'aggiornamento successivo.

## 2. Regole comuni
- **Niente suggerimenti né regole automatiche:** ogni movimento si classifica a mano; la riga movimento esiste solo nella variante normale ([`stile.md`](stile.md)).
- **Visibilità:** in Movimenti compaiono solo le righe in cui sei coinvolto (pagate da te o con una tua quota). Data, controparte e pagatore si leggono dalle copie sulla riga; **mai il totale della transazione** per chi è solo coinvolto. Le transazioni non classificate sono solo del proprietario.
- **Entrate degli altri membri:** **non compaiono in Movimenti**, nemmeno con l'interruttore "visibili"; si vedono solo in Analisi (iterazione 10).
- **Data e ora:** tutto si ordina, si raggruppa e si filtra per **data della spesa** (`movement_date`). Compaiono solo righe dalla **propria data di inizio** (le quote prima di quella data non esistono: vincolo dello schema).
- **Importi:** cifre tabellari, segno meno tipografico, formato italiano; **entrate (importo positivo) in `credito` con "+"**, **uscite in `onSurface` con "−"** (mai `debito`: non è un debito). Vale anche per giroconti e conguagli secondo il segno. Le righe **fuori dal bilancio** hanno titolo, importo ed etichetta in **`fuoriBilancio`**, un colore diverso per ogni palette, sempre con il segno.
- **Schema:** filtri su `transaction_lines` (`kind`, `category_id`, `excluded_from_budget`, `deductible_730`, `movement_date`, `counterparty`, `paid_by_member_id`, collegamenti) e su `line_shares`. La classificazione, da E1 e di gruppo, passa da **una sola funzione atomica** del server (tipo, categoria, quote, tag e flag di una o più righe, con `version`): [`schema.md`](schema.md), dalla migrazione dell'iterazione 5.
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
- Per **data della spesa**, dalla più recente; nello stesso giorno per **ora**, dalla più recente, poi i movimenti senza ora, dal più recente arrivato.
- **Intestazioni dei giorni** (titleSmall in `onSurfaceVariant`): "Oggi", "Ieri", poi "lun 4 novembre"; quando l'elenco copre più mesi, prima del primo giorno di ogni mese l'intestazione del mese ("Ottobre 2026").
- **Niente totale del giorno** (mescolerebbe importi pieni e quote).
- **Periodo predefinito:** Da classificare = **tutto il periodo** (dalla data di inizio); Tutti = **mese corrente**. Da una categoria di Analisi ([`analisi.md`](analisi.md), G1.3) arriva il suo periodo, anche di più mesi: il chip dice "Q3 2027"; dal chip si torna a un mese o a tutto il periodo.

### D1.5 Riga movimento
Componente "Riga movimento" (`ListTile` personalizzato), altezza minima 64, margini 16.
- **A sinistra:** cerchio 40 con l'icona della **macrocategoria** su `secondaryContainer`/`onSecondaryContainer`. **Da classificare:** cerchio `surfaceContainerHighest` con `south_west` (entrata) o `north_east` (uscita) in `onSurfaceVariant` (le stesse icone nel cerchio 56 di E1). Giroconto `swap_horiz`, conguaglio `handshake`, piano a rate `calendar_month`, rimborso `undo`, anticipo senza categoria `person_add`.
  - **Icone delle macro** dell'elenco iniziale ([`categorie.md`](categorie.md), sezioni 7 e 8), per nome: Casa `home`, Cibo `restaurant`, Trasporti `directions_car`, Salute `medication`, Persona `person`, Animali `pets`, Tempo libero `local_activity`, Viaggi `flight`, Regali e donazioni `redeem`, Formazione `school`, Finanza `account_balance`, Varie `more_horiz`; entrate: Stipendio `payments`, Rendimenti `trending_up`, Vendite usato `sell`, Regali ricevuti `card_giftcard`, Rimborsi `currency_exchange`. Una macro rinominata o nuova, o un tipo senza categoria, ha `category` (Risparmio senza categoria `savings`).
- **Al centro:** titolo = **nome scritto da chi ha pagato**, altrimenti **controparte** (bodyLarge, una riga con puntini); senza controparte, nelle proprie transazioni la descrizione della banca, altrimenti "Movimento"; sottotitolo (bodySmall, `onSurfaceVariant`, fino a due righe: il nome del conto va a capo invece di essere tagliato) costruito così:
  - tue righe: **"Categoria · conto"** (es. "Alimentari · Banca Uno"); da classificare: **"Da classificare · conto"**;
  - righe di altri membri in cui hai una quota: **"Categoria · Pagata da Bruno"** (il conto degli altri non si vede mai);
  - con l'**ora** del movimento, davanti: **"14:05 · Alimentari · Banca Uno"**; senza ora niente;
  - se la riga coinvolge altri membri, una seconda riga: **"Condivisa con Bruno"** (2 membri) / **"Condivisa · 3 membri"** / **"Per Bruno"** (pagata da te senza tua quota; per più membri **"Per 2 membri"**) / **"Per te"** (pagata da un altro, solo tua quota).
  - **Niente avatar né iniziali nella riga**: solo testo; avatar nell'elenco delle quote di E1. Nessun colore per membro.
- **A destra:** **importo della riga** (bodyLarge 600, cifre tabellari, colore secondo il segno, o `fuoriBilancio`). Sotto, per le righe condivise, **"tua quota 41,20 €"** (bodySmall in `onSurfaceVariant`).
- **Etichette piccole** sotto il sottotitolo, solo quando servono (labelSmall in `onSurfaceVariant` con icona 14): "Automatico" (giroconto o conguaglio creato dal server), "Rata 2/3", "Fuori dal bilancio" (in `fuoriBilancio`), "730"; dalla coda offline "Da inviare" e "Non salvato" (in `error`), [`dettaglio.md`](dettaglio.md), sezione 1; per un movimento nuovo "Da inviare" finché non è inviato e "Non inviato" (in `error`) se il server lo rifiuta, [`inserimento.md`](inserimento.md).
- **Tocco** → E1 (`/finance/transactions/:transactionId`, con `?from=inbox` da Da classificare); per un piano → **E6** Dettaglio del piano a rate (rotta `/finance/plans/:planId`). **Pressione lunga** → selezione multipla (solo Da classificare, D1.8).
- **Gesti: nessuno scorrimento laterale** (nessuna azione sicura da un gesto solo; conflitto con l'indietro predittivo).
- **Accessibilità:** etichetta unica, es. "Alimentari Uno, 82,40 euro in uscita, Alimentari, condivisa con Bruno, tua quota 41,20 euro, 18 novembre".

### D1.6 Piani a rate e giroconti
- **Piano in Da classificare:** una riga con icona `calendar_month`, titolo = esercente, sottotitolo **"Piano in 3 rate · 1/3 pagate · PayPal"**, a destra **"3 × 33,33 €"** in `onSurfaceVariant` (la rata = totale ÷ numero di rate, arrotondata per difetto al centesimo; il piano non è un movimento e non entra nel bilancio). Le sue rate già arrivate e senza tipo **non compaiono a parte**: stanno in E6 e si classificano con il piano (categoria e quote sul piano). Il piano conta **1** nel badge.
- **Piano nato prima della data di inizio:** stessa riga con una seconda riga **"Acquisto del 12 dic, prima dell'inizio"**; "n/3 pagate" conta tutte le rate, comprese quelle prima della data di inizio (`installments_before_start`). Compare anche se nessuna rata è ancora un movimento.
- **In Tutti:** le rate come spese, con l'etichetta **"Rata 2/3"** e la controparte dell'esercente; la **riga del piano** compare alla data dell'acquisto **solo se è dalla data di inizio**; altrimenti si apre dalle rate.
- **Giroconti:** non compaiono mai in Da classificare quando li ha riconosciuti il server; in Tutti sottotitolo **"Giroconto · Banca Uno → PayPal"** (o "PayPal → Conto Due", "Conto → Contanti"), etichetta "Automatico", importo secondo il segno. Senza PayPal collegato l'addebito verso PayPal va in Da classificare come una spesa qualsiasi; l'accredito da PayPal senza PayPal collegato pure (collegamento tardivo con "Trasforma in giroconti" nell'iterazione 9). L'annullamento di un abbinamento automatico si fa da E1. L'addebito di un pagamento PayPal prima della data di inizio ([`sincronizzazione.md`](sincronizzazione.md), 7.1) ha anche l'etichetta "Fuori dal bilancio".
- **Giroconto che finanzia un pagamento PayPal** (con `funded_transaction_id`): **un pagamento, una riga**. In Tutti, nella ricerca e con i filtri, il movimento della banca nel lato in uscita di quel giroconto **non compare** quando nello stesso elenco compare il pagamento finanziato; il pagamento resta la riga, con il sottotitolo di sempre ("Categoria · PayPal"), e il finanziamento sta in Collegamenti del suo E1 ([`dettaglio.md`](dettaglio.md), E1.2). Con un filtro che esclude il pagamento (solo il conto dell'addebito, Tipo = Giroconto) l'addebito torna visibile. Vale anche per il conteggio di "Mostra N" di D2. Da classificare, badge, riga di totale e bilancio non cambiano (il giroconto ne è già fuori).

### D1.7 Riga di totale
- Compare in Tutti **solo quando il filtro Tipo è soltanto Spesa** (sempre quando si arriva da C1), anche sui risultati della ricerca: **"Tua quota: 812,00 €"** (titleMedium, cifre tabellari) con il numero delle righe sommate ("24 movimenti"). Somma delle **tue quote** sulle righe filtrate di tipo Spesa **nel bilancio** (anche se "Mostra anche fuori dal bilancio" è acceso), dalla tua data di inizio: una Spesa con importo positivo (reso o storno) **abbassa** il totale. Le stesse regole del Riepilogo, con lo stesso calcolo: **il numero è uguale a quello del Riepilogo**.
- Con il filtro Ripartizione **soltanto Condivise** i numeri sono due, uno sotto l'altro con il testo grande: **"Totale 412,00 € · Tua quota 206,00 €"**. Il totale è l'importo intero delle stesse righe, chiunque le abbia pagate.
- Con un membro: "Totale: 1.234,56 €".

### D1.8 Selezione multipla
- **Dove:** solo in **Da classificare**.
- **Entrata:** pressione lunga su una riga o "Seleziona". La barra in alto diventa la **barra di selezione** ([`stile.md`](stile.md)): "✕" (annulla), **"N selezionati"**, a destra **"Tutti"** (seleziona tutto l'elenco filtrato). Pressione su un'intestazione del giorno = seleziona il giorno. Le righe mostrano una casella al posto dell'icona; le selezionate hanno sfondo `secondaryContainer`.
- **Selezionabili:** solo le transazioni con **una sola riga senza tipo**. **I piani a rate non si selezionano** (casella disattivata, riga attenuata e in fondo "Il piano a rate non si seleziona: si classifica dal suo dettaglio."): si classificano da E6. Una transazione con più righe senza tipo ha la casella disattivata e "Si classifica dal dettaglio" (le righe si dividono per classificarle in modo diverso). "Tutti" e il giorno prendono solo le selezionabili; la selezione vale anche sui risultati della ricerca; indietro esce dalla selezione.
- **In basso** al posto della barra di navigazione e del FAB: bottone principale **"Classifica 3 movimenti"**.
- **Uscite ed entrate insieme:** "Classifica" disattivato con la nota **"Seleziona solo uscite o solo entrate"**.
- **Foglio "Classifica N movimenti"** (livello 3, senza rotta propria), sotto il titolo "3 uscite · −166,39 €" (o "2 entrate · +…"):
  - **Tipo:** segmented button **Spesa | Risparmio** per le uscite, **Entrata | Risparmio** per le entrate, predefinito Spesa o Entrata; con Risparmio spariscono Categoria, Ripartizione e Tag (sempre solo di chi ha pagato, senza categoria né tag);
  - **Categoria** → foglio E2 a scelta singola, con le sue regole (categorie condivise se la ripartizione non è Mia);
  - **Ripartizione:** chip **Mia** (predefinita, come in E1.4) / **Con tutti**, con la nota "Quote predefinite alla data di ogni movimento (oggi 50/50 con Bruno).", e **"Personalizzata ›"** → E3 sul **totale della selezione** (sotto il titolo "3 movimenti · −166,39 €"): quote in euro e "a mano" sul totale, pesi = quote risultanti, **gli stessi per tutte le righe** (`custom`); **i centesimi li calcola il server riga per riga**, con le quote predefinite valide alla **data di ciascuna** per Con tutti. Un membro non idoneo per almeno una riga (uscito, o con la data di inizio successiva alla più vecchia) è attenuato con "Nella casa dal 3 gen". Con un membro la scelta non compare;
  - **Tag** facoltativi, a scelta multipla (solo condivisi se la ripartizione non è Mia); 730 = valore predefinito della categoria, fuori dal bilancio con il valore iniziale di E1.4;
  - nota "Giroconti, rimborsi, anticipi e divisione in righe: uno per uno dal dettaglio." e bottone **"Classifica 3 movimenti"**, attivo con il tipo e, per Spesa ed Entrata, la categoria;
  - categoria personale e ripartizione che diventa condivisa: lo stesso dialogo di E2; i tag personali si tolgono; "+ Nuova categoria" e "+ Nuovo tag" solo con la rete.
- **Fuori dalla selezione** (uno per uno da E1): giroconto, conguaglio, anticipo, rimborso, divisione in righe, cambio di data.
- **Invio:** un'operazione per riga nella coda ([`dettaglio.md`](dettaglio.md), sezione 1), **senza riapplicazione** in caso di conflitto e **senza trattenuta né "Annulla"**, poi subito un invio; durante l'invio il bottone mostra l'avanzamento e la selezione è bloccata (al più il tempo massimo della coda, 30 s). Più di 500 righe: più chiamate, nell'ordine.
- **Esito arrivato con questo invio:** le righe salvate escono dall'elenco; snackbar **"12 movimenti classificati"**. Le non salvate **si tolgono dalla coda** (niente "Non salvato") e **restano selezionate**, con lo snackbar: tutte per conflitto di `version` → **"2 non classificati: modificati altrove"**; un solo motivo → **"2 non classificati: «la categoria è stata archiviata»"** (i motivi della sezione 1 di [`dettaglio.md`](dettaglio.md)); motivi diversi → **"2 non classificati"**. Se sono tutte non salvate la selezione resta aperta.
- **Invio non riuscito o senza rete:** le operazioni restano in attesa, la selezione si chiude, le righe escono da Da classificare con "Da inviare"; snackbar **"12 movimenti da inviare"**. L'esito che arriva dopo segue la coda: le non salvate diventano "Non salvato" con "Correggi" e "Scarta" in E1.

### D1.9 Ricerca
- L'icona Cerca sostituisce titolo e barra con un campo ("Cerca movimenti") e la freccia indietro.
- I risultati arrivano **250 ms** dopo l'ultimo tasto; il confronto è per sottostringa, **senza maiuscole né accenti**. Il testo cercato non va mai nei log.
- Cerca in **nome, controparte, nota, titolo** (delle proprie transazioni e dei piani), **nome della categoria e della sua macro, nomi dei tag e importo**; nella **descrizione grezza della banca** solo nelle proprie transazioni.
- **Importo:** un numero intero ("82") trova le righe con parte intera 82 (da 82,00 a 82,99, di entrambi i segni); un numero con la virgola ("82,4", "82,40") l'importo esatto.
- Cerca in **tutto il periodo** dalla propria data di inizio, ignorando il filtro del mese (il chip Periodo non c'è durante la ricerca); tiene i Conti, i filtri di D2 e la vista (Da classificare o Tutti). Risultati con le stesse intestazioni di giorno e mese, la riga di totale (D1.7) e la selezione (D1.8). Funziona uguale offline.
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
Foglio di livello 3, maniglia, titolo **"Filtri"**, scorrimento interno. Si apre dal chip **"Filtri"** di Tutti, che porta il numero dei filtri attivi (**"Filtri · 2"**: un valore scelto vale uno; "Mostra anche fuori dal bilancio" spento non conta); accanto, ogni valore scelto è un chip con la **"✕"** che lo toglie ("Spesa ✕", "Condivise ✕"). Le scelte valgono con **"Mostra N movimenti"**. Sezioni (chip a scelta multipla salvo dove detto):
1. **Ripartizione:** **Personali** (righe Mia) · **Condivise** (righe con una tua quota e almeno un altro membro coinvolto, comprese quelle pagate da altri per te) · **Per altri membri** (pagate da te senza tua quota). Personali + Condivise = tutte le righe con una tua quota, senza sovrapposizioni, come nel Riepilogo.
2. **Pagato da:** chip dei membri (tu compreso, ex membri come "Ex membro" solo se hanno righe).
3. **Condivisa con:** chip degli altri membri: righe in cui quel membro ha una quota.
4. **Tipo:** Spesa, Entrata, Risparmio, Giroconto, Conguaglio (solo con due o più membri), Anticipo, Rimborso, Restituzione.
5. **Categoria:** riga "Tutte le categorie ›" → foglio E2 **a scelta multipla** (caselle, macro che seleziona le sue sottocategorie, categorie di spesa e di entrata con le intestazioni, sezione "Archiviate", "Azzera" e "Applica (N)": [`dettaglio.md`](dettaglio.md), E2); scelte mostrate come chip con la "✕".
6. **Tag:** come Categoria.
7. **Altro:** interruttori **"Solo detraibili 730"**, **"Solo rimborsabili"** (righe Anticipo), **"Mostra anche fuori dal bilancio"** (predefinito acceso).
- **In fondo**, fissi: bottone di testo **"Azzera"** e bottone principale **"Mostra N movimenti"** (il numero si aggiorna a ogni scelta, contato sulla cache con le operazioni in attesa sopra).
- I piani a rate di Tutti restano solo senza filtri di D2 (non sono righe).
- Periodo e Conti **non** stanno nel foglio: sono i chip in D1 (Periodo: mese con le frecce o "Tutto il periodo"; Conti: solo i propri, a scelta multipla; con un conto scelto restano solo le tue transazioni).

### D2.2 Regole
- I filtri valgono **solo in Tutti**; in Da classificare ci sono solo Periodo e Conti (il chip "Filtri" non c'è).
- **Aperti dal Riepilogo:** "Condivise (tua quota)" → `/finance/transactions?view=all&split=shared` = Tutti con mese corrente, Tipo = Spesa, Ripartizione = Condivise, fuori dal bilancio esclusi; "Personali" → `?view=all&split=personal`, lo stesso con Ripartizione = Personali; "Entrate personali" → `?view=all&kind=income`, mese corrente, Tipo = Entrata, Ripartizione = Personali e Condivise, fuori dal bilancio esclusi. **Sostituiscono** i filtri di Tutti; poi l'indirizzo torna `/finance/transactions`. Si azzerano con "Azzera" o togliendo i chip.
- Restano per la vista Tutti come Periodo e Conti; si applicano sulla cache con le operazioni in attesa sopra, come l'elenco.
- Con un membro: niente Ripartizione, Pagato da, Condivisa con.
- **Tablet:** foglio largo al massimo 640 dp (nella classe estesa sopra l'elenco).

## Tablet
- **Compatta (< 600):** layout del telefono.
- **Media (600–839):** layout del telefono centrato, larghezza massima 640 dp, con la barra laterale di Finanze.
- **Estesa (≥ 840): doppio pannello.** Barra laterale (80) | **elenco** largo **360 dp** fino a 1199 dp di finestra, **412 dp** da 1200 | **E1** (o **E6** per un piano) nello spazio che resta, su `surfaceContainerLow` con raggio 28 e margini 16. La rotta di E1 resta dentro la scheda Movimenti; il tasto indietro chiude prima il dettaglio, poi torna a Riepilogo, poi all'hub. Come si presenta E1 nel pannello: [`dettaglio.md`](dettaglio.md).
  - **Pannello vuoto:** icona `receipt_long` in `onSurfaceVariant` e **"Scegli un movimento per vederne il dettaglio."**; con Da classificare vuoto **"Tutto classificato"**. Nessuna selezione automatica.
  - **Riga scelta:** sfondo `secondaryContainer`.
  - **Dopo una classificazione in Da classificare:** il pannello destro passa al **prossimo da classificare** (sotto nella lista), con lo snackbar "Classificato · Annulla" accanto a "Classifica"; se non ce ne sono, pannello vuoto. Lo stesso succede sul telefono.
  - **Selezione multipla:** il pannello destro mostra il contenuto del foglio "Classifica N movimenti" (D1.8) invece del foglio; con la selezione vuota **"Scegli i movimenti da classificare insieme."**.
  - Il FAB "+" sta in cima alla barra laterale (regola della barra).
- Lo stato (vista, filtri, riga scelta, scorrimento) si conserva quando la finestra cambia classe.
- **Golden test in formato tablet:** classe estesa con un dettaglio aperto e con il pannello vuoto.
