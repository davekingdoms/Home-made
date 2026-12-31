# Inserimento manuale

Schermata **F2 Nuovo movimento** (con la scelta del tipo in alto, che fa da **F1**), il foglio **"Pagato da"**, le scorciatoie dell'icona, gli stati offline dei movimenti manuali, il giroconto e il prelievo, l'unione con i movimenti importati e il cambio di data dei manuali. Rotte in [`navigazione.md`](navigazione.md), funzioni in [`schema.md`](schema.md) (sezione 5, "Movimenti manuali"), abbinamenti dopo la sincronizzazione in [`sincronizzazione.md`](sincronizzazione.md) (7.4), componenti e colori in [`stile.md`](stile.md). Esempi inventati: Anna e Bruno in "Casa di prova", la banca "Banca Alfa".

**Nel codice:** con la PR 7.4a le funzioni del server e gli abbinamenti; con la 7.4b F2, il foglio "Pagato da", la coda offline e "Conta i contanti" (`conti.md`, H3); con la 7.4c le scorciatoie dell'icona e le azioni in E1.

## 0. Regole comuni

- **Data:** mai prima della data di inizio di chi paga (`movement_before_start_date`) né dopo oggi (il server accetta fino a domani per i fusi orari, `movement_in_future`); predefinita oggi. Nel calendario le date fuori dai limiti sono disattivate, con la nota "Prima del 1° gen la casa non tiene traccia dei movimenti." (data di esempio).
- **Un solo pagatore.** Con un conto, chi paga è il proprietario del conto; senza conto solo per una spesa pagata da un altro membro ("Pagato da").
- **Conti ammessi:** Contanti e i propri conti manuali; **mai un conto della banca, della carta o di PayPal** (il movimento arriverebbe due volte), tranne come lato "banca" di un giroconto.
- **Salvataggio atomico** con `save_manual_movement`: transazione, riga già classificata (tipo, categoria, quote, tag) e, per il giroconto, il record in `transfers`. **Idempotente per id:** l'id lo genera il dispositivo, una seconda chiamata con lo stesso id risponde `unchanged` e non crea doppioni (coda offline). Il movimento nasce classificato: non passa da Da classificare.
- **Eliminazione** logica con `delete_manual_movement`, da E1 (menu ⋮ e tasto "Elimina" in fondo, contornato in `error`, per chi ha pagato o inserito il movimento, solo online) con la conferma con tasto rosso "Eliminare il movimento?" · "Il movimento non conterà più nei conti, nel bilancio e nei saldi." (con un giroconto: "… e il giroconto si annulla.") · "Elimina"; un movimento in un giroconto annulla il giroconto ed elimina anche l'altro lato manuale.
- **Descrizione** facoltativa: va in `counterparty` (la vedono anche i membri coinvolti nelle righe). La **nota** non è in F2: si scrive da E1 ([`dettaglio.md`](dettaglio.md), E1.2).
- **Quote:** E3 riusato tale e quale (Mia, Con tutti, elenco dei membri con spunta e quota; quote predefinite alla data della spesa; centesimi dal server).
- **Importi:** tastiera numerica del telefono, mai una fatta dall'app (vale per ogni importo e prezzo, componente "Campo importo" di [`stile.md`](stile.md)); tipo `Money`, al massimo 7 cifre di euro e 2 decimali, il punto della tastiera vale come virgola; si scrive sempre in positivo, il segno lo dà il tipo; zero non ammesso.
- **Testo di sistema** fino al 200%, con scorrimento.

## F1 — Scelta del tipo

- Il **"+"** (FAB su Riepilogo e Movimenti; in cima alla barra laterale da 600 dp) apre **direttamente F2 su Spesa**. Nessun foglio di menu nella fase 1: F1 è il segmented button in alto in F2, **Spesa · Entrata · Giroconto** (il prelievo è un giroconto).
- Cambiare tipo in F2 tiene importo e data; i campi che il nuovo tipo non ha si svuotano.

## F2 — Nuovo movimento (`/finance/new/:kind`)

`kind` = `expense`, `income`, `transfer`; a pagina intera (livello 2).

