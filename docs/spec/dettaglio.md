# Dettaglio e classificazione

Schermata **E1 Dettaglio transazione**, fogli **E2 Categoria**, **E3 Ripartizione**, **E4 Rimborsabile da terzi**, **E5 Tipo di movimento** e schermata **E6 Dettaglio del piano a rate**. Membri ed esempi inventati: Anna (chi usa l'app), Bruno, Carla; importi ed esercenti di fantasia. Funzioni del server: [`schema.md`](schema.md), sezione 5, "Funzioni della classificazione". Elenco e doppio pannello: [`movimenti.md`](movimenti.md). Rotte: [`navigazione.md`](navigazione.md). Componenti: [`stile.md`](stile.md).

**Quando arriva cosa.** Iterazione 5: E1 (con il prossimo da classificare e il pannello destro), E2, E3, E5 per Spesa, Entrata, "Spesa (reso o storno)", Risparmio senza salvadanaio e Giroconto a mano tra conti delle banche, carte e PayPal, coda offline (PR 5.3); menu ⋮ con divisione in righe, importo ed eliminazione di una riga, cambio di data e annullamento dei giroconti, conferma con tasto rosso, parte minima di E6 e pagamento PayPal finanziato in Collegamenti (PR 5.5). Iterazione 6: Conguaglio in E5 e annullamento dei conguagli. Iterazione 7: Contanti e conti manuali nel giroconto. Iterazione 8: E4, Anticipo e Rimborso in E5 (PR 8.2); "Ricevuto in contanti" e "Trasforma in spesa" in C3 (PR 8.3). Iterazione 9: resto di E6. Iterazione 10: salvadanaio nel Risparmio. Iterazione 11: notifiche e gestione delle categorie.

## 1. Scritture e coda offline

- **Ogni scrittura della classificazione passa dalla coda** (`pending_ops`, nella cache dell'account, [`movimenti.md`](movimenti.md), sezione 1): un'operazione = una riga con lo **stato completo voluto** (tipo, categoria, quote, tag, flag) e la `version` letta; si invia con `classify_lines`. Più modifiche della stessa riga prima dell'invio si **uniscono**: vale l'ultima, con la `version` letta per prima.
- **Sullo schermo subito:** elenco, badge, hub ed E1 mostrano la riga con le operazioni in attesa applicate sopra la cache. Il badge e il biscotto dell'hub = numero salvato di `unclassified_count()` meno gli elementi di Da classificare che le operazioni in attesa classificano, finché l'aggiornamento successivo non rilegge il numero. Un'operazione inviata resta sopra la cache finché la cache non ha la riga con la `version` restituita.
- **Invio:** subito con la rete; altrimenti a ogni ritorno in primo piano, dopo ogni aggiornamento riuscito della cache, a ogni operazione nuova e con tentativi a intervalli crescenti (5 s, 15 s, 30 s, 60 s, poi ogni 5 minuti) mentre l'app è in primo piano. Le operazioni in attesa partono insieme, nell'ordine di creazione, al più 500 per chiamata. Un errore di rete o del server (non un esito) lascia l'operazione in attesa.
- **Con "Annulla" nello snackbar** ("Classificato", "Resa personale"): l'operazione resta sul dispositivo finché lo snackbar è visibile, al più 10 secondi, e parte quando si chiude o l'app va in secondo piano; "Annulla" la toglie e la riga torna com'era. Così una riga da classificare torna da classificare senza una funzione apposta.
- **Esiti per riga** (`{status, error, version}`):
  - `ok` e `unchanged`: salvata;
  - `conflict` da E1: **vince l'ultima** (E1.9): l'app rilegge la riga, aggiorna la cache e rimanda lo stesso stato con la versione nuova, al più due volte; poi snackbar "Modificata anche altrove: vale la tua modifica" con "Annulla", che rimanda lo stato riletto (solo se era classificato). Se dopo i due invii c'è ancora conflitto, l'operazione è rifiutata con il motivo "modificato altrove". Dal foglio "Classifica N movimenti" **niente** riapplicazione (sotto);
  - **dal foglio "Classifica N movimenti"** ([`movimenti.md`](movimenti.md), D1.8): niente "Annulla" né trattenuta, l'invio parte subito. Se l'esito arriva con quell'invio, le righe non salvate (conflitto o altro motivo) **si tolgono dalla coda** e **restano selezionate** ("2 non classificati: modificati altrove"), senza "Non salvato"; se l'invio non riesce e l'esito arriva dopo, valgono le regole di questa sezione ("Non salvato" con "Correggi" e "Scarta");
  - `error` con `not_found`: l'operazione si toglie, la cache si aggiorna; con E1 aperto "Movimento eliminato" (proprietario) o "Non sei più coinvolto in questa spesa" e si torna all'elenco;
  - ogni altro `error`: l'operazione resta come **rifiutata dal server**: la riga torna come la vede il server, con l'etichetta **"Non salvato"** (icona `error`, in `error`) in Movimenti; in E1, in alto, **"Non salvato: «motivo»"** in `error` con **"Correggi"** (riapre le scelte rifiutate) e **"Scarta"**. Al ritorno della rete, se ce ne sono: snackbar "1 modifica non salvata · Vedi" (apre E1, o Da classificare/Tutti se sono più di una).
- **Etichetta "Da inviare"** (icona `schedule`) sulla riga e in E1 quando la prima prova d'invio non è andata.
- **Motivi** (chiavi di [`schema.md`](schema.md), sezione 5): `category_required` "manca la categoria"; `category_kind_mismatch` "la categoria non va con il tipo"; `category_archived` "la categoria è stata archiviata"; `personal_category_not_owned` "la categoria non è più disponibile"; `personal_tag_not_owned` "un tag non è più disponibile"; `shared_line_personal_category` "una spesa condivisa usa una categoria condivisa"; `shared_line_personal_tag` "una spesa condivisa usa solo tag condivisi"; `shared_line_cash_difference` "la Differenza di cassa non si divide"; `kind_not_allowed` "questo tipo non è possibile per questo movimento"; `saving_not_personal` "un risparmio è solo di chi ha pagato"; `no_members` "nessun membro nella ripartizione"; `member_not_eligible` "Bruno non può avere una quota in questa data" (il nome lo trova l'app tra i membri usciti o con la data di inizio successiva; se non lo trova, "un membro non può avere una quota in questa data"); `line_linked` "il movimento è collegato a un giroconto, a un conguaglio o a un anticipo"; `conflict` "modificato altrove"; delle azioni dirette (PR 5.5): `invalid_parts` e `invalid_amount` "la prima riga non può restare a zero o cambiare segno", `first_line` "la prima riga tiene il resto", `movement_before_start_date` "la data è prima dell'inizio", `plan_deleted` "il piano non c'è più", `funding_account_not_valid` "questo conto non può addebitare PayPal", `not_found` di un giroconto "il giroconto non c'è più"; degli anticipi e dei rimborsi (PR 8.2): `currency_not_supported` "solo in euro per ora", `invalid_advance` "questo movimento non può essere un anticipo", `split_not_allowed` "questa riga non si può dividere", `contact_not_valid` "la persona non è più nella tua rubrica", `advance_has_refunds` "l'anticipo ha già dei rimborsi", `advance_not_found` "l'anticipo non c'è più", `advance_not_open` "l'anticipo è già chiuso", `refund_exceeds_residual` "il rimborso supera quello che resta dell'anticipo"; ogni altra chiave "errore imprevisto". Nessun valore nei messaggi.
- **Solo con la rete** (niente coda): giroconto a mano (`set_manual_transfer`), nuova categoria, nuovo tag, categoria resa condivisa; offline sono disattivati con **"Serve la connessione"**.
- **Azioni dirette** (PR 5.5: dividere in righe, importo ed eliminazione di una riga, cambio di data, annullamento di un giroconto, classificazione del piano in E6, conto di addebito di PayPal in I13): solo con la rete, mai in coda. Prima si prova a inviare la coda; se sulle righe del movimento (per il piano, sulle sue rate) restano operazioni in attesa, inviate e non ancora in cache, o rifiutate, l'azione non parte: snackbar **"Prima invia o scarta le modifiche di questo movimento"**. Un conflitto (`conflict`, o un update senza righe) aggiorna la cache e fa **un solo** nuovo tentativo con la versione nuova, se l'azione ha ancora senso; poi snackbar **"Modificato altrove: riprova"**. Dopo un'azione riuscita la cache si aggiorna e lo snackbar non ha "Annulla" (nessuna funzione la disfa). Offline le voci sono disattivate con "Serve la connessione".
- **Uscita dall'account** con operazioni in attesa: prima si prova a inviarle; se ne restano, conferma con tasto rosso "Uscire senza inviare le modifiche?" · "N modifiche non sono ancora state inviate e andranno perse." · "Esci comunque".
- Dalla PR 7.4b la coda porta anche i movimenti nuovi (`save_manual_movement`, idempotente per id), inviati prima delle classificazioni, con le etichette "Da inviare" e "Non inviato" ([`inserimento.md`](inserimento.md), "Movimenti non inviati").

## 2. Regole comuni

- **Classificazione solo a mano**, niente suggerimenti. Il tipo iniziale secondo il segno (Spesa per le uscite, Entrata per le entrate) è il valore predefinito del modulo.
- **Visibilità:** chi è solo coinvolto vede solo le righe in cui è coinvolto (data, controparte e pagatore copiati sulla riga, importo della riga, quote); mai il totale, il conto, la descrizione della banca, né quante altre righe ci sono.
- **Permessi:** chi è solo coinvolto cambia tipo (Spesa, Entrata, Anticipo), categoria, 730, fuori dal bilancio, quote e tag della riga; il proprietario della transazione anche data, divisione in righe, collegamenti ed eliminazione (solo movimenti manuali). I movimenti importati non si eliminano.
- **Date:** nessun movimento prima della data di inizio di chi paga, nessuna quota prima della data di inizio del membro.
- **Quote:** pesi e centesimi li calcola il server; l'app usa lo stesso calcolo (`split_cents`, [`schema.md`](schema.md), sezione 6) solo per l'anteprima, con gli stessi casi di test. Mia, Condivisa e Per… sono il risultato delle quote; ogni riga ha almeno una quota; una riga condivisa ha solo categoria e tag condivisi.
- **Nessuna nota** nella fase 1.
- **Importi:** cifre tabellari, segno meno tipografico, formato italiano; entrate in `credito` con "+", uscite in `onSurface` con "−".
- Testo di sistema fino al 200%, con scorrimento.

## E1 — Dettaglio transazione

### E1.1 Scopo
Vedere un movimento e classificarne le righe; correggere una classificazione; vedere e (dalla PR 5.5) gestire collegamenti e abbinamenti automatici.

### E1.2 Struttura (telefono)
Rotta `/finance/transactions/:transactionId` dentro la scheda Movimenti; aperta da Da classificare con `?from=inbox`. Dall'alto:
1. **Barra** (64): freccia indietro; con `?from=inbox` il contatore **"3 di 12"** al centro (posizione nell'elenco di Da classificare con i suoi filtri / elementi rimasti); a destra il menu **⋮** con le sole azioni possibili (solo il proprietario; senza azioni il menu non c'è): **"Dividi in righe"** (E1.8), **"Cambia la data"** (E1.7; per i manuali senza conferma, [`inserimento.md`](inserimento.md)), **"Non è un giroconto"** per un giroconto automatico o **"Annulla il giroconto"** per uno fatto a mano (E1.11), **"Non è la stessa spesa"** per un movimento importato unito a un manuale, **"Annulla il rimborso"** per chi ha ricevuto un rimborso abbinato (Rimborsi), **"Sposta sui miei Contanti"** per chi ha pagato una spesa senza conto ed **"Elimina"** per un manuale (E1.10, [`inserimento.md`](inserimento.md)). Le voci che non possono partire restano disattivate con la nota: "Annulla prima il collegamento", "Le rate non si dividono", "Serve la connessione".
   - **Giroconto proposto verso PayPal** (solo il proprietario, [`sincronizzazione.md`](sincronizzazione.md) 7.5): sotto la barra un riquadro su `secondaryContainer` con `swap_horiz`, **"Sembra un giroconto verso PayPal"** e il pagamento ("Negozio di prova · 8 marzo · 32,00 €"); tasti di testo **"No, è una spesa"** (`dismiss_transfer_suggestion`, snackbar "Ok, resta una spesa"; non torna più) e **"Trasforma in giroconto"** → conferma con lo stesso titolo, "Il movimento diventa un giroconto verso PayPal, collegato al pagamento. Categoria, tag e ripartizione si tolgono." e tasto "Trasforma in giroconto" → `set_manual_transfer` con il PayPal e il pagamento finanziato; snackbar "Giroconto creato", errori come E5.3. Offline: "Serve la connessione".
2. **Intestazione:** cerchio 56 con l'icona (macrocategoria; da classificare le frecce `south_west`/`north_east` su `surfaceContainerHighest`; giroconto `swap_horiz`; conguaglio `handshake`; rata `calendar_month`); **controparte** (titleLarge, fino a due righe); **importo** (headlineMedium 600, colore secondo il segno): per il proprietario il totale della transazione, per chi è solo coinvolto l'importo della sua riga; sotto **data della spesa** ("ven 6 novembre 2026") · **conto** (solo proprietario) oppure avatar 24 e **"Pagata da Bruno"**.
3. **Etichette** (labelSmall con icona 14): "Da classificare" (`inbox`), "Unita" (`merge`), "Automatico", "Rata 2/3", "Fuori dal bilancio", "730", "Da inviare", "Non salvato", "Non inviato".
4. **Valuta estera** (sola lettura): "12,00 USD · cambio 0,92" sotto l'importo quando la valuta originale non è EUR.
5. **Solo proprietario:** riga apribile **"Descrizione della banca"** (bodySmall), con **"Contabilizzata il 9 nov"** come seconda riga quando la data contabile è diversa.
6. **Righe:** con una riga le voci sotto l'intestazione **"Classificazione"**; con più righe l'intestazione **"2 righe"** e una card per riga (`surfaceContainerLow`, raggio 28) **"Riga 1"**, **"Riga 2"** con l'importo in alto. Chi è solo coinvolto: **"La tua riga"**, o **"Le tue righe"** con card senza numero.
7. **Voci di una riga** (icona, titolo, valore a destra, freccia):
   - **Tipo** → E5;
   - **Categoria** → E2 (per i tipi che la prevedono);
   - **Ripartizione** → E3, con 2 o più membri: valore = risultato ("Mia", "Condivisa con Bruno", "Condivisa · 3 membri", "Per Bruno", "Per te"); sotto, l'**elenco delle quote** (avatar a biscotto 24, nome, "ha pagato" sotto chi paga, "Ex membro" per chi è uscito, importo);
   - **Tag** → foglio dei tag;
   - **Rimborsabile da terzi** (`person_add`) → E4, solo un'uscita di tipo Spesa o Anticipo: valore "No" o il nome della persona, e sotto "80,00 €", "Restano 60,00 € di 80,00 €" o "Rimborsato: 80,00 €"; offline "Serve la connessione", in un'altra valuta "Solo in euro per ora";
   - **Salvadanaio** (iterazione 10; solo Risparmio);
   - **Collegamenti** (giroconto, conguaglio, piano, rimborso): riga con il movimento collegato ("Giroconto · Banca Uno → PayPal"), tocco → il suo dettaglio se visibile. **Pagamento PayPal finanziato** da un addebito della banca: **"Pagato con PayPal · addebitato su Banca Uno il 9 dic"**; se l'addebito copre solo una parte (importo minore del pagamento) **"Pagato con PayPal · 45,00 € dal saldo · 30,00 € da Banca Uno"**; tocco → E1 dell'addebito. **Spesa di riferimento di un conguaglio** (it6-8): sul movimento del conguaglio **"Per la spesa: 5 dic · Negozio di prova · 30,00 €"**, tocco → E1 della spesa; sulla spesa **"Un conguaglio si riferisce a questa spesa"**, senza tocco. **Rimborsi:** sull'anticipo una riga per rimborso, **"Rimborso · 3 dic · 20,00 €"**; sul rimborso **"Per l'anticipo a Marta · 12 nov · Pizzeria di prova"**; tocco → E1 dell'altro movimento. **Rata:** **"Piano in 3 rate · Abbigliamento Esempio"** → E6 (solo il proprietario; chi è solo coinvolto vede "Parte di un piano a rate", senza tocco); sopra le voci la riga informativa **"Questa rata non ha potuto prendere la classificazione del piano. Classificala qui."** se il piano ha la categoria e la rata non ha tipo; sotto, la nota **"Classificata diversamente dal piano"** se ha un'altra categoria o pesi in proporzioni diverse dal piano;
   - interruttori **"Detraibile 730"** (solo Spesa; predefinito dalla categoria) e **"Fuori dal bilancio"** (solo Spesa ed Entrata).
8. **Bottone fisso in basso** solo per un movimento da classificare: **"Classifica"**.

### E1.3 Con uno, due, tre o più membri
- **1:** niente voce Ripartizione né elenco delle quote; niente Conguaglio in E5.
- **2:** "Condivisa con Bruno", "Pagata da Bruno".
- **3 o più:** "Condivisa · 3 membri" e l'elenco delle quote con tutti i nomi.

### E1.4 Classificare
- **Da classificare:** le scelte restano in sospeso finché non si tocca **"Classifica"**, attivo quando almeno una riga senza tipo ha il tipo e, se serve, la categoria; salva quelle righe in **una sola chiamata** di `classify_lines` (atomica per riga), così una riga condivisa non diventa visibile agli altri prima di avere un tipo. Le righe ancora senza tipo restano da fare.
- **Valori iniziali:** tipo secondo il segno; ripartizione Mia; categoria vuota; tag nessuno; 730 dalla categoria; fuori dal bilancio spento.
- **Già classificato:** ogni foglio salva alla sua conferma, ogni interruttore al tocco; nessun bottone in fondo.
- Una riga con un collegamento (giroconto, conguaglio, rimborso) non si riclassifica: le voci sono in sola lettura e la nota dice "Annulla prima il collegamento" (dal menu ⋮, PR 5.5).
- Un **anticipo** non cambia tipo da E5: la nota dice "Per cambiare il tipo: «Rimborsabile da terzi», poi «Non rimborsabile»". Categoria, tag e ripartizione si cambiano dalle loro voci, solo con la rete (`save_advance`, azione diretta della sezione 1); dopo il primo rimborso la ripartizione è in sola lettura e la nota dice "Per cambiare il tipo o la ripartizione annulla prima i rimborsi". Un movimento manuale con un anticipo non si elimina: "Togli prima l'anticipo".

### E1.5 Il prossimo da classificare
- **Aperta da Da classificare:** quando la transazione non ha più righe senza tipo, E1 passa al **prossimo** dell'elenco filtrato (il successivo; dopo l'ultimo, il primo rimasto), con la transizione shared axis orizzontale, il contatore aggiornato e lo snackbar **"Classificato"** con **"Annulla"**. La rotta si **sostituisce**: l'indietro torna sempre all'elenco. Senza altri elementi si torna all'elenco con "Tutto classificato". Un piano a rate come prossimo apre E6.
- **Aperta da altrove** (Tutti, hub, Riepilogo, ricerca): dopo il salvataggio resta su E1.

### E1.6 Chi è solo coinvolto
- Solo le sue righe; niente conto, descrizione della banca, contabilizzazione, menu, collegamenti.
- Tipi permessi: Spesa, Entrata, Anticipo; gli altri disattivati con **"Solo chi ha pagato"**.
- Togliere la propria quota (in E3) chiede la conferma con tasto rosso: **"Non vedrai più questa spesa"** · "Toglierai la tua quota e la spesa sparirà dai tuoi movimenti." · **"Togli la mia quota"**; poi si torna all'elenco.

### E1.7 Cambio di data (PR 5.5)
Solo il proprietario, dal menu ⋮, per i movimenti importati (`source = 'bank'`; i manuali con l'iterazione 7, senza conferma, stessi limiti).
- **Calendario M3** con le date **prima della data di inizio di chi ha pagato** e **dopo oggi** disattivate; sotto **"Prima del 1° gen la casa non tiene traccia dei movimenti."** (con la data di inizio).
- Poi la **conferma con tasto rosso** (E1.10): **"Cambiare la data della spesa?"** · **"La data attuale è il 18 nov. La data cambia il mese in cui conta la spesa e le quote predefinite usate da «Con tutti»."** · **"Cambia data"**. La data della banca sta solo nel grezzo, che l'app non legge: il testo dice la data attuale.
- **Casella spuntata "Usa le quote predefinite del 3 gen (50/50)"** quando almeno una riga classificata come Spesa o Entrata, senza collegamenti, ha pesi nelle stesse proporzioni delle quote predefinite alla data attuale e quelle della nuova data sono diverse (quote predefinite dalla cache; tra parentesi le percentuali della nuova data). Spuntata: dopo l'update della data, un'operazione della coda per ognuna di quelle righe con lo stato attuale e `shares = household_default` (con la riapplicazione). Non è atomico: se l'operazione è rifiutata vale "Non salvato" (sezione 1).
- **Variante bloccata** (tasto disattivato, motivo in `error` al posto della casella) quando un membro con una quota su una riga ha la data di inizio successiva alla nuova data: **"Carla entra nella casa il 17 nov: a questa data non può avere una quota. Togli la sua quota o scegli un'altra data."**
- Update di `transactions.movement_date` con il filtro `version` (azione diretta, sezione 1). Esito **"Data cambiata"**; `movement_before_start_date` o `member_not_eligible` dal server: il messaggio, niente modifica.

### E1.8 Righe (PR 5.5)
Solo il proprietario.
- **"Dividi in righe"** (menu ⋮): foglio senza rotta (nella classe estesa al centro, 640 dp) con titolo "Dividi in righe", sotto controparte e importo; una riga per parte nuova ("Riga 2", "Riga 3"…) con l'importo scritto col tastierino e la "×"; **"+ Aggiungi riga"**; in fondo **"Resta sulla prima riga: 62,40 €"**, o in `error` **"La prima riga non può restare a zero"**; **"Dividi"** attivo con almeno una parte valida. Si divide **sempre la prima riga** (`position` più bassa, che tiene il resto): le righe nuove ereditano tipo, categoria, flag e quote. Una sola chiamata di `split_line` con gli id generati sul dispositivo (un nuovo tentativo usa gli stessi id). Esito **"Diviso in 3 righe"**. Disattivato con la nota se la prima riga ha un collegamento ("Annulla prima il collegamento") o è una rata ("Le rate non si dividono"): `split_line` non copia giroconto, conguaglio né piano.
- **Riga dalla seconda in poi:** tocco sull'importo della card → foglio **"Riga 2"** con l'importo col tastierino, sotto **"La differenza va alla riga 1 (resta 52,40 €)"** (o in `error` "La prima riga non può restare a zero"), il bottone di testo **"Elimina riga"** (senza conferma: l'importo torna alla prima riga; sotto **"L'importo torna alla riga 1"**) e **"Salva"** (`set_line_amount`, `delete_line`). Esiti "Importo salvato", "Riga eliminata". Una riga collegata (o con la prima riga collegata): importo in sola lettura con "Annulla prima il collegamento".
- Una transazione resta in Da classificare finché ha una riga senza tipo.

### E1.9 Conflitti e aggiornamenti
- **Conflitto di `version` al salvataggio:** vince l'ultima (sezione 1), con lo snackbar **"Modificata anche altrove: vale la tua modifica"** e "Annulla".
- **Riga cambiata mentre E1 è aperto** (rilevato a ogni aggiornamento della cache): E1 si aggiorna e mostra per 4 secondi **"Aggiornata altrove"** (bodySmall, `onSurfaceVariant`). Le scelte in sospeso di una riga da classificare restano.
- **Riga non più visibile** o movimento eliminato: **"Non sei più coinvolto in questa spesa"** / **"Movimento eliminato"** e si torna all'elenco.
- **Riapplicazione rifiutata:** la modifica diventa "Non salvato" con il motivo (sezione 1).

### E1.10 Conferma con tasto rosso
Dialogo M3: titolo (headlineSmall), testo (bodyMedium), eventuale casella; "Annulla" come bottone di testo e tasto d'azione in `error`/`onError`; variante bloccata con il motivo in `error` e il tasto disattivato. Per azioni distruttive o difficili da annullare ([`stile.md`](stile.md)).

### E1.11 Annullare un abbinamento (PR 5.5 e iterazione 6)
Dal menu ⋮, con la conferma con tasto rosso; l'abbinamento annullato non si ricrea in automatico.
- **Giroconto** (PR 5.5), da E1 di un movimento con una riga in un giroconto, anche il lato senza la riga dell'altro conto, e dal giroconto aperto dalla voce Collegamenti di un pagamento PayPal: **"Non è un giroconto"** per un giroconto automatico, **"Annulla il giroconto"** per uno fatto a mano. Conferma: titolo uguale alla voce, **"I due movimenti tornano da classificare e non verranno più abbinati in automatico."**, tasto **"Annulla giroconto"**. `cancel_transfer` con la versione del giroconto (azione diretta, sezione 1); esito **"Giroconto annullato"**; E1 resta e si aggiorna (le righe tornano da classificare); `not_found` "il giroconto non c'è più".
- **Conguaglio** (iterazione 6): **"Non è un conguaglio"** (`cancel_settlement` con la versione del conguaglio, per entrambi i membri; la notifica all'altro arriva con le notifiche, iterazione 11). Conferma: titolo uguale alla voce, **"Il movimento torna da classificare, come quello dell'altro membro se è collegato, e il saldo cambia."**, tasto **"Annulla conguaglio"**; esito **"Conguaglio annullato"**; `not_found` "il conguaglio non c'è più". Un conguaglio PayPal in un'altra valuta si classifica come Spesa, Entrata o Giroconto; Conguaglio è disattivato con **"Solo in euro per ora"**.

### E1.12 Stati
- **Caricamento:** intestazione e voci segnaposto.
- **Offline:** chip "Offline"; tipo (Spesa, Entrata, Risparmio, reso), categoria, quote, tag e flag si cambiano (coda, sezione 1); giroconto, nuova categoria o tag, dividere, cambiare la data, collegare, annullare abbinamenti, E4 ed eliminare sono disattivati con **"Serve la connessione"**.
- **Errore senza dati:** "Movimento non disponibile" con "Riprova".

### E1.13 Tablet
- **Compatta e media:** come il telefono (media centrata, 640 dp).
- **Estesa (≥ 840):** E1 nel **pannello destro** del doppio pannello: niente barra né contatore, ⋮ in alto a destra nel pannello, **"Classifica"** fisso in fondo al pannello; dopo la classificazione il pannello passa al prossimo e lo snackbar "Classificato · Annulla" compare accanto a "Classifica", in fondo al pannello. I fogli E2–E5 si aprono al centro, larghi al massimo 640 dp.

## E2 — Categoria (foglio)
- Foglio a tutta altezza senza rotta, maniglia, titolo "Categoria", sotto **la riga che si classifica** ("Alimentari Uno · riga Spesa · 62,40 €"), campo **"Cerca categoria"**.
- **"Recenti"** come chip: le ultime 5 categorie usate da te per quel tipo, dalla cache (ordine, non suggerimento).
- **Macrocategorie** apribili con le sottocategorie e il loro numero; categorie di spesa per Spesa, Anticipo e "Spesa (reso o storno)", di entrata per Entrata.
- **Riga condivisa:** solo categorie condivise. **Riga Mia:** anche le proprie personali. Archiviate escluse.
- In fondo **"+ Nuova categoria"** (solo con la rete): nome, macro (esistente, o nuova solo condivisa), **Condivisa / Personale** (personale solo su una riga Mia). Nome già usato: "Esiste già una categoria con questo nome".
- **Categoria personale su una riga che diventa condivisa** (da E3): "Questa riga ha una categoria personale (Giardinaggio). Una spesa condivisa usa una categoria condivisa." · **"Scegli una categoria condivisa"** / **"Rendi condivisa «Giardinaggio»"** (solo con la rete).
- **Scelta multipla** (filtri di D2, PR 5.4): caselle, macro a metà, sezione "Archiviate", spese ed entrate insieme, "Applica (N)" e "Azzera".

## Tag (foglio)
Foglio senza rotta come E2, a scelta multipla: tag non archiviati (solo condivisi su una riga condivisa), ricerca, **"+ Nuovo tag"** (solo con la rete, condiviso o personale come le categorie), "Fatto".

## E3 — Ripartizione (foglio)
- Foglio senza rotta: titolo e riga (controparte, categoria, importo), scorciatoie **Mia** (solo chi ha pagato) e **Con tutti** (quote predefinite valide alla data della spesa), **risultato**, **elenco di tutti i membri** con avatar, nome, quota e spunta, "Conferma". Per chi è solo coinvolto la scorciatoia Mia non c'è.
- Toccando l'importo di un membro spuntato si scrive la quota **in euro** (tastierino); sotto l'importo la **percentuale**. I pesi non si vedono mai.
- **Membro che si spunta:** il suo peso è la somma dei pesi attuali dei membri già spuntati (non a mano) × il suo peso predefinito alla data della riga ÷ la somma dei pesi predefiniti di quei membri: da Mia, spuntare Bruno dà le stesse quote di "Con tutti". Se il membro nuovo o uno dei già spuntati non ha un peso predefinito a quella data, prende la media dei pesi dei già spuntati.
- La quota scritta resta **fissa**, con **"a mano"** (labelSmall in `primary`), il bordo in `primary` e una **"×"** per tornare automatica; il resto si divide tra gli altri membri spuntati non fissi secondo i loro pesi attuali.
- **La somma delle quote è sempre l'importo della riga** (dal gruppo: il totale della selezione). Una quota scritta vale al massimo l'importo meno le altre quote "a mano" (una cifra che lo supera dà il massimo); se tutti gli altri membri spuntati erano "a mano", tornano automatici e si dividono il resto (con due membri l'altro ha l'importo meno la quota scritta). I membri non fissi che restano a zero perdono la spunta; se resta un solo membro la sua quota è l'intero importo, senza "a mano". Se spuntando o togliendo la spunta le quote "a mano" non possono più dare l'importo, tornano tutte automatiche. Una quota a zero non è ammessa: si toglie la spunta.
- **"Mancano 3,20 €"** / **"Troppo 3,20 €"** in `error` con l'icona (sopra "Tocca un importo per cambiare la quota", Conferma disattivato) restano solo come controllo: con le regole sopra non compaiono.
- Evidenziata la scorciatoia che corrisponde alle quote; altrimenti il risultato dice **"Personalizzata"**.
- **Salvataggio:** Mia → `payer_only`; Con tutti → `household_default`; altrimenti `custom` con pesi = le quote risultanti in centesimi.
- Nessun membro spuntato: **"Scegli almeno un membro"**, Conferma disattivato.
- Membri con la data di inizio successiva alla data della spesa: riga attenuata, spunta disattivata, **"Nella casa dal 17 nov"**. Ex membri solo se hanno già una quota, in sola lettura.
- **Spesa condivisa resa personale** dal proprietario: snackbar **"Resa personale"** con "Annulla".
- Con un membro E3 non si apre. Le notifiche (iterazione 11) avvisano i membri aggiunti, tolti o con la quota cambiata.
- **Dal gruppo** ("Classifica N movimenti", [`movimenti.md`](movimenti.md), D1.8): lo stesso foglio sul **totale della selezione** (sotto il titolo "3 movimenti · −166,39 €"); le quote in euro e "a mano" valgono sul totale e i pesi risultanti sono gli stessi per tutte le righe (`custom`; i centesimi li calcola il server riga per riga). "Con tutti" mostra le quote predefinite della data più recente e salva `household_default`. Un membro non idoneo per almeno una riga selezionata (uscito, o con la data di inizio successiva) è attenuato con "Nella casa dal 3 gen" e la spunta disattivata.

## E4 — Rimborsabile da terzi (iterazione 8)
Solo con la rete, solo un'uscita in euro (altrimenti "Solo in euro per ora"). Salva con `save_advance`.
- **Persona:** dalla propria rubrica, con ricerca, o **"+ Nuova persona"** (nome); sotto il campo "Dalla tua rubrica · cerca o «+ Nuova persona»".
- **Importo atteso:** predefinito l'importo della riga. Se è **minore**, la riga si divide: una riga Anticipo con l'importo atteso, il resto rimane sulla riga di partenza com'era ("Il resto, 40,00 €, resta Spesa", o "resta da classificare"). Chi è solo coinvolto segna solo la riga intera: campo con il lucchetto e "La riga intera: solo chi ha pagato può dividerla". Una rata non si divide: "Le rate non si dividono".
- **Creditori:** i membri coinvolti, secondo le quote della riga, in un solo blocco: "Ti dovrà 40,00 €" · "Condiviso con Bruno" o "Solo a te".
- La riga diventa **Anticipo**; la categoria è facoltativa (la chiede "Trasforma in spesa" se manca).
- **Anticipo già aperto:** si cambiano persona, categoria e tag, e la ripartizione finché non ci sono rimborsi; dopo il primo rimborso le quote sono bloccate, perché i rimborsi le hanno ereditate. L'importo non si cambia: si toglie e si rifà.
- **"Non rimborsabile"** (`clear_advance`), solo senza rimborsi: la riga torna Spesa, o da classificare se non ha categoria.
- Una spesa nata da "Trasforma in spesa" può tornare Anticipo da E4, con la persona di prima già scelta se è ancora in rubrica.
- **Senza la propria quota** ("Per Bruno"): "Dovrà 80,00 € a Bruno". Con rimborsi già arrivati si aggiunge "Rimborsati 20,00 € · restano 60,00 €", e "Non rimborsabile" è disattivato con "Annulla prima i rimborsi".
- L'esito resta nel foglio se il server rifiuta; altrimenti il foglio si chiude con lo snackbar "Anticipo salvato" o "Non è più un anticipo".

## E5 — Tipo di movimento (foglio)

### E5.1 Voci
- **Uscita:** Spesa, Risparmio, Giroconto, Conguaglio, Anticipo.
- **Entrata:** Entrata, Rimborso, Giroconto, Conguaglio, Risparmio, "Spesa (reso o storno)".

Spiegazioni: Spesa "Conta nelle spese, con categoria e ripartizione"; Risparmio "Soldi messi da parte, sempre tuoi" (in entrata "Prelievo da soldi messi da parte"); Giroconto "Verso un altro tuo conto" / "Da un altro tuo conto"; Conguaglio "Pagamento a un membro per pareggiare" / "Da un membro per pareggiare"; Anticipo "Pagato per una persona esterna, che ti rimborserà"; Entrata "Stipendio, vendite, regali ricevuti"; Rimborso "Da una persona esterna, per un anticipo"; "Spesa (reso o storno)" "Abbassa una spesa: reso, storno, rimborso di un negozio".

### E5.2 Disponibilità
- Chi è solo coinvolto: Spesa, Entrata, Anticipo; le altre disattivate con "Solo chi ha pagato".
- Con un membro niente Conguaglio; in un'altra valuta Conguaglio disattivato con "Solo in euro per ora".
- Le voci che arrivano più avanti sono **disattivate** con **"Non ancora disponibile"**.
- Anticipo offline: disattivato con "Serve la connessione"; in un'altra valuta con "Solo in euro per ora". Rimborso resta attivo offline per "Spesa prima dell'inizio".
- Giroconto offline: disattivato con "Serve la connessione".

### E5.3 Cosa chiede ogni tipo
- **Spesa / Entrata:** categoria obbligatoria, ripartizione, tag, 730 (Spesa), fuori dal bilancio, rimborsabile (Spesa, iterazione 8).
- **"Spesa (reso o storno)":** Spesa con importo positivo nella sua categoria di spesa, con le quote che si scelgono: abbassa la spesa.
- **Risparmio:** sempre Mia, niente categoria né tag; salvadanaio facoltativo dall'iterazione 10.
- **Giroconto (a mano), solo con la rete:** **"Verso"** (uscita) o **"Da"** (entrata) uno dei propri conti **delle banche, carte o PayPal**, non archiviati e diversi dal conto della riga; Contanti e conti manuali disattivati con "Non ancora disponibile" fino all'iterazione 7. Poi facoltativi **"Collega il movimento"** (movimenti dell'altro conto nella stessa valuta, importo uguale e segno opposto, entro ±7 giorni, senza giroconto o conguaglio) o, da un'uscita verso PayPal, **"Collega il pagamento finanziato"** (movimenti importati del conto PayPal con lo stesso importo e valuta, entro ±7 giorni, senza giroconto). Il foglio si chiude con **"Crea giroconto"** e salva con `set_manual_transfer`; la riga diventa Giroconto, Mia, senza categoria né tag. Esiti: `account_not_allowed` "Questo conto non può fare giroconti a mano"; `transfer_side_not_valid` "Il movimento scelto non è più collegabile"; `line_linked` come nella sezione 1. Si annulla dal menu ⋮ con "Annulla il giroconto" (E1.11).
- **Conguaglio (a mano, iterazione 6), solo con la rete e con almeno due membri:** **con chi** (membri attivi, sé escluso); il verso viene dal segno (un'uscita è un pagamento all'altro membro, un'entrata un pagamento ricevuto). Poi **"Collega a un conguaglio segnato a mano"** (conguagli non eliminati con quel membro, nello stesso verso, con lo stesso importo e il proprio lato libero, di solito da "Segna come pagato") o **"Crea un conguaglio"** (con la data del movimento). Solo per la riga unica di un movimento proprio su un proprio conto, non una rata, in euro (altrimenti disattivato con "Solo in euro per ora"). Salva con `set_manual_settlement`; la riga diventa Conguaglio, Mia, senza categoria né tag, e il saldo cambia subito. Esiti: `settlement_side_not_valid` "Il conguaglio scelto non è più collegabile"; `currency_not_supported` "Solo in euro per ora"; `kind_not_allowed`, `member_not_eligible` e `line_linked` come nella sezione 1. Si annulla dal menu ⋮ con "Non è un conguaglio" (E1.11); dopo l'annullamento lo stesso movimento si può collegare a mano a un altro conguaglio. Nel foglio: **"Pagato a"** (uscita) o **"Ricevuto da"** (entrata) con i membri; i conguagli collegabili ("4 dic · 47,30 €", "Segnato a mano"), il primo già scelto, e **"Crea un conguaglio"** ("Con la data del movimento"); tasto **"Collega al conguaglio"** o **"Crea conguaglio"**. Disattivato anche con "Solo per un movimento con una sola riga, non una rata" e "Solo per un movimento di un tuo conto".
- **Anticipo:** apre E4 (iterazione 8).
- **Rimborso (iterazione 8):** **"Abbina a un anticipo"**, solo con la rete (`link_refund`), tra gli anticipi aperti di cui si è creditori o che si sono pagati; o **"Spesa prima dell'inizio"** (`classify_lines` con `refund`): Rimborso senza anticipo né categoria, fuori dal bilancio, ripartizione Mia modificabile, anche offline. Il foglio elenca gli anticipi dal più recente ("Marta · Pizzeria di prova", "12 nov · restano 20,00 € di 80,00 €"), nessuno già scelto; sotto "Resta aperto per 5,00 €." o, se la riga è più grande del residuo, "La riga si divide: 20,00 € sono il rimborso, 5,00 € restano da classificare." con la voce facoltativa **"Categoria del resto"** (con una categoria il resto diventa Entrata, Mia; senza, resta com'era, per abbinarlo a un altro anticipo). Tasto **"Abbina"**; esito "Rimborso abbinato".

## Rimborsi (iterazione 8)
- **Un rimborso è di un solo anticipo** e ne eredita le quote, chiunque dei membri lo riceva: i saldi tornano da soli. Un bonifico che copre più anticipi si divide in righe, una per anticipo.
- **Non supera quello che resta:** con un importo più grande l'app propone di dividere la riga, il residuo come Rimborso e l'eccedenza come Entrata con la sua categoria.
- **"Ricevuto in contanti"** (C3, solo con la rete, `save_cash_refund`): un movimento manuale di tipo Rimborso sui Contanti di chi lo registra, mai prima della sua data di inizio. In E1 si elimina e l'anticipo si riapre per quell'importo.
- **"Annulla il rimborso"** (menu ⋮ di E1, solo chi l'ha ricevuto, conferma con tasto rosso, `cancel_refund`): il movimento torna da classificare e l'anticipo si riapre. Testo "Il movimento torna da classificare e l'anticipo si riapre per questo importo.", tasto "Annulla rimborso", esito "Rimborso annullato". Con più righe di rimborso prima si sceglie la riga.
- **Rimborso arrivato a un membro che non vede l'anticipo** (senza quota e senza aver pagato): non si abbina. A mano: lo si segna come Entrata con la quota a chi aspettava i soldi, che poi usa "Trasforma in spesa"; i saldi tornano, nel bilancio restano una spesa e un'entrata che si compensano.

## E6 — Dettaglio del piano a rate
Rotta `/finance/plans/:planId` dentro la scheda Movimenti (nel pannello destro sulla classe estesa); con `?from=inbox` da Da classificare. **Parte minima nella PR 5.5**; annullamento del piano, domanda sulle rate già classificate e rate previste nell'iterazione 9. Solo i piani dei propri conti: gli altri non sono in cache ("Movimento non disponibile").

### E6.1 Struttura
- **Barra:** freccia indietro e, con `?from=inbox`, il contatore "3 di 12"; nessun menu ⋮ nella PR 5.5.
- **Intestazione:** cerchio 56 con `calendar_month` su `surfaceContainerHighest`; esercente (titleLarge); **"Piano in 3 rate · PayPal"** (nome mostrato del conto); il totale in `onSurfaceVariant`; **"Acquisto del 13 ott"**, con ", prima dell'inizio" se l'acquisto precede la data di inizio; la barra **"2/3 pagate"** (rate prima dell'inizio + rate arrivate). Niente "Da pagare" né rate previste (iterazione 9).
- **"Classificazione del piano":** Categoria → E2 (solo categorie di spesa, scelta singola); Ripartizione → E3 sul **totale del piano** (membri attivi alla data del piano, cioè l'acquisto o la data di inizio se è precedente; niente tag; con un membro la voce non c'è), con l'elenco delle quote calcolato con `split_cents` (con "Mia" niente elenco). Valori iniziali di un piano da classificare: categoria vuota, Mia.
- **Rate:** prima le rate **prima dell'inizio** ("Rata 1/3" con l'etichetta "Prima dell'inizio", senza data né importo, non toccabili: non sono movimenti dell'app), poi le rate arrivate dalla cache in ordine di data con il numero (prima dell'inizio + posizione), la data, l'importo e l'etichetta "Da classificare" se la riga non ha tipo; tocco → E1 della rata.

### E6.2 Classificare il piano
- **"Classifica"** fisso in basso (solo per un piano senza categoria): `classify_plan` con la categoria e le quote (`payer_only`, `household_default` o `custom`), azione diretta (sezione 1). Esito **"Piano classificato"**, o **"Piano classificato · 1 rata da classificare a parte"** quando `not_classified` > 0.
- **Piano già classificato:** categoria e ripartizione si cambiano alla conferma del foglio con `classify_plan`; sotto le voci la nota **"Vale per le prossime rate e per quelle ancora da classificare."**. Le rate già classificate non si toccano (la domanda arriva con l'iterazione 9).
- **Da Da classificare** (`?from=inbox`): come E1.5, contatore e passaggio al prossimo con la rotta sostituita; snackbar **"Classificato"** senza "Annulla" (nessuna funzione toglie la classificazione a un piano).
- **Offline:** sola lettura, voci con "Serve la connessione".
