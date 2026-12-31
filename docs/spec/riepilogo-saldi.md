# Riepilogo e Saldi

Specifica delle schermate **C1 Riepilogo**, **C2 Saldi**, **C3 Dettaglio persona**, **C4 Salvadanai** e dei fogli **C5 Pagamento** e **C6 Saldo iniziale tra i membri** della sezione Finanze. Rotte in [`navigazione.md`](navigazione.md); tabelle e funzioni in [`schema.md`](schema.md), sezione 10; stile e componenti in [`stile.md`](stile.md). Esempi inventati: membri Anna, Bruno e Carla in "Casa di prova", persone esterne, importi e date di fantasia.

**Quando arriva cosa.** Iterazione 6: C1 (senza la card dei salvadanai), C2, C3 per i membri, C5, C6, conguagli e saldo iniziale, Conguaglio in E5 e "Non è un conguaglio" ([`dettaglio.md`](dettaglio.md), E5.3 ed E1.11), PayPal.Me ed email PayPal in I13. Iterazione 8 (PR 8.3): anticipi e persone esterne in C2 e C3, promemoria, rimborsi, avviso in C1. Iterazione 9: avviso degli addebiti verso PayPal classificati come spese. Iterazione 10 (PR 10.4): C4, C4.1, C4.2 e card dei salvadanai. Iterazione 11: notifiche (saldo iniziale, conguagli, "Non è un conguaglio").

## 0. Regole comuni

- **Saldi netti** solo da `member_balances()` (anche gli ex membri; somma zero). **Piano dei pagamenti** calcolato nell'app dai saldi netti: chi deve di più paga chi deve ricevere di più, finché tutti sono in pari; al massimo N−1 pagamenti, visibile a tutti i membri.
- **Credito** in `AppColors.credito`, **debito** in `AppColors.debito`, sempre con il segno (+/−) e un testo; zero in `onSurface`. Nella card in evidenza (C1.4) tutto in bianco.
- **Testi del saldo uguali all'hub** ([`hub.md`](hub.md)): "Il tuo saldo", **"Devi"**, **"Ti devono"**, **"In pari"**; con il debito e più di un pagamento "Per saldare: N pagamenti" (nell'hub "Devi · N pagamenti"); con il credito e più di un pagamento "Da ricevere: N pagamenti".
- **Importi:** cifre tabellari, segno meno tipografico, formato italiano (1.234,56 €), in centesimi interi.
- **Tablet:** tutte le schermate C e i fogli nel layout del telefono, centrati, larghezza massima 640 dp.
- **Testo di sistema** fino al 200%, con scorrimento.
- **Rete:** le azioni che scrivono (C5, C6, "Ricevuto") solo online; offline disattivate con "Serve la connessione".

## C1 — Riepilogo

Prima scheda di Finanze: cosa c'è da fare, quanto devi o ti devono, quanto hai speso questo mese, i tuoi conti.

### C1.1 Ordine delle card
1. **Avvisi** oppure **"Tutto a posto"**;
2. **"Per iniziare"** (finché ha voci);
3. **Conguaglio** (solo con almeno due membri);
4. **Spese del mese**;
5. **I tuoi conti**;
6. **Salvadanai** (C1.7).