1. **Barra in alto:** "×" (chiude senza conferma, anche con dati inseriti), titolo **"Nuovo movimento"**.
2. **Segmented button** Spesa · Entrata · Giroconto.
3. **Importo** grande (cifre tabellari), etichetta "Importo"; tastiera aperta all'apertura (non in modifica), si chiude toccando un campo e si riapre toccando l'importo. Entrata in `credito` con "+".
4. **Campi** (gruppo con raggio 20, righe da 52 con icona, etichetta, valore e freccia):

| Campo | Spesa | Entrata | Giroconto |
|---|---|---|---|
| **Categoria** | obbligatoria, foglio E2 (categorie di spesa); "Scegli" finché manca | obbligatoria, E2 (categorie di entrata) | — |
| **Descrizione** | facoltativa ("Facoltativa"); senza, le righe mostrano il nome della categoria | facoltativa | — |
| **Ripartizione** | foglio E3, predefinita Mia; nascosta con un membro | come Spesa | — |
| **Pagato da** | solo Spesa, predefinito "Tu" | — | — |
| **Conto** | Contanti predefinito; foglio con Contanti e i conti manuali | come Spesa | **Da** e **A** |
| **Data** | oggi; calendario con i limiti di 0 | come Spesa | come Spesa |
| **Ora** | facoltativa ("Facoltativa"); dialogo con la tastiera numerica, come in E1.7; vuota si toglie | come Spesa | come Spesa, sui due lati |
| **Tag** | facoltativi (solo condivisi su una spesa condivisa) | facoltativi | — |

5. **In basso, fissi:** "Salva e nuovo" (con contorno) e **"Salva"**; "Salva" disattivato finché mancano importo o categoria (o, per il giroconto, i due conti).

**Non in F2:** "Detraibile 730" (predefinito dalla categoria), "Fuori dal bilancio", "Rimborsabile da terzi" e il tipo Rimborso: si cambiano dopo da E1.

**Dopo il salvataggio:** "Salva" chiude F2 e torna da dove si era, snackbar **"Salvato"**; "Salva e nuovo" tiene tipo, data, conto e "Pagato da", svuota importo, categoria, descrizione, ora, ripartizione (torna Mia) e tag, riapre la tastiera.

**Data e quote nel modulo:** cambiando la data, una ripartizione Mia o Con tutti si ricalcola in silenzio; una personalizzata con un membro non ancora nella casa a quella data mostra in `error` "Bruno entra nella casa il 3 gen: togli la sua quota o scegli un'altra data" e "Salva" si disattiva. Cambiando "Pagato da", i limiti della data diventano quelli di chi paga; una data non più valida torna a oggi con un messaggio sotto il campo.

**Stati:** offline F2 funziona uguale (sezione "Movimenti non inviati"). Casa non ancora iniziata: il "+" non apre F2, snackbar "La casa parte il 1° gen: da quel giorno potrai inserire movimenti". Errore del server online: snackbar con il motivo (es. "La data è prima del tuo inizio") e F2 resta aperto con i dati.

**Membri:** con uno niente Ripartizione, e "Pagato da" solo con "Tu" e le persone della rubrica; con due o più E3 con tutti i membri e "Pagato da" con i membri attivi, interfaccia identica con 2 o N.

**Tablet e schermi piccoli:** layout del telefono centrato, larghezza massima 640 dp, fogli al centro; tipo, importo e campi scorrono, i bottoni restano fissi in fondo, sopra la tastiera.

## Foglio "Pagato da"

