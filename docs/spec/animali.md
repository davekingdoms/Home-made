# Animali di casa

Il modulo degli animali della casa, nella sua parte di base (dalla PR 12.4a): l'elenco degli animali in Impostazioni › Casa e membri. La sezione nell'hub c'è solo con la funzione in sviluppo accesa (sezione 4); il cane cammina nella casa dell'hub (dalla PR 12.4b, sezione 3). Il modulo è **in lavorazione**: davanti alla cuccia c'è il nastro del cantiere, tolto solo dalla funzione accesa (`hub.md`, sezione 9). Esempi inventati.

## 1. Regole

- **Gli animali sono della casa:** ogni membro attivo li vede, li aggiunge, li modifica e li elimina. Nessuna notifica agli altri membri.
- **Specie:** Cane, Gatto, Altro.
- **Razza, solo per i cani:** ogni razza ha **un disegno suo e solo i suoi colori**, fedeli alla razza; mai un cane generico ricolorato. Per ora c'è solo il **Labrador**; un cane di un'altra razza è "Altra razza". Gatti e "Altro" non hanno razza per ora.
- **Mantello:** solo con una razza disegnata, tra i colori di quella razza. Labrador: **Miele**, **Nero**, **Marrone** (giallo, nero e fegato dello standard FCI n. 122).
- **Peluche:** solo con una razza disegnata, il cane della casa dell'hub può avere un peluche bianco in bocca (`with_toy`). Come il mantello vale per tutta la casa; all'inizio non c'è.
- **Un solo cane per casa**, tra quelli non eliminati. Gatti e "Altro" senza limite.
- **Nella casa dell'hub** si disegna il cane con una razza disegnata, nel suo mantello, quando c'è la sua immagine (sezione 3): oggi il Labrador, nei suoi tre mantelli. "Altra razza", gatti e "Altro" restano nell'elenco e non si disegnano.
- **Eliminazione logica:** l'animale eliminato sparisce dall'elenco e dalla casa ma resta nel database (`deleted_at`); con il cane eliminato se ne può aggiungere un altro.
- Le regole stanno nel database (vincoli e RLS di `pets`, `schema.md`, sezione 3): l'app le mostra, non le decide.

## 2. Animali di casa (I4.1)

Riga **"Animali di casa"** nella card della casa di I4 (icona `pets`), sotto "Data di inizio": sottotitolo "Nessuno", "1 animale" o "N animali". Apre I4.1 (`/settings/household/pets`), sopra I4, con l'indietro.

- Si legge dal server a ogni apertura (anche I4, per il conteggio); intanto resta l'ultima lettura. Con l'ultima lettura fallita per la rete le righe non si aprono e "Aggiungi un animale" è spento con "Serve la connessione". Senza nessuna lettura: "Serve la connessione" (o "Non è stato possibile leggere gli animali.") con "Riprova". Ogni modifica serve la connessione.
- **Elenco:** una riga per animale, in ordine di inserimento: il nome e, sotto, "Cane · Labrador · Miele", "Cane · Altra razza", "Gatto" o "Altro"; icona `pets`. Il tocco apre il foglio dell'animale.
- Senza animali: "Nessun animale in casa.".
- Ultima riga **"Aggiungi un animale"** (icona `add`, colore primario): apre il foglio vuoto.
- Nota: "Gli animali li vedono e li modificano tutti i membri della casa. Per ora nella casa dell'hub cammina solo il Labrador."

### Foglio dell'animale

Foglio dal basso, titolo "Nuovo animale" o il nome dell'animale.