### C1.2 Avvisi e "Tutto a posto"
- **Avvisi**, componente Avviso, in ordine di gravità: sincronizzazione non riuscita, consenso scaduto, consenso in scadenza (entro 7 giorni), da classificare, anticipi in sospeso da più di **30 giorni** dalla data della spesa, in cui si è creditori (ultimo, informativo: "1 anticipo in sospeso da più di 30 giorni", "Finanze · Saldi", "Apri" → C2); poi, uguale, le spese da restituire a una persona esterna ([`debiti.md`](debiti.md)). Raggruppati per tipo come nell'hub ("2 banche"). L'avviso del blocco schermo resta solo nell'hub.
- **Addebiti verso PayPal già classificati** ([`sincronizzazione.md`](sincronizzazione.md), 7.5): dopo "da classificare", avviso informativo **"1 addebito verso PayPal classificato come spesa"** / "N addebiti verso PayPal classificati come spese", sottotitolo **"Con PayPal collegato conterebbero due volte"**, "Apri" → foglio **"Trasforma in giroconti"** (senza rotta). Il numero conta solo gli addebiti di cui c'è il pagamento PayPal: senza nessuno, o senza risposta del server, nessun avviso.
  - **Foglio:** "Questi addebiti sono classificati come spese, ma ora arrivano anche i pagamenti PayPal che finanziano. Trasformandoli in giroconti, categoria, quote e tag passano al pagamento PayPal, così non contano due volte."; l'elenco, dal più recente, con casella, esercente del pagamento (o "PayPal"), "Addebito 11 marzo · pagamento 8 marzo" (o **"Pagamento PayPal non trovato"**), importo e freccia → E1. **Spuntati all'inizio solo quelli con il pagamento**; gli altri si possono aggiungere.
  - **"Trasforma 3 addebiti"** (fisso in basso; offline "Serve la connessione") → dialogo normale: "Categoria, quote e tag passano ai pagamenti ancora da classificare. Ogni giroconto si annulla dal suo dettaglio." e, con addebiti senza pagamento, "Per 1 addebito non c'è il pagamento PayPal: la sua spesa esce dal bilancio." → `convert_paypal_charges`; snackbar **"3 addebiti trasformati in giroconti"**, con " · 1 non riuscito" se qualcuno è stato rifiutato.
  - Un addebito con il pagamento che è davvero una spesa si toglie dall'avviso con "No, è una spesa" in E1.
- **Numero "da classificare"** = badge di Movimenti ([`movimenti.md`](movimenti.md)), lo stesso dell'hub; oltre 99 "99+".
- **"Tutto a posto":** senza avvisi, una riga compatta con l'icona di spunta (`primary`), "Tutto a posto" e sotto "Aggiornato alle 13:10" (ultima sincronizzazione riuscita dei propri conti).
- **Trascina per aggiornare:** sincronizzazione manuale dei propri conti ([`conti.md`](conti.md)).

### C1.3 Card "Per iniziare"
- Card normale (`surfaceContainerLow`, raggio 28), titolo **"Per iniziare"**, fino a tre righe (icona tonda, titolo, sottotitolo, freccia):
  - **"Collega la tua banca"** · "Importa i movimenti in automatico" → H4;
  - **"Contanti nel portafoglio"** · secondo la propria data di inizio: "Quanti contanti hai adesso?", "Quanti contanti avevi il 1° marzo?" (data passata) o "Quanti contanti avrai il 1° marzo?" (data futura) → campo dell'importo, salva il saldo iniziale del conto Contanti;
  - **"Saldo iniziale tra i membri"** (solo con almeno due membri) · "Quanto vi dovevate al 1° marzo?" → C6.
- Le prime due voci hanno una **"×"** che le nasconde **solo per sé**, nelle preferenze dell'account (chiave `finance.onboarding_dismissed`). Una voce fatta sparisce da sola (banca collegata, saldo iniziale dei Contanti indicato).
- **Il saldo iniziale tra i membri non si salta:** sparisce per tutti quando esistono le righe di `initial_balances` (cifra inserita o "Nessun saldo da riportare").
- La card sparisce quando non le resta nessuna voce.

### C1.4 Card del conguaglio
Solo con almeno due membri. **Card in evidenza** ([`stile.md`](stile.md)), con la stessa banda di Analisi, uguale in C1 e C2: importi e testi bianchi o `suPrimarioTenue`, perché `credito` e `debito` lì non si leggono; il segno e "Devi" o "Ti devono" dicono la direzione. Righe con il componente **riga di pagamento** (avatar 40, nome, testo, importo, azione a destra).
- **Debito:** "Il tuo saldo" · **"−47,30 €"** · "Devi"; sotto "Per saldare: 1 pagamento" / "N pagamenti"; una riga per ogni pagamento proposto in cui paghi tu: "Devi 47,30 €" con il tasto **"PayPal"** se chi riceve ha un PayPal.Me, altrimenti **"Segna come pagato"**; tocco sulla riga → C5. Link **"Saldi"** → C2.
- **Credito:** **"+32,00 €"** · "Ti devono"; con più pagamenti "Da ricevere: N pagamenti"; una riga per ogni pagamento proposto verso di te: "Bruno ti deve 12,00 €", con il tasto di testo **"Ricevuto"** → C5 in modalità ricevuto.
- **Zero:** card compatta, **"0,00 €"** · "In pari" · "Nessun pagamento da fare." e il link Saldi.
- **Con 3 o più membri:** solo i pagamenti che ti riguardano; il piano completo è in C2.
- **Prima della data di inizio:** la card compare se c'è un saldo iniziale diverso da zero.