- Titolo **"Pagato da"**, sotto "Spesa · 24,00 € · 6 dic"; una riga per membro attivo (avatar, nome; "Tu" per primo), spunta su quello scelto. Un membro con la data di inizio successiva alla spesa: riga disattivata con "Nella casa dal 3 gen".
- In fondo: **"Se ha pagato un altro membro, la spesa non va su un tuo conto: la vedrete tu e chi ha pagato."**
- **Persone esterne:** sotto i membri, le persone della rubrica (cerchio con l'iniziale) e "Nuova persona", con la nota "Se ha pagato una persona esterna, la spesa conta nel tuo bilancio e in Saldi vedi quanto devi restituire.": regole in [`debiti.md`](debiti.md).
- **Scelto un altro membro:** il campo Conto diventa **"Nessun conto"** e sotto i campi la nota **"La vedrà anche Bruno, che può correggerla. Se arriva dalla sua banca, la uniamo da sola."** La categoria deve essere condivisa se la spesa ha quote di altri membri (le personali di chi inserisce non valgono per chi paga).
- **Dati:** `account_id` null, `paid_by_member_id` = chi ha pagato, `entered_by_member_id` = chi inserisce. La vedono loro due più i membri coinvolti nelle righe (solo le righe). Entrambi hanno i diritti del proprietario (data, importo, righe, eliminazione).
- **"Sposta sui miei Contanti"** (E1, solo per chi ha pagato, finché non è unita): `move_manual_to_cash`, il conto diventa il suo Contanti; snackbar "Spostata sui tuoi Contanti · Annulla". "Annulla" riporta il movimento senza conto (update di `transactions.account_id` a null con il filtro sulla `version`, permesso dalle regole di accesso a chi ha pagato). Spostata sul Contanti di chi ha pagato, chi l'ha inserita non la vede più (solo le righe in cui ha una quota).
- **Pagata da una persona esterna alla casa:** [`debiti.md`](debiti.md).
- In Movimenti la riga mostra "Categoria · Pagata da Bruno"; in E1 sotto la data "Pagata da Bruno" (per chi l'ha inserita) e, per chi ha pagato, "Inserita da Anna".

## Giroconto e prelievo

- **Da** e **A**: propri conti (Contanti, manuali, banca, carta, PayPal), diversi, stessa valuta; **almeno uno Contanti o manuale**. Scelto un conto collegato in Da, in A gli altri conti collegati sono disattivati con "Già collegato: si riconosce da solo" (e viceversa).
- **Manuale ↔ manuale** (es. Contanti → conto manuale): due movimenti manuali e un giroconto `manual` con i due lati.
- **Contanti o manuale ↔ banca** (prelievo, versamento): solo il lato manuale e il giroconto con il lato della banca vuoto. Nota sotto i campi: "Il prelievo arriverà da Banca Alfa: lo collegheremo da solo." (versamento: "Il versamento arriverà su Banca Alfa: lo collegheremo da solo.").
- **Collegamento del lato della banca** (server, `sincronizzazione.md` 7.4): movimento del conto indicato, segno opposto, stesso importo, data da 0 a +3 giorni, candidato unico da tutte e due le parti; arriva già Giroconto. **Da verificare** con i dati veri (data valuta dei prelievi).
- **Riconoscimento del prelievo** a tre livelli: (1) codice ISO `CWDL` nel codice della banca: il server crea il giroconto verso i Contanti con il lato dei Contanti; (2) testo della descrizione per banca, solo dopo un prelievo vero letto sui dati (non ancora); (3) a mano da E5. Un prelievo inserito a mano dopo uno già riconosciuto dal codice è rifiutato: "Questo prelievo è già arrivato dalla banca" (`transfer_already_recorded`).
- **Senza collegamento automatico** (commissione, data fuori finestra, più candidati): il movimento della banca va in Da classificare; in E5 Giroconto verso Contanti o un conto manuale usa il prelievo in attesa (quello scelto o l'unico), altrimenti crea il lato manuale (stesso importo opposto, stessa data). Con una commissione si divide prima la riga.
- **Tra due conti collegati** non si inserisce: si riconosce da solo.
- Annullare un giroconto elimina i suoi lati manuali (il saldo dei Contanti torna).

## Scorciatoie dell'icona

App Shortcuts di Android: **"Spesa in contanti"** (`/finance/new/expense`) ed **"Entrata"** (`/finance/new/income`), sempre passando dallo sblocco e dal router: senza sessione o senza casa si va al passo che manca, poi F2. Prima della data di inizio della casa F2 si chiude con lo snackbar del "+". Nel codice con il pacchetto `quick_actions`: le scorciatoie le imposta l'app a ogni avvio (scorciatoie dinamiche), quindi compaiono dopo il primo avvio dopo l'installazione; icone in `res/drawable` (`ic_shortcut_expense`, `ic_shortcut_income`), tenute nella build di release da `res/raw/keep.xml`. Widget sulla schermata principale: non nella fase 1.

## Movimenti non inviati (offline)

- Il salvataggio passa dalla coda del dispositivo: il movimento compare subito in Movimenti › Tutti, nel suo giorno, con l'etichetta **"Da inviare"** (icona `schedule`, `onSurfaceVariant`); snackbar **"Salvato · verrà inviato appena sei online"**.
- **Totali** (saldo dei Contanti, Riepilogo, Analisi, saldi netti): solo dopo l'invio, li calcola il server.
- **In E1:** si modifica (sostituisce quella in coda) e si elimina (la toglie dalla coda, con la conferma con tasto rosso); le altre azioni "Serve la connessione". Nel codice E1 di un movimento in coda mostra cosa contiene, l'etichetta, "Verrà inviato appena sei online." (o il motivo del rifiuto) e i bottoni "Modifica" (o "Correggi"), che riapre F2 sul movimento (`?edit=<id>`, senza "Salva e nuovo"), ed "Elimina" ("Eliminare il movimento?" · "Non è ancora stato inviato: non verrà salvato."). Senza descrizione la riga e E1 mostrano il nome della categoria.
- **Rifiutato dal server:** etichetta **"Non inviato"** in `error`; in E1 il motivo (es. "Non inviato: la data è prima del tuo inizio (1° gen).") con "Correggi" ed "Elimina"; al ritorno della rete snackbar "1 movimento non inviato · Vedi".
- Non entra in Da classificare e non conta nel badge.

## Unione con i movimenti importati

- **Quando:** dopo ogni sincronizzazione (`sincronizzazione.md` 7.4).
- **Candidati:** spese manuali senza conto pagate dal proprietario della connessione, non eliminate, mai unite; movimenti importati liberi dei suoi conti, stesso importo e segno, date a ±3 giorni (**da verificare** con i dati veri); solo con un candidato unico da tutte e due le parti.
- **Unione:** il movimento importato prende tipo, categoria, quote e tag delle righe del manuale; la data resta quella della banca; prende anche il **nome** scritto a mano, l'**ora** e le **note** del manuale dove non ne ha di suoi; il manuale si elimina con `merged_into_id`. Non entra in Da classificare.
- **In E1** dell'importato: etichetta **"Unita"** (icona `merge`) e, per chi ha pagato, "Inserita a mano da Anna · 5 dic" (la data in cui il manuale è stato inserito, `created_at`) tra i collegamenti. L'app legge le unioni con la cache: i manuali con `merged_into_id` e `deleted_at` (li vedono chi li ha inseriti e chi ha pagato), rilette tutte a ogni aggiornamento. Menu ⋮ **"Non è la stessa spesa"** → conferma con tasto rosso "Separare le due spese?" · "La spesa inserita da Anna torna com'era e questo movimento torna da classificare." · "Separa" (`separate_manual_movement`); snackbar "Spese separate". Nome e note arrivati con l'unione, se nessuno li ha cambiati, tornano al solo manuale. L'unione non si rifà.
- **Senza unione:** l'importato va in Da classificare; chi ha pagato elimina il doppione da E1. Nessuna "Unisci" a mano nella fase 1.

## Data dei movimenti manuali

In E1, solo il proprietario (per una spesa senza conto: chi l'ha inserita o chi ha pagato), menu ⋮ "Cambia la data": calendario con i limiti di 0, senza conferma; snackbar "Data cambiata". Con lo stesso dialogo del cambio di data degli importati, ma **normale** (non distruttivo, tasto "Cambia data" in `primary`), solo quando una riga usa le quote predefinite e alla nuova data erano diverse ("Cambiare la data?" · "Alla nuova data le quote predefinite erano diverse." con la casella "Usa le quote predefinite del 3 gen (50/50)"), o un membro coinvolto non era ancora nella casa (dialogo bloccato con il motivo e "La data attuale è il 5 dic.").
