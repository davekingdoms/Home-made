# Conti

Schermate **H1 I tuoi conti**, **H2 Dettaglio conto**, **H4 Collega banca**, **H5 Conto manuale**, **H6 La tua applicazione Enable Banking** e i fogli **H3 Conta i contanti**, "Saldo mostrato" e "Saldo iniziale"; righe di stato delle banche, note da `sync_runs`, sincronizzazione manuale, saldi PayPal per valuta. Rotte in [`navigazione.md`](navigazione.md), lato server in [`sincronizzazione.md`](sincronizzazione.md), tabelle in [`schema.md`](schema.md), componenti e colori in [`stile.md`](stile.md).

Esempi inventati: Anna, Bruno, Carla; "Banca Alfa", "Banca Beta"; importi e date di fantasia.

**Nel codice:** con la PR 7.2 H6 e H4; con la 7.3 H1, H2, H5, la sincronizzazione manuale e le pillole degli avvisi dell'hub; H3 con la 7.4.

## 0. Regole comuni

- **Solo i propri conti** (`owner_member_id` = proprio membro), mai quelli degli altri membri; raggruppati per banca (`bank_connections`); consenso e sincronizzazione per banca.
- **Saldo di un conto della banca, della carta o di PayPal:** letto da `account_balances`, **mai calcolato dai movimenti** (unica eccezione: i giorni passati del grafico, [`grafici.md`](grafici.md), sezione 2). Saldo mostrato = tipo `preferred_balance_type`; se è null o manca in EUR, il primo presente tra `ITAV`, `CLAV`, `XPCD`, `ITBD`, `CLBD`, poi qualunque altro tipo in ordine alfabetico; senza un saldo in EUR la riga mostra "—" e nel totale conta 0. È la stessa regola di `my_accounts_total()`: riga e totale non divergono mai.
- **Saldo di Contanti e dei conti manuali:** `opening_balance_cents` (null = 0) + importi delle transazioni del conto non eliminate e in EUR; i manuali uniti a un'importata (`merged_into_id`) non contano.
- **Totale** = `my_accounts_total()`: conti non archiviati e non esclusi dal totale, solo EUR.
- **Investimenti:** fuori da questo totale; dati, calcoli e schermate in [`investimenti.md`](investimenti.md).
- **Nomi dei tipi di saldo:** **Disponibile** (`ITAV`, `CLAV`), **Atteso** (`XPCD`), **Contabile** (`ITBD`, `CLBD`), **Altro** (ogni altro tipo, es. `OTHR`); sulla carta di credito (`cash_account_type` `CARD`) `OTHR` è la disponibilità sul plafond e si chiama **Disponibilità residua**.
- **Importi:** cifre tabellari, segno meno tipografico, formato italiano; un saldo negativo in `onSurface` con il segno (non è un credito o un debito tra membri: niente `credito`/`debito`).
- **Nome della banca** = `aspsp_name` come lo nomina Enable Banking, non rinominabile. **Nome del conto** = `display_name`, predefinito "Banca 1234" (carta: "Prodotto 5678"; PayPal: "PayPal"), rinominabile. Con più di un PayPal non archiviato, ogni PayPal con il nome predefinito si mostra "PayPal (email)".
- **Identificativo** (IBAN, carta, email) solo al proprietario, mascherato: "IT…1234".
- **Tablet:** tutte le schermate e i fogli nel layout del telefono, centrati, larghezza massima 640 dp.
- **Testo di sistema** fino al 200%, con scorrimento.
- **Offline:** ultimi dati salvati e chip "Offline"; Collega, Aggiorna, Riprova e Rinnova disattivati con "Serve la connessione". Nella 7.3 i dati di H1 restano solo in memoria (l'ultima lettura della sessione, non sul dispositivo) e le modifiche ai conti (H2, H5) si fanno solo online: offline "Serve la connessione" (la coda per i conti è in `miglioramenti.md`).

## H1 — I tuoi conti (`/finance/accounts`)

### H1.1 Scopo
Il totale dei propri conti e lo stato di ogni banca; agire sui problemi (rinnovo, nuovo tentativo); aprire un conto, collegare una banca, creare un conto manuale, impostare la propria applicazione Enable Banking. Si apre dalla barra (Conti), dalla card dei conti del Riepilogo, dalla pillola dell'hub con un membro e dagli avvisi delle banche.

### H1.2 Contenuti, dall'alto
1. **Card in evidenza** in alto ([`stile.md`](stile.md)), con la stessa banda di Analisi: "I tuoi conti" (bodySmall), il totale (displaySmall) e "Aggiornato alle 13:10" (ultima `last_success_at` delle proprie connessioni; "ieri alle 20:10", "il 3 dic" se più vecchia). Con 2 o più membri la riga con l'icona `lock` "Gli altri membri vedono i loro conti.". Con almeno 7 giorni di dati c'è il **grafico di andamento** ([`grafici.md`](grafici.md)): l'aggiornamento passa accanto al titolo ("I tuoi conti · aggiornato alle 13:10") e, con degli investimenti, la card ha tre pagine da scorrere.
2. **Una card per banca**, in ordine di nome: biscotto 40 in `tertiary` con il logo della banca (da `eb-banks`, letto una volta per sessione) o, senza logo, l'iniziale, nome della banca (titleMedium), **riga di stato** (H1.3) e, se serve, la pillola "Rinnova" o "Riprova"; le note (H1.4); una riga per conto non archiviato con nome, sottotitolo ("Conto corrente · 1234", "Carta di credito · 5678", "PayPal"), saldo mostrato ed etichette "Escluso dal totale" (`visibility_off`) e "Non aggiornato" (`sync_problem`, `avviso`). Tocco → H2.
3. Card **"Investimenti"**, se ce ne sono, e sotto il totale la riga "Con gli investimenti …" (con i grafici è la pagina "Patrimonio"); senza investimenti, in fondo "Aggiungi un investimento" ([`investimenti.md`](investimenti.md), sezione 3).
4. Card "Conti manuali": Contanti per primo, poi i conti manuali per nome. Tocco → H2.
5. Bottone principale **"Collega banca"** → H4; bottone tonale **"Conto manuale"** → H5; riga **"La tua applicazione Enable Banking"** con "Impostata" o "Da impostare" → H6; riga "Conti archiviati · 2" se ce ne sono.
6. **Trascina per aggiornare:** sincronizzazione manuale di tutte le proprie banche attive (sezione "Sincronizzazione manuale").

### H1.3 Riga di stato della banca
Letta da `bank_connections` del proprio membro; il motivo dal codice di `last_error`.

| Stato | Riga di stato | Colore, icona | Azione |
|---|---|---|---|
| attiva e aggiornata | "Aggiornata alle 13:10 · consenso fino al 14 mag 2031" (senza aggiornamenti: "In attesa del primo aggiornamento") | `onSurfaceVariant` | — |
| consenso in scadenza (`active`, `valid_until` entro 7 giorni) | "Consenso in scadenza tra 5 giorni" / "domani" / "oggi" | `avviso`, `schedule` | **Rinnova** |
| consenso scaduto (`expired`, o `active` con `valid_until` passata) | "Consenso scaduto il 14 mag" | `error`, `link_off` | **Rinnova** |
| consenso revocato (`revoked` con `consent_revoked`, anche dopo un cambio di applicazione) | "Consenso revocato dalla banca" | `error`, `link_off` | **Rinnova** |
| collegamento chiuso con l'eliminazione dell'applicazione (`revoked` con `credentials_deleted`), con una nuova applicazione impostata | "Collegamento chiuso: rinnova per riprendere" | `error`, `link_off` | **Rinnova** |
| `rate_limited` | "Limite di aggiornamenti della banca raggiunto" | `error`, `sync_problem` | Riprova |
| `bank_unavailable` | "La banca non risponde" | `error`, `sync_problem` | Riprova |
| `partial` | "Aggiornamento non riuscito · 1 conto non aggiornato" | `error`, `sync_problem` | Riprova |
| altri errori (`last_success_at` null o precedente a `last_sync_at`) | "Aggiornamento non riuscito" | `error`, `sync_problem` | Riprova |
| `no_credentials`, `invalid_credentials`, o `credentials_deleted` senza applicazione | "Credenziali Enable Banking da reimpostare" | `error`, `key_off` | il tocco sulla riga apre H6 |
| aggiornamento in corso | "Aggiornamento in corso…" con indicatore 16 | `onSurfaceVariant` | — |

- `pending` e `revoked` senza codice: la banca non compare.
- "Rinnova" apre H4 dal passo 2 per quella banca (`/finance/accounts/link?connection=<id>`). "Riprova" aggiorna quella banca (sezione "Sincronizzazione manuale").

### H1.4 Note da `sync_runs`
Solo in H1 (sulla banca) e in H2 (sul conto), mai in hub o Riepilogo; icona `info` 16 in `onSurfaceVariant`.

| Dato | Dove | Testo | Per quanto |
|---|---|---|---|
| `history_incomplete` della prima sincronizzazione, con `history_from` dopo la data di inizio | H2 | "Movimenti dal 3 gen: la banca non ha dato quelli precedenti. Aggiungi a mano quelli che mancano." | sempre |
| `rows_invalid` > 0 | H2 | "2 movimenti della banca non si leggono e non sono stati importati." | 7 giorni |
| `purchase_already_classified` > 0 | banca PayPal in H1 | "1 acquisto a rate era già classificato come spesa: ora conta il piano. Elimina la spesa da Movimenti." | 7 giorni |
| `paypal_email_taken` sull'ultimo collegamento | H2 del PayPal | "Questa email PayPal è già di un altro account: i conguagli con questo PayPal non si riconoscono da soli." | finché vale |

### H1.5 Stati
- **Nessuna banca:** card "Collega la tua prima banca" con "I conti e i movimenti arrivano da soli, tre volte al giorno." e "Collega banca"; Contanti resta sotto.
- **Caricamento:** segnaposto; **errore senza dati:** "Non riesco a leggere i conti" con "Riprova".
- **Prima della data di inizio del membro:** "Collega banca" disattivato con "Potrai collegare le banche dal 1° gen."; Contanti e conti manuali utilizzabili.

### H1.6 Membri, tablet
Ognuno vede solo i propri conti; con un membro niente riga "Gli altri membri vedono i loro conti". Tablet: 640 dp centrato. Con testo grande nome e saldo vanno su due righe e la pillola sotto la riga di stato.

## H2 — Dettaglio conto (`/finance/accounts/:accountId`)

- **Conto della banca, della carta o di PayPal:** barra con nome e menu ⋮; sottotitolo "Banca Alfa · Conto corrente · IT…1234"; saldo mostrato con il tipo e la data ("al 6 dic, 13:10"); il grafico di andamento ([`grafici.md`](grafici.md)); gli altri tipi in EUR; per PayPal un saldo per valuta (EUR per primo) con "Nel totale contano solo gli euro.". Voci: "Saldo mostrato" (foglio), interruttore "Conta nel totale" ("Il conto resta nei movimenti e nel bilancio." quando è spento), "Aggiornato alle 13:10" con "Aggiorna", "Consenso fino al 14 mag 2031" con "Rinnova" se in scadenza o scaduto, "Addebiti su" per PayPal. Note di H1.4; ultimi 5 movimenti e "Vedi tutti" (D1 Tutti con il chip del conto). Menu: "Rinomina" (vuoto = nome predefinito), "Archivia" ("Archiviare il conto?" · "Non si importano più i suoi movimenti e non conta nel totale. Quelli già arrivati restano."; snackbar "Conto archiviato · Annulla"), "Ripristina" per un archiviato. Niente "Scollega banca" nella fase 1. Un conto archiviato dal server a un rinnovo (`archived_by_server`) mostra "Non più autorizzato dalla banca: collegalo di nuovo per riprenderlo." con "Collega di nuovo" → H4 per quella banca, al posto di "Ripristina" (il database non lo lascia ripristinare: la sincronizzazione chiederebbe alla banca un conto fuori dal consenso); un rinnovo che lo restituisce lo riprende.
- **Contanti:** non rinominabile né archiviabile; saldo con "Saldo calcolato dai movimenti"; "Saldo iniziale al 1° gen" ("Non indicato") con "Modifica"; "Conta nel totale"; bottone "Conta i contanti" → H3 (con la 7.4: nella 7.3 il bottone non c'è).
- **Conto manuale:** come Contanti, con il tipo nel sottotitolo ("Carta di credito · conto manuale") e il menu con "Rinomina", "Archivia" (o "Ripristina") ed "Elimina"; niente "Conta i contanti".
- **"Elimina" di un conto manuale**, anche archiviato, nel menu ⋮ in `error`; solo online. Toglie il conto **e tutti i suoi movimenti**, anche per gli altri membri coinvolti. I conti delle banche si possono solo archiviare; Contanti né l'uno né l'altro.
  - **Conferma** con tasto rosso: "Eliminare il conto?" · "Spariscono il conto e i suoi 12 movimenti. 4 sono condivisi: cambia anche il saldo tra i membri. I suoi giroconti si annullano. Non si può tornare indietro: per tenere lo storico usa «Archivia»." · "Elimina". Senza movimenti: "Il conto non ha movimenti. Non si può tornare indietro."; per un conto già archiviato "… per tenere lo storico lascialo archiviato.". I numeri vengono dalla cache.
  - **Cosa succede** (`delete_manual_account`, [`schema.md`](schema.md), sezione 4): i giroconti si annullano come da E1 (il movimento di una banca sull'altro conto torna da classificare, quello manuale si elimina); i conguagli restano, senza il movimento collegato; gli anticipi rimborsati su quel conto si riaprono per quell'importo; un PAC pagato da quel conto si chiude; gli acquisti e le vendite degli investimenti restano, senza il movimento collegato.
  - **Esiti:** "Conto eliminato" e si torna a H1; con un anticipo su un suo movimento, anche già rimborsato (non quelli chiusi con "Trasforma in spesa"), "Togli prima gli anticipi dei suoi movimenti e i loro rimborsi": come per l'eliminazione di un movimento solo, prima si annullano i rimborsi e poi si toglie l'anticipo; con modifiche ancora sul dispositivo "Prima invia o scarta le modifiche dei suoi movimenti"; "Modificato altrove: riprova"; "Serve la connessione".
- **Foglio "Saldo mostrato":** radio "Predefinito" (con il tipo che risulterebbe) e una riga per tipo in EUR; salva `preferred_balance_type`. Non per PayPal, Contanti e manuali.
- **Foglio "Saldo iniziale":** "al 1° gen, la tua data di inizio"; importo (per una carta manuale l'interruttore "Debito"); "Non è un'entrata e non conta nel bilancio: cambia solo il saldo del conto."; salva `opening_balance_cents`. Per Contanti senza saldo anche "Non lo so: conterò i contanti".

## H3 — Conta i contanti (foglio)

"Quanti contanti hai adesso?" con l'importo; righe "Nell'app", "Contati", "Differenza". Con una differenza: "Registra la differenza" → movimento manuale (spesa o entrata, categoria Differenza di cassa, quota Mia, conto Contanti, data di oggi), snackbar "Differenza registrata · Annulla". Senza differenza: "I conti tornano.". Prima conta senza saldo iniziale: "Non avevi indicato i contanti al 1° gen: questa conta diventa il saldo iniziale, non una differenza." e "Imposta il saldo iniziale" (saldo iniziale = contati − somma dei movimenti del conto). Se il risultato fosse negativo (per esempio un prelievo non contato), il saldo iniziale è 0 e il resto diventa una Differenza di cassa, con la nota "Il resto diventa una differenza di cassa di −20,00 €." (importo di esempio). Offline la differenza nasce "Da inviare" ([`inserimento.md`](inserimento.md)); il saldo iniziale si imposta solo online ("Serve la connessione"), come le altre modifiche ai conti. Disattivato prima della data di inizio.

## H4 — Collega banca (`/finance/accounts/link`)

Rinnovo: `?connection=<id>` apre il passo 2 con la banca di quella connessione.

### H4.1 Passo 1 — Scegli la banca
Titolo "Collega banca", campo "Cerca la tua banca", elenco delle banche **italiane** da `eb-banks` (logo nel biscotto se c'è, altrimenti l'iniziale). Senza ricerca si vedono solo le proprie banche già collegate, in cima con la nota "Già collegata: rinnova o aggiungi conti", e le **banche principali**, poi il bottone "Tutte le banche · N" che mostra l'elenco intero; la ricerca cerca sempre su tutte. Le principali sono un elenco fisso nell'app di parole del nome (Intesa Sanpaolo, UniCredit, Banco BPM, BPER, Crédit Agricole, Monte dei Paschi, BNL, Poste, Fineco, Mediolanum, ING, N26, Revolut), confrontate con le parole intere del nome dato da Enable Banking senza accenti né maiuscole: una banca che Enable Banking non elenca tra le italiane non compare. Le banche che `eb-banks` segna `beta` hanno l'etichetta "Beta" accanto al nome.

### H4.2 Passo 2 — Prima di aprire (foglio)
"Collega Banca Alfa" e le righe:
1. "Si apre il browser sul sito di Banca Alfa. Accedi e scegli i conti da collegare."
2. "Alcune banche chiedono di accedere due volte di fila: se dopo il primo accesso ricompare la pagina iniziale, completa anche il secondo."
3. "Finisci tutto nello stesso browser, entro 30 minuti."
4. "Il consenso dura fino al 7 giu 2031; ti avvisiamo prima della scadenza." (oggi + `maximum_consent_validity`)

Sotto, in `onSurfaceVariant`: "I conti vanno prima abilitati nella tua applicazione Enable Banking." Bottone "Apri la banca" → `eb-link-start` → indirizzo aperto nel **browser predefinito** (modalità esterna, non Custom Tab).

### H4.3 Passo 3 — In attesa
"Completa il collegamento nel browser", "Quando hai finito torni qui da solo." e "Annulla". **Ritorno:** `eb-callback` → pagina di ritorno su Pages (`/bank-link/` per `prod`, `/dev/bank-link/` per `dev`) con il tasto "Torna a Home-made", un intent di Android per il pacchetto del flavor, con lo schema del pacchetto (`<pacchetto>://bank-link/app/`) e solo `esito` e `codice`; se l'app non si apre, la pagina invita ad aprirla dall'icona ([`navigazione.md`](navigazione.md), sezione 2). Il ritorno arriva anche se Android ha chiuso l'app nel frattempo: si apre H4 sul risultato. Senza il link, al ritorno in primo piano H4 rilegge `bank_connections`: una connessione di quella banca diventata `active` dopo l'apertura del browser = riuscito; dopo 30 minuti senza esito, `link_expired`.

### H4.4 Passo 4 — Risultato
- **Riuscito:** spunta, "Banca Alfa collegata", i conti arrivati, "I movimenti arrivano tra poco." e "Fine" → H1. Per PayPal anche "Gli addebiti verso PayPal sulle tue banche diventano giroconti: la spesa è il pagamento PayPal." e "La tua email PayPal riconosce i conguagli.".
- **Non riuscito:** icona, titolo e testo della tabella, "Codice: …" per gli errori, "Riprova" (passo 2) e "Chiudi".
- **Scelta dei conti:** sulla pagina della banca; si importano tutti i conti restituiti; uno che non serve si archivia da H2.

| `esito` / `codice` | Titolo | Testo |
|---|---|---|
| `ok` | Banca collegata | I conti arrivano in Home-made tra poco. |
| `annullato` / `link_cancelled` | Collegamento annullato | Non hai autorizzato l'accesso: nessun conto collegato. |
| `errore` / `link_expired` | Collegamento scaduto | Il collegamento vale 30 minuti e una volta sola. Riprova e completa tutto nello stesso browser. |
| `errore` / `link_rejected` | La banca non ha dato l'accesso | Nessun conto collegato. Riprova più tardi. |
| `errore` / `link_no_accounts` | Nessun conto autorizzato | La banca non ha restituito conti. Controlla che siano abilitati nella tua applicazione Enable Banking, poi riprova. |
| `errore` / `link_failed` | Collegamento non completato | Qualcosa non ha funzionato al ritorno dalla banca. Riprova tra qualche minuto. |
| `errore` senza codice | Collegamento non completato | come `link_failed`, senza "Codice". |
| sconosciuto o assente | Esito non disponibile | Controlla qui in Conti se la banca risulta collegata. |

La pagina di ritorno usa gli stessi titoli e testi (con "Riprova da Home-made" e "Torna a Home-made per vedere lo stato dei conti").

### H4.5 Errori di `eb-banks` e `eb-link-start`
`no_credentials` e `invalid_credentials` → H6, poi di nuovo l'elenco; `bank_not_found` → "Banca non trovata: aggiorna l'elenco."; `member_not_eligible` → "Non puoi collegare banche da questo account."; nessuna risposta → "Serve la connessione."; `502` e `internal` → "Enable Banking non risponde: riprova tra qualche minuto.".

### H4.6 Nessun conto e rinnovo con meno conti
Con zero conti il collegamento finisce con `link_no_accounts` e una connessione già esistente resta com'era. Un rinnovo che restituisce meno conti archivia gli altri, segnati come archiviati dal server (H2: "Non più autorizzato"); un rinnovo che li restituisce di nuovo li riprende, con nome e preferenze. Un conto archiviato dal proprietario resta archiviato.

### H4.7 Stati, membri, tablet
Offline: "Serve la connessione", nessuna chiamata. Prima della data di inizio non si apre. Uguale con 1, 2 o N membri, ognuno con la propria applicazione. Tablet: 640 dp centrato.

## H5 — Conto manuale (`/finance/accounts/new`)

"Nuovo conto manuale", "×" e "Salva" (attivo con il nome). Campi: **Nome**; **Tipo** Conto · Carta di credito · Altro (`cash_account_type` `CACC`, `CARD`, `OTHR`); **"Saldo di oggi"** (per la carta "Debito di oggi", salvato negativo) in `opening_balance_cents`, facoltativo; valuta EUR. Nota: "Usalo per un conto che la banca non collega, per esempio una carta di credito. Spese ed entrate si inseriscono a mano con il +." Non si crea un secondo Contanti. Dopo il salvataggio → H2 del conto nuovo.

## H6 — La tua applicazione Enable Banking (`/finance/accounts/credentials`)

Si apre da H1 (riga "La tua applicazione Enable Banking" e riga di stato "Credenziali Enable Banking da reimpostare") e da H4 con `no_credentials` o `invalid_credentials`. Ogni persona usa la propria applicazione Enable Banking; il server la prova e la tiene in Vault ([`sincronizzazione.md`](sincronizzazione.md), sezione 2).

- **Senza applicazione:**
  - "Home-made legge i tuoi conti con la tua applicazione Enable Banking. Creala una volta sola seguendo la guida, poi inserisci qui il suo Application ID e il file della chiave privata." e "Apri la guida" (`{PAGES_BASE_URL}/guida/enable-banking/`, browser esterno);
  - card **"Indirizzo di ritorno"**: "Registralo nella tua applicazione come redirect URL.", l'indirizzo `{SUPABASE_URL}/functions/v1/eb-callback` del progetto della build e "Copia" (snackbar "Indirizzo copiato.");
  - campo **"Application ID"** e bottone tonale **"Scegli il file della chiave"** (selettore di sistema, senza filtro di tipo); dopo la scelta il nome del file con "Cambia file";
  - nota "La chiave va al server e resta solo lì: il telefono non la conserva.";
  - **"Salva"** (attivo con ID e file) → `eb-credentials`, durante "Controllo la chiave…"; poi "Applicazione salvata." (con connessioni fermate: "… 2 banche vanno rinnovate da Conti.") e si torna indietro.
- **Il file:** al massimo 16 KB, testo con l'intestazione `-----BEGIN … PRIVATE KEY-----`, altrimenti "Questo file non è una chiave privata (.pem).". Letto in memoria, mandato una volta e scartato in ogni caso; mai nei log; la copia che il selettore di Android lascia nella cache dell'app si cancella subito dopo la lettura.
- **Con l'applicazione:** "Impostata il 16 feb 2031", "Application ID: 1a2b3c4d…" (primi 8 caratteri), bottone tonale **"Sostituisci"** (riapre il modulo con l'ID attuale e "Annulla") e **"Elimina"** (contorno `error`). La chiave non torna mai al telefono (`my_eb_credentials()`).
- **Cambio di applicazione:** solo se l'Application ID cambia, prima di salvare la conferma "Cambi applicazione?" · "Le banche collegate con l'applicazione attuale si fermano e vanno rinnovate da Conti." · "Cambia". Con lo stesso ID e una chiave nuova nessuna conferma.
- **Elimina:** "Eliminare l'applicazione?" · "Le banche collegate si fermano e la chiave viene cancellata dal server. Per collegarle di nuovo servirà un'applicazione." · "Elimina"; snackbar "Applicazione eliminata.".
- **Errori:** `invalid_credentials` (anche `invalid_request`) → "Enable Banking non accetta questa chiave con questo Application ID. Controlla di aver scelto il file giusto."; nessuna risposta → "Serve la connessione."; altri → "Enable Banking non risponde: riprova tra qualche minuto."; lettura non riuscita → "Non riesco a leggere l'applicazione." con "Riprova".
- 1/2/N membri: uguale, ognuno la propria. Tablet: 640 dp centrato.

## Consenso in scadenza e rinnovo
Soglia di 7 giorni, uguale per hub, Riepilogo e H1. "Rinnova" apre H4 dal passo 2 per quella banca; negli avvisi dell'hub e in B2 la pillola "Rinnova" apre H4 con una banca sola e H1 con più banche, e l'avviso "Aggiornamento non riuscito" ha la pillola "Riprova" (sincronizzazione manuale di quelle banche); `complete_bank_link` riusa connessione e conti (stesso membro, banca e paese).

## Sincronizzazione manuale (7.3)
Trascina per aggiornare in Riepilogo, Movimenti e H1 = tutte le proprie connessioni attive; "Aggiorna" in H2 e "Riprova" = quella banca. L'app chiama `eb-sync` con il JWT dell'utente, riceve `run_id` e rilegge `sync_runs` ogni 2 secondi fino a 2 minuti. Nella 7.3 il Riepilogo non ha ancora il trascina per aggiornare (arriva con l'iterazione 6). Esiti: "Conti aggiornati" (· "3 movimenti nuovi"), "Aggiornamento già in corso", "Banca Alfa: 1 conto non aggiornato", "Consenso di Banca Alfa scaduto" (Rinnova), "Banca Alfa non accetta altri aggiornamenti per ora: riprova più tardi", "Aggiornamento di Banca Alfa non riuscito" (Riprova), "2 banche non aggiornate" (Vedi), "Serve la connessione", "L'aggiornamento continua: i dati arrivano tra poco".

## PayPal
In H1 il saldo in EUR; se ci sono altre valute non a zero, "Anche 12,40 USD · 3,00 GBP". In H2 un saldo per valuta. Il totale somma solo gli euro.