### C1.5 Spese del mese
- **"Le tue spese di marzo"** con l'importo (headlineMedium): **tua quota delle righe condivise** (chiunque abbia pagato) **+ tue spese personali**. Contano le righe di tipo Spesa, non escluse dal bilancio, del mese corrente, dalla tua data di inizio. Restano fuori le righe in cui non hai quota, le entrate, i giroconti, i conguagli e gli anticipi in sospeso. **È lo stesso numero della card grande dell'hub.**
- Sotto: **"Condivise (tua quota) 81,20 € · Personali 42,25 €"**. Personali = righe in cui sei l'unico con una quota; Condivise = righe con una tua quota e almeno un altro membro coinvolto, comprese quelle pagate da altri. Ogni parte si tocca → Movimenti, Tutti, con i filtri del mese corrente, Tipo = Spesa, Ripartizione = Condivise o Personali, fuori dal bilancio esclusi ([`movimenti.md`](movimenti.md), D2.2): la riga di totale "Tua quota" mostra lo stesso numero.
- **Ultima voce, "Entrate personali +2.150,00 €"** (in `credito`): le proprie entrate del mese corrente, lo stesso numero di Analisi ([`analisi.md`](analisi.md), G1.6), la propria quota se un'entrata è divisa. **Non entra nel totale delle spese.** Zero: "0,00 €" senza segno. Tocco → Movimenti, Tutti, con il mese corrente, Tipo = Entrata e solo le entrate in cui si ha una quota ([`movimenti.md`](movimenti.md), D2.2). Con dati salvati da una versione che non la leggeva la voce non c'è.
- **Con un membro:** il totale e le entrate, senza la divisione delle spese.
- Grafici e confronti con i mesi precedenti: nell'hub e in Analisi.

### C1.6 I tuoi conti
- **"I tuoi conti"** · totale dei propri conti (senza quelli esclusi dal totale) · "Aggiornato alle 13:10"; se un conto non è aggiornato, "1 conto non aggiornato" in `AppColors.avviso` con l'icona ([`conti.md`](conti.md)). Senza conti: "—" e sotto "Nessun conto collegato". Tocco → H1.

- **Anticipi:** senza la card del conguaglio (un solo membro, o prima della data di inizio) e con almeno un anticipo aperto, sotto i conti la riga **"Anticipi"** · "Marta ti deve 30,00 €" (con più anticipi "Ti devono 45,00 €") → C2. Con almeno una spesa da restituire la riga si chiama **"Persone esterne"** e aggiunge "Devi 40,00 € a Marta".

### C1.7 Card dei salvadanai
- Fino a 3 salvadanai (propri e condivisi in cui si è membri, non archiviati), i più recenti per attività: nome, barra verso l'obiettivo, "X di Y €"; senza obiettivo "X € accantonati". "Vedi tutti" → C4. Vuota: "Metti da parte per un obiettivo" e tasto tonale "Crea un salvadanaio" (con soli archiviati anche "Vedi tutti"). Tocco su un salvadanaio → C4.1. Se non si sono mai potuti leggere la card non c'è.

### C1.8 Stati e casi
- **Caricamento:** card con segnaposto; **offline:** ultimi dati salvati e chip "Offline"; **errore senza dati:** valori "—".
- **Prima della data di inizio della casa:** riga informativa in cima "La casa parte il 1° marzo"; "Per iniziare" resta attiva; spese del mese "—".
- **Un membro:** niente card del conguaglio né voce del saldo iniziale.
- Nessun avviso "prossima rata": le rate stanno in Analisi.

## C2 — Saldi