- **Nome:** campo obbligatorio, da 1 a 40 caratteri, spazi ai lati tolti; vuoto "Scrivi un nome.".
- **Specie:** pulsanti segmentati Cane · Gatto · Altro, predefinito Cane. Con un altro cane già in casa "Cane" è disattivato, il predefinito è Gatto e sotto c'è "C'è già un cane in casa.".
- **Razza** (solo con Cane): Labrador · Altra razza. Predefinita Labrador. Con "Altra razza" sotto: "Per ora si disegna solo il Labrador: questo cane resta nell'elenco.".
- **Mantello** (solo con Labrador): chip Miele · Nero · Marrone, uno sempre scelto; predefinito Miele.
- **"Con il peluche"** (solo con Labrador, sotto il mantello): interruttore, all'inizio spento, con sotto "Nella casa dell'hub cammina con un peluche in bocca.". Con "Altra razza", Gatto e Altro si salva spento.
- **"Salva"** (tasto pieno): il foglio si chiude, I4.1 si rilegge e dice "Animale salvato". Se non riesce il foglio resta aperto, con il messaggio in rosso sopra "Salva": senza rete "Serve la connessione"; un secondo cane rifiutato dal database "C'è già un cane in casa."; altro errore "Animale non salvato. Riprova.".
- **"Elimina"** (solo per un animale già salvato, tasto di testo nel colore d'errore): conferma con il tasto rosso, "Eliminare Fido?", testo "Sparisce dall'elenco e dalla casa dell'hub.", "Annulla" ed "Elimina". Poi il foglio si chiude e I4.1 dice "Animale eliminato"; se non riesce resta aperto con "Serve la connessione" o "Animale non eliminato. Riprova.".

## 3. Il cane nella casa dell'hub

- **Quale:** il cane della casa con una camminata, dall'ultima lettura degli animali; si rileggono quando l'hub torna in vista. Oggi la camminata c'è per il **Labrador**, Miele, Nero e Marrone, da solo o con il peluche.
- **Quando:** di notte dorme nello studio, con qualsiasi meteo e sempre senza peluche; con "Cielo e meteo" spento la casa è sempre di notte, quindi dorme sempre. All'alba, di giorno e al tramonto cammina con il sereno, il nuvoloso o la nebbia (che sta dietro la casa); con pioggia o neve non c'è.
- **Cosa fa:** c'è sempre, se impostato. Quando dorme respira, sempre nello stesso posto. Quando cammina attraversa il prato davanti alla casa da sinistra a destra, passando davanti alla casa e dietro la cuccia con il nastro, ed esce; dopo una pausa da 20 a 40 secondi fuori scena torna da destra a sinistra, e così via. Misure, passo e colori in `stile.md`, sezione 9.1.
- **Immagini:** da un generatore di video, in stile piatto vettoriale, partendo dall'immagine di riferimento della razza: un video per posa in cui l'animale cammina sul posto, o dorme, di profilo verso destra, su fondo verde uniforme. `tools/animali/sprite.py` prende i fotogrammi di un ciclo (del passo o del respiro), toglie il fondo e scrive un WebP per ogni mantello: il Miele riportato al suo colore, Nero e Marrone ricolorati tono per tono dagli stessi fotogrammi, quindi con lo stesso passo. Il cane con il peluche viene da un video suo, con un altro passo (`--toy`): il peluche resta dei suoi colori in ogni mantello. Le immagini sono inventate: nessuna foto di un animale vero.

## 4. Promemoria e storico (in sviluppo)

La sezione Animali: vaccini, visite e altre cose da ricordare. Si vede solo nella build `dev`, con l'interruttore "Animali" di "In sviluppo" ([`impostazioni.md`](impostazioni.md), I1); le sezioni 1–3 valgono sempre. Ci sono il database (`schema.md`, sezione 3), le schermate, la sezione nell'hub ([`hub.md`](hub.md), sezione 3.3) e le notifiche ([`notifiche.md`](notifiche.md)).

- **Dati dell'animale**, tutti facoltativi: sesso, se è sterilizzata o castrato (sì, no, non si sa), data di nascita (fino a domani, un giorno di tolleranza per i fusi), microchip (15 cifre), nome (1–80 caratteri) e telefono del veterinario.
- **Promemoria** = una cosa da fare per un animale: tipo (Vaccino, Visita, Antiparassitario, Operazione, Altro), nome (1–60 caratteri), data, ora facoltativa, ripetizione facoltativa (ogni N giorni, settimane, mesi o anni, N da 1 a 365), avviso (solo il giorno stesso, 1, 3 o 7 giorni prima, mai; predefinito 3 giorni prima), nota (fino a 500 caratteri). L'app non suggerisce scadenze mediche: date e ripetizioni le sceglie la persona.
- **Storico** = le cose fatte: tipo (gli stessi, più Calore), nome, data (fino a domani) e nota. Una voce nasce da un promemoria segnato come fatto, o si aggiunge a mano.
- **Calore** = una voce dello storico con l'inizio e, facoltativa, la fine (dall'inizio a domani), per tenerne traccia. Si aggiunge solo per una femmina non segnata come sterilizzata; non è mai un promemoria e non manda avvisi. Se poi si corregge il sesso o si segna la sterilizzazione, le voci già scritte restano.
- **Prossimo calore**, una stima che calcola il database (`my_pet_next_heats()`), per le femmine non sterilizzate:
  - l'ultimo inizio più la **media degli ultimi intervalli** tra quelli segnati (al massimo tre); due inizi a meno di 7 giorni sono lo stesso calore scritto due volte e contano una volta;
  - con uno solo, per un cane **7 mesi** dopo, [la media indicata dal Merck Veterinary Manual](https://www.merckvetmanual.com/management-and-nutrition/management-of-reproduction-dogs-and-cats/breeding-management-of-bitches) (che va da 4 a 13 mesi); per gli altri animali nessuna stima finché non ce ne sono due;
  - l'app lo dice sempre in modo approssimativo: "Verso metà maggio, tra 5 mesi" (inizio fino al 10, metà fino al 20, poi fine; con l'anno se è lontana quasi un anno). Passata la data senza un calore nuovo: "Era previsto verso metà maggio".
