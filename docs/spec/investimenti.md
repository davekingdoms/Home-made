# Investimenti

Card **Investimenti** in H1, schermate **H7 Dettaglio investimento** e **H8 Nuovo investimento**, fogli "Aggiorna i prezzi", "Acquisto", "Vendita" e "Cedola", piani di accumulo (PAC). Tabelle in [`schema.md`](schema.md), sezione 11; conti in [`conti.md`](conti.md); dettaglio del movimento in [`dettaglio.md`](dettaglio.md). Esempi inventati: Anna, Bruno, Carla; "Fondo Alfa"; importi e date di fantasia.

**Quando arriva cosa.** PR INV.1: tabelle, permessi, calcoli e funzioni di questa pagina, senza schermate. INV.2: card in H1, H7, H8 e fogli. INV.3: collegamento con i movimenti e PAC, prima il server e poi le schermate. INV.4: prezzo automatico (sezione 6), solo per gli account abilitati.

## 0. Regole comuni

- **Si inseriscono a mano:** la PSD2 dà solo i conti di pagamento. Solo il prezzo può essere automatico (sezione 6).
- **Visibili solo al proprietario**, come i saldi dei conti: nessun importo né aggregato per gli altri membri. Identico con 1, 2, 3 o più membri.
- **"I tuoi conti" non cambia:** resta la liquidità di `my_accounts_total()`, usata anche da hub e Riepilogo. Il patrimonio con gli investimenti è una riga o una pagina a parte, in H1.
- **Solo EUR** e solo strumenti con quote e prezzo (fondi, ETF, azioni). Una polizza o una gestione si inserisce come "Altro", con 1 quota e il valore come prezzo. Fuori le obbligazioni con il prezzo in percentuale.
- **Interi:** importi in centesimi, quote in milionesimi, prezzi in milionesimi di euro.
- **Guadagni al lordo delle tasse** sulle quote possedute; di una vendita si scrive l'incassato netto. L'app non calcola imposte.
- **Modifiche solo online;** lettura anche offline, dalla cache.
- **Guadagni e perdite** in `onSurface`, con segno e freccia: `credito` e `debito` restano ai saldi tra membri.

## 1. Dati da inserire