Situazione completa del conguaglio tra i membri (e, dall'iterazione 8, degli anticipi verso persone esterne); saldare e correggere il saldo iniziale.

### C2.1 Contenuti, dall'alto
1. **Il tuo saldo:** la stessa card di C1.4.
2. **Membri:** una **barra dei Saldi** per membro (te compreso), divisa al centro, `credito`/`debito` su `surfaceContainerHighest`, con nome, importo con segno e testo: per te "ti devono", "devi", "in pari"; per un altro membro "deve ricevere", "deve", "in pari". Gli **ex membri** solo con saldo diverso da zero, come "Ex membro". Tocco → C3 del membro.
3. **Piano dei pagamenti** (solo con 3 o più membri): tutti i pagamenti proposti; i tuoi con l'azione (PayPal, Segna come pagato, Ricevuto), quelli tra altri membri solo come testo ("Bruno → Carla 15,00 €"). Sotto, in bodySmall: "Il piano compensa i debiti: puoi dover pagare un membro con cui non hai diviso spese."
4. **Conguagli recenti:** i tuoi ultimi 5 (data, con chi, importo, etichetta "Segnato a mano" o "Collegato al movimento"); tocco → C5 in modifica; "Tutti" → C3 del membro.
5. **Saldo iniziale al 1° marzo:** riga con il tuo importo (o "Nessun saldo da riportare") → C6 per correggere. Solo con almeno due membri e dopo l'inserimento.
6. **Persone esterne** (iterazione 8): una riga per anticipo aperto in cui sei creditore: nome, "Ti deve 20,00 € di 40,00 €", sottotitolo "Condiviso con Bruno · da 23 giorni" o "Solo a te · da 23 giorni". Tocco → C3. L'importo è la **propria parte** (quota dell'anticipo meno la propria quota dei rimborsi); senza rimborsi solo "Ti deve 40,00 €". Chi non ha una quota non è creditore e non vede la riga. Il nome è quello della propria rubrica o, se l'anticipo l'ha segnato un altro membro, quello copiato. Sotto, una riga per ogni spesa da restituire: "Devi 15,00 € di 40,00 €", "Pizzeria di prova · da 23 giorni" ([`debiti.md`](debiti.md)).

### C2.2 Stati e casi
- **Tutti in pari:** card in stato zero, barre a zero. **Nessuna persona esterna:** sezione assente.
- **Un membro:** solo la sezione Persone esterne; Saldi si raggiunge solo con anticipi aperti o spese da restituire; quando non ce ne sono più "Nessun anticipo aperto.".
- **Offline:** dati salvati, azioni di pagamento disattivate con "Serve la connessione".

## C3 — Dettaglio persona