- **Patologia** = nome (1–60 caratteri), "Dal" facoltativo, il giorno in cui si è risolta (vuoto finché è in corso; non prima di "Dal", tutti e due fino a domani) e nota (fino a 500 caratteri). Un promemoria o una voce dello storico può appartenere a **una** patologia dello stesso animale, facoltativa (mai un calore); "Fatto" la passa alla voce che scrive. Eliminandola, i promemoria e le voci collegate restano, senza patologia.
- **Medicina** = nome (1–60 caratteri), dose scritta a mano ("5 ml", fino a 60 caratteri), ogni quanto, a che ora, periodo, avviso, patologia facoltativa dello stesso animale e nota (fino a 500 caratteri). L'app non calcola e non suggerisce mai dosi: si scrive quello che dice il veterinario.
  - **Ogni quanto:** ogni giorno, con **da 1 a 4 orari** diversi; oppure ogni N giorni (fino a 365), settimane (fino a 52) o mesi (fino a 12), con un orario solo. Si conta dal primo giorno; ogni mese è lo stesso giorno del primo, l'ultimo in un mese più corto.
  - **Periodo:** "Sempre", "Dal … al …" (ultimo giorno compreso) o "Certi mesi" di ogni anno, anche a cavallo dell'anno ("da ottobre ad aprile"); mai i mesi insieme a un ultimo giorno. Mesi in cui la ripetizione non cadrebbe mai si rifiutano.
  - **Sospesa:** niente dosi e niente avvisi finché non si riprende.
  - **Finita** = passato l'ultimo giorno. Resta, con le sue dosi.