- **Una volta per investimento:** nome, quote, prezzo medio **oppure** costo totale (si salva il costo totale, il prezzo medio si ricava), ultimo prezzo con la data. Facoltativi: ISIN, tipo (Azionario, Obbligazionario, Bilanciato, Monetario, Altro), prezzo del 31 dicembre.
- **Posizione iniziale** (`opening`): le quote possedute quando si inserisce l'investimento, a oggi o alla data di inizio del membro. Gli acquisti precedenti non si inseriscono; nessuna operazione può avere una data precedente. Un investimento comprato dopo può non averla.
- **Acquisto** (`buy`): data, pagato in tutto **commissioni comprese**, commissioni, quote o prezzo (uno ricava l'altro). Le quote possono mancare: si completano dopo.
- **Vendita** (`sell`): data, quote, incassato netto.
- **Cedola** (`income`): data e importo netto.
- **Prezzo:** quando si vuole; uno per giorno. Quello a mano sostituisce quello automatico dello stesso giorno.

## 2. Calcoli

In Postgres (`investment_position`, `my_investments`, `my_investments_total`): l'app mostra i numeri, non li calcola. Operazioni in ordine di data; nello stesso giorno prima la posizione iniziale, poi gli acquisti, poi le vendite.

- **Valore** = quote × ultimo prezzo confermato, arrotondato al centesimo, più i versamenti senza quote. Senza nessun prezzo il valore è il costo.
- **Costo** = posizione iniziale + acquisti, commissioni comprese. Una **vendita** toglie il costo in proporzione alle quote vendute (costo medio); con l'ultima quota il costo va a zero, senza resti. **Realizzato** = incassato − costo tolto.
- **Versamento senza quote:** conta nel valore e nel costo per l'importo pagato, quindi con guadagno zero, finché non si inseriscono le quote. Il patrimonio non scende perché un acquisto è appena partito.
- **Prezzo medio** = costo delle quote ÷ quote, senza i versamenti in attesa.
- **Dall'acquisto** = valore − costo; percentuale sul costo.
- **Dall'inizio dell'anno** = valore − valore al 31 dicembre − acquisti dell'anno + vendite dell'anno; percentuale sulla somma di valore al 31 dicembre e acquisti dell'anno.
  - Il valore al 31 dicembre usa le quote di quel giorno e l'ultimo prezzo confermato fino a quel giorno.
  - Una posizione iniziale datata nell'anno vale come posseduta al 31 dicembre.
  - Se servono quote al 31 dicembre e un prezzo fino a quel giorno non c'è, il dato manca e la riga dice "Manca il prezzo del 31 dic" con "Aggiungi".
  - Un investimento comprato durante l'anno parte da zero.
- **Peso** = valore ÷ (totale dei conti + investimenti). "—" se quella somma è nulla o negativa.
- **Cedole:** fuori dai guadagni; sono entrate del bilancio.
- **Archiviati:** fuori dal totale e dai pesi.

Percentuali in punti base (20,90% = 2090).

**Esempio.** Anna ha 100 quote del Fondo Alfa costate 1.000,00 €; il prezzo a fine anno è 11,00 €. A febbraio compra 10 quote per 120,00 €, a marzo ne vende 55 per 700,00 €, ad aprile versa 50,00 € e le quote non sono ancora arrivate. Costo delle quote: 1.120,00 € − 560,00 € = 560,00 €; realizzato 140,00 €. Con il prezzo a 12,50 € il valore è 55 × 12,50 + 50,00 = **737,50 €**, il costo 610,00 €, dall'acquisto **+127,50 € (+20,90%)**. Dall'inizio dell'anno: 737,50 − 1.100,00 − 170,00 + 700,00 = **+167,50 € (+13,19%)**.

**La storia resta sempre valida:** nessuna vendita oltre le quote possedute quel giorno, nemmeno correggendo o eliminando un'operazione passata.

## 3. Schermate (INV.2)

### H1 — card Investimenti
- Dopo le banche e prima dei conti manuali. Testata: "Investimenti", valore totale, "+127,50 € (+20,90%) dall'acquisto". Una riga per investimento: nome, "18,00% · prezzo del 28 giu", valore e guadagno con la freccia. Tocco → H7.
- "Aggiorna i prezzi" e "Aggiungi" → H8. Sotto il totale dei conti, "Con gli investimenti …" (il patrimonio); con i grafici sono le pagine "Investimenti" e "Patrimonio" della card in alto ([`grafici.md`](grafici.md)).
- **Senza investimenti** la card non c'è: in fondo a H1 "Aggiungi un investimento".
- **Archiviati:** riga "Investimenti archiviati · 1" sotto le altre; il tocco li mostra.
- Prezzo più vecchio di **30 giorni**: la data in `avviso` con `schedule`. Nessun avviso nell'hub o nel Riepilogo.

### H7 — Dettaglio investimento (`/finance/accounts/investments/:id`)
- Valore e peso; grafico del valore e, tratteggiato, del costo ([`grafici.md`](grafici.md)); dall'acquisto, dall'inizio dell'anno, ultimo prezzo (data e origine), quote, prezzo medio, costo; "Acquisto" e "Vendita"; operazioni dalla più recente. Tocco su un'operazione: modifica, elimina.
- Menu ⋮: "Aggiungi una cedola", "Modifica" (nome, ISIN, tipo), "Archivia" / "Ripristina". Con zero quote l'app propone di archiviare.

### H8 — Nuovo investimento (`/finance/accounts/investments/new`)
- I dati della sezione 1, con "Vale oggi" calcolato. La posizione iniziale ha la data di oggi, che si cambia poi da H7. Senza quote si salva solo l'investimento. ISIN già presente, anche in un investimento archiviato: "Hai già questo investimento" con il link.

### Fogli
- **Aggiorna i prezzi:** una data e un campo per investimento, precompilato in grigio; si salvano solo quelli toccati.
- **Acquisto, Vendita, Cedola, Posizione iniziale:** i campi della sezione 1. In "Vendita" il tasto "Tutte" scrive le quote possedute. In modifica anche "Elimina l'operazione", con conferma.
- **Storico dei prezzi** (da "Vedi" in H7, sotto l'ultimo prezzo): un giorno per riga, dal più recente, 50 alla volta, con data, origine ("a mano" o "automatico") e differenza dal prezzo in uso precedente, in euro e in percentuale. Sono gli stessi prezzi del grafico di andamento.
  - **Ogni modifica resta:** sotto un prezzo corretto "Corretto il 12 lug 2031: era 8,3000 €, automatico"; un prezzo eliminato resta barrato, "Eliminato il …", e non conta più in nessun calcolo. Un automatico che aspetta conferma non è in uso: entra nello storico quando si conferma.
  - Toccando un prezzo in uso si corregge; il cestino lo elimina, con "Annulla".
  - Le modifiche si registrano da quando c'è questa funzione: di quelle precedenti resta solo l'ultimo valore.
  - Senza connessione: solo i prezzi in uso, e l'avviso che variazioni e correzioni non si leggono.
- Il prezzo medio si mostra con 4 decimali. Un salvataggio ripetuto dopo un errore di rete non crea due operazioni.

### Stati
- **Offline:** ultimi dati e "Serve la connessione" sulle modifiche. In H1 la card si vede anche quando i conti non si leggono; lo storico dei prezzi si apre in sola lettura. **Errore:** "Non riesco a leggere gli investimenti" con "Riprova", senza bloccare i conti.
- **Tablet:** layout del telefono, 640 dp. **Testo al 200%:** il valore sotto il nome.

## 4. Collegamento con i movimenti (INV.3)

- L'addebito di un acquisto è un **Risparmio** collegato all'investimento, non un giroconto; l'accredito di una vendita è un Risparmio in entrata. Una cedola è un'**Entrata**, categoria Rendimenti.
- Il collegamento è con la **riga** del movimento: un addebito unico per due investimenti si divide in righe.
- L'app **propone** l'abbinamento (stesso importo, data tra 5 giorni prima e 10 dopo) e non lo fa da sola, tranne con un PAC. Si scollega sempre: il movimento resta Risparmio e l'operazione resta dov'è, e l'app non glielo propone più.
- **Da E1:** con il tipo Risparmio compare "Investimento"; scelto l'investimento si apre "Acquisto" (o "Vendita" per un'entrata) già compilato, con l'importo bloccato. Se nell'investimento c'è già un'operazione senza movimento con lo stesso importo e la data vicina, il tasto è "Collega l'acquisto del 10 lug": così non si inserisce due volte. "Vendita" elenca gli investimenti con quote, e quelli venduti del tutto solo se la loro vendita è già inserita e aspetta il movimento.
- **Nei fogli Acquisto, Vendita e Cedola:** scritto l'importo, in alto compare il movimento trovato ("Addebito del 10 lug", importo e conto), il più vicino alla data; "Cambia" mostra gli altri e "Nessuno". Si collega solo salvando. La data diventa quella del movimento, se non è già stata scelta. Con "Nessuno" l'app non propone altri movimenti per quell'operazione. Se è collegata, "Scollega" e l'importo in sola lettura.
- **In H7:** sotto un'operazione senza movimento, la proposta con "No" e "Collega" ("Scegli" se i movimenti sono più di uno). Le operazioni collegate dicono "Automatico" o "Collegato".

**Quali movimenti:** righe in EUR di un proprio conto, con **lo stesso importo** dell'operazione, senza altri collegamenti e non rate. Per un acquisto o una vendita: da classificare, Risparmio, o già Spesa (Entrata per una vendita) **solo di chi ha pagato**; una riga condivisa non si propone, perché collegarla cambierebbe quello che devono gli altri. Per una cedola: da classificare o Entrata. Collegando:
- acquisto e vendita: la riga diventa Risparmio, senza categoria né tag, solo di chi ha pagato;
- cedola: una riga da classificare diventa Entrata nella categoria condivisa "Rendimenti"; una già classificata resta com'è. Se quella categoria non c'è più, prima si classifica il movimento.

**Finché è collegata** la riga non si riclassifica, non si divide e non cambia importo ("Annulla prima il collegamento"), e l'importo dell'operazione non cambia; data, quote e commissioni sì. Un movimento manuale collegato si può eliminare: l'operazione resta, scollegata. Eliminando un'operazione il movimento resta Risparmio.

## 5. Piani di accumulo, PAC (INV.3)

- **Un PAC attivo per investimento.** L'app riconosce i versamenti, non li esegue. Dati: importo, commissioni, cadenza (1, 2, 3, 6 o 12 mesi), giorno, conto, primo versamento, ultimo facoltativo. Giorno 29–31: nei mesi corti l'ultimo giorno.
- **In H7:** menu ⋮ "Aggiungi un PAC"; poi "PAC · 50,00 € al mese", "Prossimo il 10 lug", con "Modifica", "Sospendi" ed "Elimina" (le operazioni restano). Cambiando importo o cadenza il piano si chiude e se ne apre uno nuovo: lo storico resta giusto.
- **Riconoscimento:** uscita del conto scelto, importo uguale, data da 3 giorni prima a 7 dopo quella prevista, riga non classificata e senza collegamenti. Un solo candidato: diventa Risparmio e crea l'acquisto, con l'etichetta "Automatico"; più candidati, o una riga già classificata a mano: l'app propone. Un interruttore spegne il collegamento automatico. Regole complete in [`sincronizzazione.md`](sincronizzazione.md), 7.6.
- **Foglio "Versamento periodico"** (nuovo e "Modifica"): importo, commissioni, "Ogni", "Il giorno", "Dal conto" (i propri conti non archiviati, tranne PayPal), "Primo versamento", "Ultimo (facoltativo)", "Collega gli addebiti da solo". Il giorno e la data del primo versamento si muovono insieme. Quando il piano ha versamenti fatti, "Primo versamento" non c'è; cambiando importo, commissioni, cadenza, giorno o conto compare "Con i nuovi dati dal", con il prossimo versamento già scelto. In "Modifica" anche "Sospendi" / "Riprendi" ed "Elimina il PAC" (con conferma).
- **Versamenti che aspettano**, sotto il piano: con movimenti possibili "Salta" e "Collega" / "Scegli", che aprono "Acquisto" già compilato; senza, "Salta" e "Inserisci a mano". "Salta" ha "Annulla" nello snackbar.
- **Quote:** sempre confermate a mano. In H7 "Quote da inserire" con "Completa", che chiede solo prezzo e quote; il prezzo di un altro giorno usato per la stima non si salva come prezzo del giorno. Stima = (importo − commissioni) ÷ prezzo confermato più vicino alla data del versamento, se dista al più 10 giorni.
- **"Scollega"** toglie l'operazione e riporta il movimento da classificare; l'app non lo ricollega più. Il versamento torna aperto: se arriva il movimento giusto si riconosce quello, altrimenti si salta. Vale lo stesso eliminando l'operazione.
- **Versamento non trovato** 10 giorni dopo la data: in H7 "Versamento del 10 lug non trovato" con "Inserisci a mano" e "Salta". Nessuna notifica. Conto non collegato alla banca: a ogni data H7 propone "Inserisci a mano".

**Quali versamenti:** le date del piano dal primo versamento, mai prima della posizione iniziale né della data di inizio del membro. Un versamento è **fatto** quando ha un acquisto, automatico, scelto tra le proposte o inserito a mano; un acquisto a mano con l'importo del piano e la data tra 3 giorni prima e 7 dopo quella prevista vale come quel versamento, anche se c'era già prima del piano: così non si conta due volte.

**Modifiche al piano:**
- senza versamenti fatti o saltati il piano si modifica e basta;
- poi, cambiando importo, commissioni, cadenza, giorno, conto o primo versamento, il piano si chiude il giorno prima del **primo versamento nuovo**, che è dopo l'ultimo già fatto o saltato; i versamenti del vecchio ancora in arrivo si riconoscono con il vecchio importo;
- ultimo versamento, collegamento automatico e sospensione si cambiano sempre sullo stesso piano;
- **sospeso:** nessun versamento dal giorno della sospensione; "Riprendi" salta quelli del periodo. Archiviare l'investimento sospende il piano, che resta sospeso anche dopo "Ripristina".

## 6. Prezzo automatico (INV.4)

Il server legge il prezzo una volta al giorno dalla pagina pubblica "valori quota" della società di gestione. Oggi l'unica fonte è Credem Euromobiliare Asset Management: vale per tutti i suoi fondi, non per quelli di altre società. Senza una fonte tutto funziona a mano.

**Chi lo vede.** Solo gli account abilitati sul server, uno per uno, nella tabella `auto_price_access`: la lettura è per uso personale, quindi non è per tutti. Gli altri non vedono niente, nemmeno chi non è più abilitato. L'elenco si scrive a mano sul progetto e non sta mai nel repository.

**In H7**, sotto l'ultimo prezzo, per un investimento con l'ISIN e non archiviato:
- **"Prezzo automatico"**, un interruttore, spento di base: "Dal sito della società, una volta al giorno". Acceso, "Letto il 12 feb" (l'ultima lettura riuscita).
- Accendendolo il server cerca il fondo e salva subito l'ultimo prezzo. Se non riesce resta spento e il motivo resta nella pagina, con "Riprova".
- **Lettura fallita:** riga in `avviso` con "Riprova", che legge subito: "Non riesco a leggere il prezzo dal sito" (il sito non risponde, la pagina è cambiata, o nessuna lettura riuscita da due giorni) o "Il fondo non è più sul sito". Resta l'ultimo prezzo, e si può scriverne uno a mano.
- **Prezzo da confermare:** "Nuovo prezzo 9,50 € del 12 feb" con "Scarta" e "Conferma".
- In H1, al posto della data del prezzo: "prezzo non letto" o "prezzo da confermare", in `avviso`.
- Spegnendolo i prezzi in uso restano; quello da confermare si elimina. Cambiando l'ISIN si spegne da solo. Un investimento archiviato non si legge. Dopo "Ripristina" i due giorni senza letture ripartono da zero, così non compare un errore prima della lettura successiva.

**Regole:**
- **Il fondo si riconosce dall'ISIN.** La pagina dei prezzi non lo riporta: il server apre le pagine dei fondi con il nome più simile (al massimo 5), anche se scritto attaccato o senza il nome della società, e accetta solo quella con lo stesso ISIN. Una volta trovato, il nome si può cambiare. Poi si legge una sola pagina al giorno, qualunque sia il numero di fondi.
- Si salva solo un prezzo con una data **più recente dell'ultima letta**: finché resta acceso, uno eliminato o scartato non torna. Quello scritto a mano per lo stesso giorno vince, e uno scritto per quel giorno o dopo toglie quello che aspetta.
- Un prezzo che si scarta di **oltre il 10%** dall'ultimo in uso aspetta la conferma del proprietario e intanto non si usa; ne aspetta uno solo, il più recente.
- Lo storico parte dal giorno in cui si accende: i prezzi passati non si scaricano.
- Il prezzo ha qualche giorno di ritardo, come sul sito.

**Edge Function `fund-prices`** (`POST`, `verify_jwt = false`, controllo proprio):
- **Dal job** (`x-sync-secret`, o una chiave segreta in `apikey`): legge la pagina e salva l'esito di ogni investimento con `record_auto_price`; risponde `202` e continua con `waitUntil`. Il job `fund-prices` parte ogni giorno alle 19:20 UTC, solo se c'è qualcosa da leggere.
- **Dal proprietario** (JWT) con `{"investment_id": …}`: accende il prezzo automatico, o lo rilegge. Risposta `{"ok": true, "result": "saved" | "waiting" | "unchanged"}`. Errori: `400 invalid_request`, `401 unauthorized`, `403 member_not_eligible` e `auto_price_not_allowed`, `404 not_found` e `fund_not_found`, `409 isin_required`, `isin_changed` e `investment_archived`, `502 price_unavailable` e `database_unavailable`, `500 internal`.
- **Tempi:** al massimo 20 secondi per tutta la lettura, meno dei 30 che aspetta l'app; senza risposta l'app rilegge i dati, perché il server può avercela fatta.
- **La pagina:** una riga vale solo con un fondo, un prezzo in euro e una data valida; lo stesso fondo con due prezzi diversi non vale. Una pagina senza nessun prezzo è un errore. Non si usano le pagine che `robots.txt` esclude (lo storico) e non si aggira un eventuale blocco del sito.
- **Log:** solo passi, codici e conteggi; mai fondi, ISIN, prezzi o id.