- **Membro della casa:** avatar, nome, **suo saldo netto** (visibile a tutti; "deve ricevere", "deve", "in pari"), nota "Il saldo netto di ogni membro è visibile a tutti i membri."; **storico dei conguagli tra voi due** (solo quelli in cui siete pagatore e ricevente), ognuno con data, verso, importo, la spesa di riferimento se c'è ("per Negozio di prova") ed etichetta; tocco → C5 in modifica. Nessun saldo "tra voi due": esiste solo il saldo netto. Vuoto: "Nessun conguaglio con Bruno."
- **Persona esterna** (iterazione 8): anticipi aperti e chiusi; "Segna come rimborsato" (anche parziale: "Resta aperto per 5,00 €."), con "Abbina un movimento arrivato" (`link_refund`) o "Ricevuto in contanti" (`save_cash_refund`); "Trasforma in spesa" (`write_off_advance`, conferma con tasto rosso, chiede la categoria se manca; dopo un rimborso parziale la riga si divide e può farlo solo chi ha pagato); tutte solo con la rete; "Invia promemoria" con il foglio di condivisione ("Ciao Marta, ti ricordo i 20,00 € per Negozio di prova del 12 mar. Grazie!"). Vuoto: "Nessun anticipo con Marta."
  - **Spese pagate da lei** ([`debiti.md`](debiti.md)): "Da restituire" con "Segna come restituito" e "Non devo più restituirli", "Pareggia" con voci nei due versi, "Pareggi" con l'annullamento.
  - **Intestazione:** cerchio con l'iniziale, nome, "Ti deve 20,00 €" (somma delle proprie parti) e "Devi 40,00 €". Dati dalla cache delle finanze, anche offline.
  - **Aperti:** una card per anticipo con titolo, propria parte che resta, "12 nov · tua parte 40,00 € · rimborsati 20,00 €", "Condiviso con Bruno" o "Solo a te"; il promemoria usa la propria parte e funziona anche offline. **Chiusi:** "3 nov · solo a te · rimborsato il 6 nov" o "… · trasformato in spesa". Tocco sul testo → E1 del movimento, dove si annulla.
  - **Foglio "Segna come rimborsato":** importo (predefinito e massimo il residuo dell'**intero** anticipo; se è condiviso la nota "Tutto il residuo, non solo la tua parte: il rimborso si divide con Bruno come la spesa."), poi le proprie entrate da abbinare: in euro, da classificare o Entrata, dalla data della spesa in poi, le più recenti prima, cinque alla volta con "Mostra altri". Scegliendone una l'importo diventa il minore tra l'entrata e il residuo; se l'entrata è più grande la riga si divide e il resto resta com'era. "Ricevuto in contanti" chiede la data (oggi; dalla propria data di inizio). Tasto "Conferma", esito "Rimborso segnato".
  - **"Trasforma in spesa":** conferma "Trasformare in spesa?", tasto "Trasforma", esito "Trasformato in spesa". Dopo un rimborso è disattivato, con il motivo, per chi non ha pagato e per le rate. Si annulla da E4 del movimento.

## C4 — Salvadanai

Regole in [`categorie.md`](categorie.md), sezione 11; tabelle e funzioni in [`schema.md`](schema.md), sezione 11. Rotte: C4 `/finance/summary/savings`, dettaglio C4.1 `/finance/summary/savings/:piggyBankId`, creazione C4.2 `/finance/summary/savings/new`.

**Lettura e modifiche.** I numeri si leggono all'apertura di C1, C4, C4.1 e G1 e dopo ogni modifica, con `my_piggy_banks`; senza rete restano gli ultimi letti, con il chip "Offline", e i tasti sono disattivati. Ogni modifica chiede la rete: non passa dalla coda. I totali sono la somma delle voci, mai un saldo di conto. Importi senza centesimi quando sono zero ("1.200 di 3.000 €").

### C4 Elenco
- Una card per salvadanaio attivo, prima quello con l'attività più recente: nome, avatar sovrapposti dei membri se è condiviso ("Condiviso con Bruno" per TalkBack), barra verso l'obiettivo, **"1.200 di 3.000 €"**; senza obiettivo niente barra e **"850 € accantonati"**. Tocco → C4.1.
- In fondo **"Archiviati (1)"**, chiuso. Pulsante **"Nuovo salvadanaio"** → C4.2.
- **Vuoto:** "Nessun salvadanaio" · "Accantona una parte dei tuoi soldi per un obiettivo: resta sul tuo conto, l'app tiene il conto.", tasto **"Crea un salvadanaio"**.

### C4.1 Dettaglio
- **Card in alto:** totale, "di 3.000 €" (o "accantonati"), barra, grafico a gradini ([`grafici.md`](grafici.md)); **"Accantona"** e **"Preleva"** affiancati (uno sopra l'altro con il testo molto grande), sotto **"Collega un movimento"**.
- **"Quanto ha messo ciascuno"**, quando ha messo soldi più di un membro: nome, importo, barra sul totale. Chi è uscito dal salvadanaio resta con quello che ha messo.
- **"Storico"**, dal più recente: chi, "18 nov · accantonato · Banca Uno" (**accantonato**, **versato** con un movimento, **prelevato**), importo con il segno. Il conto si vede solo sulle proprie voci. Tocco su una propria voce: accantonata → foglio per modificarla o eliminarla; da un movimento → E1.
- **Menu ⋮:** **"Modifica"** (nome, obiettivo, membri) e **"Archivia"** o **"Ripristina"**. Ogni membro può farlo.
- **Archiviato:** "Archiviato" e "Ripristina" al posto dei tasti; le voci non si modificano.
- Un salvadanaio che non c'è più, o di cui non si fa più parte: "Salvadanaio non disponibile".

### C4.2 Nuovo salvadanaio
- **Nome** (fino a 40 caratteri), **"Obiettivo (facoltativo)"**, **Membri** con almeno due membri nella casa: "Tu" sempre incluso con il lucchetto, gli altri da scegliere; sotto "I membri vedono quanto ha messo ciascuno, mai i saldi dei conti.". Tasto **"Crea"**, poi C4.1.
- **"Modifica"** è lo stesso modulo in un foglio; togliendo un membro la nota diventa "Chi togli non lo vede più. Quello che ha messo resta nel totale.". L'ultimo membro non si toglie: si archivia.

### Fogli
- **"Accantona"** e **"Preleva":** importo; **conto** tra i propri (proposto l'ultimo usato in quel salvadanaio, altrimenti il primo di una banca); **data**, mai futura (oggi). Nota "Restano sul tuo conto: il saldo mostrato non cambia.". Si preleva al massimo quello che si è messo: "Hai messo 700,00 €: non puoi togliere di più.". In modifica "Salva" ed "Elimina", con la conferma con tasto rosso.
- **"Collega un movimento":** i propri movimenti di tipo Risparmio in euro non ancora in un salvadanaio, i più recenti prima, dieci alla volta con "Mostra altri"; l'importo ha il segno che avrà nel salvadanaio (un'uscita entra, un'entrata esce). Un tocco collega. Senza movimenti: "Nessun movimento da collegare: classifica un movimento come Risparmio e lo trovi qui."
- Da E1 si collega e si scollega con la voce "Salvadanaio" ([`dettaglio.md`](dettaglio.md), E1.2).

## C5 — Pagamento (foglio)

Rotta `/finance/summary/pay/:memberId`; foglio dal basso sopra la schermata da cui si apre.
- **Apertura:** tocco su una riga di pagamento (C1, C2), su "Ricevuto", su un conguaglio dello storico (modifica).
- **Pagare:** avatar e nome di chi riceve; **importo** proposto, modificabile toccandolo (la tastiera non si apre da sola; sotto "Proposto 47,30 €: puoi pagare meno (pagamento parziale)."); **data** (oggi); tasti **"Paga con PayPal.Me"** (principale; apre il link PayPal.Me di chi riceve con l'importo) e **"Segna come pagato"** (tonale).
- **Senza PayPal.Me:** sottotitolo "Nessun PayPal.Me" e **"Segna come pagato"** come tasto principale.
- **Spesa di riferimento** (facoltativa, it6-8): voce sotto la data, "Nessuna" o "5 dic · Negozio di prova · 30,00 €"; foglio con "Nessuna" e le spese divise tra i due membri (pagate da uno, con una quota dell'altro), le più recenti prima, con la nota "Facoltativa: ricorda a quale spesa si riferisce il pagamento. Il saldo non cambia."; senza spese "Nessuna spesa divisa tra voi due.". Si cambia anche con un lato collegato (in modifica "Salva" resta); `expense_not_valid` "La spesa scelta non è più valida".
- **Proposta della spesa** (it6-9): finché il conguaglio non ha una spesa di riferimento, sotto la voce compare la proposta, calcolata nell'app dalla cache (solo un suggerimento: la conferma è del membro, il controllo resta `expense_not_valid`). Candidate: le spese pagate dal **ricevente** con la **quota del pagatore uguale all'importo** del pagamento (non il prezzo della spesa), con data da 60 giorni prima fino alla data del pagamento, non già di un altro conguaglio; le più recenti prima. Una candidata: "Per la spesa 5 dic · Negozio di prova · 30,00 €?" con **Collega**; più candidate: "2 spese con questo importo" con **Scegli**, che apre il foglio della spesa; nessuna: niente. In un pagamento nuovo la scelta si salva con il pagamento; in modifica **Collega** (o la scelta da **Scegli**) salva subito, come "Salva". Nel foglio della spesa le candidate stanno in cima con la nota **"Stesso importo"**; la scelta a mano resta libera tra tutte le spese divise tra i due. Si annulla scegliendo "Nessuna"; ignorata, la proposta resta (nessun rifiuto salvato).
- **Ritorno da PayPal:** il foglio si riapre con **"Hai completato il pagamento?"** · **"Sì, segna come pagato"** / **"Non ancora"**. Nessuna creazione automatica.
- **Ricevuto:** titolo "Pagamento da Bruno", stesso importo e data, tasto **"Segna come ricevuto"** (conguaglio con chi paga = l'altro membro, chi riceve = tu: per contanti e bonifici).
- **Dopo il salvataggio:** conguaglio `manual` creato da chi segna; il saldo cambia subito. Nello storico l'etichetta è **"Segnato a mano"** finché non si collega un lato (dal server per PayPal, o da E5 con `set_manual_settlement`), poi **"Collegato al movimento"**. Nessuno stato "in attesa della banca".
- **Modifica** (solo i due membri coinvolti): importo e data; con un lato collegato importo e data mostrano il lucchetto e non si modificano (`settlement_linked`), con la nota "Importo e data non si modificano: il pagamento è collegato al movimento della banca."; **"Elimina"** con la conferma con tasto rosso, con `cancel_settlement` (i lati collegati tornano da classificare).
- **Conflitto di versione:** "Modificato da un altro membro" con i valori nuovi.
- **Link PayPal.Me:** `https://paypal.me/BrunoProva/47.30EUR` (importo con il punto decimale e la valuta subito dopo, come dice l'aiuto di PayPal.Me). Il ritorno si riconosce quando l'app torna in primo piano con il foglio aperto.
- **"Segna come pagato"** inserisce il conguaglio con un id generato sul dispositivo: un nuovo tentativo con lo stesso id non ne crea un secondo.
- **"Elimina":** conferma "Eliminare il pagamento?" · "Il saldo torna come prima. I movimenti collegati tornano da classificare." · tasto rosso "Elimina".
- **Esiti** (snackbar): "Segnato come pagato", "Segnato come ricevuto", "Pagamento salvato", "Pagamento eliminato"; `member_not_eligible` "Un membro non può avere un pagamento in questa data"; la data si sceglie dal giorno in cui partono entrambi i membri fino a oggi.

## C6 — Saldo iniziale tra i membri (foglio)

Rotta `/finance/summary/initial-balance`.
- **Apertura:** dalla voce di "Per iniziare" o dalla riga di C2 (correzione).
- **Testo:** "Quanto vi dovevate al 1° marzo, la data di inizio della casa? Per esempio il saldo di Tricount."
- **Con 2 membri:** scelta a segmenti **"Bruno doveva a me"** / **"Io dovevo a Bruno"** e l'importo; sotto l'effetto: "Il tuo saldo iniziale: −15,20 € · quello di Bruno: +15,20 €".
- **Con 3 o più:** un campo per ogni **membro idoneo** (data di inizio = quella della casa; gli altri non compaiono), con un piccolo segmented button "credito" / "debito" per riga; in fondo **"Somma: 0,00 €"** e "Deve fare 0,00 € per salvare. Compaiono solo i membri con la data di inizio della casa."; **"Salva"** disattivato finché la somma non è zero.
- In basso il tasto di testo **"Nessun saldo da riportare"** (tutti gli importi a zero).
- **Salvataggio:** `set_initial_balances`; conflitto di versione → "Modificato da un altro membro" con i valori nuovi. La funzione non riceve versioni: prima di salvare l'app rilegge le righe e, se una versione è cambiata dall'apertura del foglio, mostra i valori nuovi e non salva. Esito "Saldo iniziale salvato".
- **Con 3 o più** l'importo di ogni riga si scrive col foglio dell'importo, il segno con "credito" / "debito".
- **Notifiche agli altri membri** (iterazione 11): "Anna ha inserito il saldo iniziale: il tuo è −15,20 €."; "Anna ha indicato che non c'è nessun saldo da riportare."; "Bruno ha corretto il saldo iniziale: il tuo ora è …". Fino ad allora gli altri vedono il cambio nei saldi.

## Criteri di accettazione (iterazione 6)

- Con Anna e Bruno: Anna paga una spesa condivisa a metà di 30,00 €; C1 di Bruno mostra "Devi 15,00 €", quello di Anna "Bruno ti deve 15,00 €"; dopo "Segna come pagato" di Bruno entrambi sono "In pari".
- Con Anna, Bruno e Carla: il piano ha al massimo due pagamenti e la somma dei saldi netti è zero; Carla vede in C2 il pagamento tra Anna e Bruno solo come testo.
- Il saldo iniziale con 2 membri si salva e si corregge; con 3 membri "Salva" resta disattivato finché la somma non è zero; "Nessun saldo da riportare" toglie la voce di "Per iniziare" a tutti.
- Un conguaglio segnato a mano si collega a un movimento da E5 e diventa "Collegato al movimento" con importo e data bloccati; "Non è un conguaglio" lo elimina e il movimento torna da classificare.
- Offline: nessuna azione di scrittura; dati salvati con il chip "Offline".