- **Dose** = una medicina, un giorno e un orario. "Fatto" la segna **una volta sola**, con chi l'ha data e quando: se un altro membro l'ha già segnata, l'app lo dice e rilegge. "Annulla" la rimette da dare, e si può segnare di nuovo.
  - Contano solo le dosi da quando la medicina esiste (un'ora di margine): cambiando orari, ripetizione, primo giorno o mesi, riprendendola dopo una sospensione o riaprendola dopo l'ultimo giorno, si riparte da lì e i giorni prima non risultano dimenticati. Le dosi già segnate restano.
  - Una dose non segnata non si sposta e non si somma: il giorno dopo ci sono quelle del giorno. Si può ancora segnare dal foglio della medicina.
- **Tutti i membri attivi** della casa vedono, aggiungono, cambiano ed eliminano tutto, come per gli animali. L'animale di un promemoria o di una voce non cambia dopo averlo scelto. Eliminazione sempre logica. Con l'animale eliminato promemoria, storico, patologie e medicine spariscono con lui. Eliminando una patologia le sue medicine restano, senza patologia; eliminando una medicina spariscono anche le sue dosi.
- **"Fatto"** scrive la voce nello storico, con chi l'ha segnata, e:
  - senza ripetizione chiude il promemoria;
  - con la ripetizione lo sposta alla data successiva, contata **dal giorno in cui la cosa è stata fatta**, non da quello previsto; in un mese più corto è l'ultimo giorno. La data si può correggere prima di salvare, purché sia dopo il giorno in cui è stata fatta;
  - con "Non si ripete più" lo chiude.
  - Se intanto il promemoria è cambiato (un altro membro l'ha già segnato o modificato) non si salva niente e l'app rilegge.
- **"Annulla"**, subito dopo o dallo storico ("Rimetti tra i promemoria"): la voce si elimina e il promemoria torna aperto alla data che aveva. Vale solo per l'ultima voce di quel promemoria e finché il promemoria è come "Fatto" l'ha lasciato: se intanto qualcuno ne ha cambiato la data, o l'ha eliminato, non si annulla e la data scelta resta. Una voce annullata non torna. Eliminare una voce senza annullarla non sposta il promemoria.
- **Da fare** = promemoria aperti di oggi o scaduti, più le dosi di oggi: in M1 tutte quelle non segnate, nel numero dell'hub solo quelle con l'ora passata. **Prossima visita** = il primo promemoria aperto di tipo Visita, da oggi in poi. **Prossimo promemoria** = il primo dopo oggi. "Oggi" è il giorno del dispositivo.
- **Avviso:** la mattina alle 8:00, a tutti i membri, tanti giorni prima quanti ne chiede il promemoria e il giorno stesso; "mai" non avvisa neanche quel giorno. Un promemoria scaduto non avvisa più ([`notifiche.md`](notifiche.md), `pet_reminders`).
- **Avviso di una dose:** alla sua ora italiana, a tutti i membri, solo se nessuno l'ha già segnata; una volta sola, e una notifica sola per le medicine della stessa ora. Se l'invio non riesce si riprova per mezz'ora al massimo, e non più dopo che la dose è stata segnata: un avviso in ritardo potrebbe farla dare due volte. Si spegne medicina per medicina (`pet_doses`).

### Schermate

Tavole "Animali (M1–M2)" e "Animali: salute (M1–M3)". Leggono dal server a ogni apertura, quando l'app torna in vista, a mezzanotte e tirando giù; senza rete resta l'ultima lettura con "Offline" in alto e le modifiche spente ("Serve la connessione"). Con la funzione spenta, anche mentre sono aperte, si torna all'hub.

- **Animali (M1, `/pets`)**, card dopo card:
  - **Da fare**, nascosta se vuota: i promemoria di oggi e scaduti, con "Micia · oggi" (con l'ora "oggi alle 10:30") o "Fido · scaduto da 2 giorni" nel colore `avviso`, e il tasto "Fatto". Dopo i promemoria **le dosi di oggi** non ancora segnate, in ordine di orario: "Micia · 5 ml · alle 20:00", o "alle 08:00, da segnare" nel colore `avviso` se l'ora è passata. Qui "Fatto" segna subito, senza foglio, poi "Annulla"; il tocco sulla riga apre la medicina.
  - **Prossimi**, nascosta se vuota: i primi 5, con la ripetizione e l'ora sotto il nome, e a destra il giorno e quanto manca ("domani", "tra 7 giorni"; oltre 60 giorni in mesi, da due anni in anni). Il giorno ha l'anno se manca quasi un anno (oltre 330 giorni).
  - **I tuoi animali**: ogni riga apre la scheda; in fondo "Aggiungi un animale", con il foglio di I4.1. Senza animali c'è solo l'invito ad aggiungerne uno.
  - Il tocco su un promemoria apre il suo foglio. Il **"+"** chiede "Promemoria" o "Cosa fatta".
- **Scheda dell'animale (M2, `/pets/:petId`)**: titolo con il nome; nel menu ⋮ "Modifica" (foglio di I4.1) ed "Elimina", che avvisa che spariscono anche promemoria, storico, medicine e patologie. Poi:
  - specie, razza, mantello, sesso ed età ("4 anni", "7 mesi", "meno di un mese"), se c'è la nascita;
  - "Sesso" con "Aggiungi" finché manca, poi "Sterilizzata" o "Castrato": Sì, No, Non so;
  - per una femmina non sterilizzata "Ultimo calore" ("12 ott, 3 mesi fa"), che apre quella voce o ne aggiunge una, e "Prossimo calore (stima)", solo quando c'è una stima;
  - nascita, microchip (a gruppi di tre cifre) e veterinario: un tocco apre il foglio "Dati", "Aggiungi" dove manca. Con il telefono c'è il tasto che apre il telefono sul numero;
  - **Medicine**, in ordine di nome: "5 ml · alle 08:00 e alle 20:00" e a destra "fino al 10 gen", "da aprile a ottobre", "dall'8 gen" se deve cominciare, "sospesa", o il giorno della prossima dose se non è di ogni giorno. Quelle finite stanno dietro "Mostra quella finita" o "Mostra le 2 finite". Il tocco apre il foglio della medicina, in fondo "Aggiungi una medicina";
  - **Patologie**: prima quelle in corso ("In corso · dal 3 set"), poi le risolte ("Risolta · 20 mar"); il tocco apre M3, in fondo "Aggiungi una patologia";
  - **Promemoria**: tutti quelli aperti, come in M1;
  - **Storico**, dal più recente: data, con l'anno se è un altro, e chi l'ha segnato (niente nome per chi è uscito dalla casa); filtri Tutto, Vaccini, Visite, Operazioni, Altro (con antiparassitari e calori); un calore ha i due giorni ("12 ott – 19 ott"). Il tocco apre la voce.
  - Il "+" come in M1, per questo animale.
- **Patologia (M3, `/pets/:petId/:conditionId`)**: titolo con il nome; nel menu ⋮ "Modifica" ed "Elimina". Poi:
  - il nome dell'animale;
  - "Stato" con "Segna come risolta" (oggi; il giorno si corregge dal foglio) o "Riapri", "Dal" e "Nota": un tocco apre il foglio "Patologia";
  - **Medicine** collegate, come in M2, con "Aggiungi una medicina" che ha già la patologia;
  - **Promemoria** collegati, nascosta se non ce ne sono;
  - **Cronologia**: le voci dello storico collegate e le medicine finite ("Dal 5 set al 30 set · finita"), dalla più recente, come in M2;
  - il "+" come in M1, con la patologia già scelta e il tipo Visita.

### Fogli

- **Promemoria**: animale (solo nuovo e con più di un animale), tipo, nome (proposto dal tipo finché non lo si scrive), data, ora, "Si ripete" (Mai, Ogni mese, Ogni 3 mesi, Ogni 6 mesi, Ogni anno, o "Altro" con numero e unità), "Avvisami", nota. Su uno salvato anche "Segna come fatto", spento finché ci sono modifiche non salvate, ed "Elimina".
- **Fatto**: "Fatto il" (oggi, o un giorno prima), nota e, se si ripete, l'interruttore "Si ripete ogni mese" ("Spento, il promemoria finisce qui") e "Il prossimo", che calcola il database e si può cambiare. Dopo: "Fatto. Il prossimo è il 28 gen." con "Annulla", che vale anche dopo aver cambiato schermata.
- **Cosa fatta**: animale come sopra, tipo, nome, data fino a oggi, nota. Con "Calore", che c'è solo per chi li tiene, al posto di nome e data ci sono "Inizio" e "Fine", e una riga dice come nasce la stima. Su una salvata "Elimina" e, se viene da un promemoria, "Rimetti tra i promemoria".
- In "Promemoria" e "Cosa fatta" c'è anche **"Patologia"**: una riga con "Nessuna" o il nome, solo se l'animale ne ha; cambiando animale si toglie.
- **Patologia** (nuova o da modificare): nome, "Dal", "Risolta il" (tutti e due si possono togliere), nota.
- **Medicina**: dose, "Quando", "Periodo", "Prossima dose" se non è di ogni giorno, patologia e nota; poi **"Ultime dosi"**, le ultime 14 con l'ora già passata o segnate, anche di una medicina finita, con "Data da Bruno alle 08:05" (con il giorno se è un altro) o "Non segnata", e il tasto "Annulla" o "Fatto". In fondo "Modifica", "Sospendi" o "Riprendi" (non per una finita) ed "Elimina".
- **Nuova medicina** (o da modificare): nome, dose, "Ogni quanto" (Ogni giorno, Ogni settimana, Ogni mese, o "Altro" con numero e unità), "A che ora", "Periodo" con i suoi campi ("Prima dose" al posto di "Dal" se non è di ogni giorno; con "Dal … al …" anche "Per quanti giorni", da 1 a 999, che scrive l'ultimo giorno contando il primo: scegliendo l'ultimo giorno il numero si aggiorna, cambiando il primo la durata resta), "Avvisa all'ora della dose" (acceso), "Patologia" se l'animale ne ha, nota.
- **Dati**: sesso (un secondo tocco lo toglie), "Sterilizzata" o "Castrato" quando il sesso c'è, nascita, microchip, nome e telefono del veterinario. Si salvano solo i campi cambiati, così non si perde quello che un altro membro ha appena scritto.

## 5. In arrivo

- Altre pose del cane (seduto, sdraiato) e il cambio di posizione ogni 2 ore, con le scene della tavola "Animali della casa · Labrador".
- Altre razze di cani e i gatti, ciascuno con il suo disegno e i suoi colori.
- Della sezione Animali, prima che esca dalla build `dev`: dati degli animali e del veterinario nell'informativa; la condizione su `development_features` tolta da `notify_pet_reminders()` e `notify_pet_doses()`.
