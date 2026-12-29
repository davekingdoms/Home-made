# Navigazione

Specifica tecnica della navigazione dell'app: livelli, regole, rotte e tasto indietro. Le schermate hanno il codice dell'inventario (A1–M3); i loro contenuti stanno nelle specifiche dei gruppi. Finché una schermata non è specificata e costruita, nell'app c'è un segnaposto con codice e nome.

## 1. Livelli

| Livello | Cosa | Barra in basso |
|---|---|---|
| 0 – globale | Sblocco, accesso, primo accesso, casa, hub, impostazioni | No |
| 1 – sezione | Le schede di una sezione (oggi solo Finanze), con in alto "‹ Finanze" che torna all'hub | Sì |
| 2 – dettaglio | Schermate a tutto schermo sopra la sezione, con la freccia indietro | Nascosta |
| 3 – foglio dal basso | Scelte rapide (categoria, ripartizione, filtri, menu del "+"): modali, non rotte | — |

## 2. Regole

- **Ingresso:** l'hub (B1) è sempre la schermata d'ingresso.
- **Avvio e primo avvio** (dettagli in [`accesso.md`](accesso.md)): un solo **stato dell'avvio** decide il primo passo mancante, in quest'ordine, all'avvio e a ogni cambio di stato (sessione o dati letti): nessuna sessione → Accesso (A2); informativa non letta nella versione attuale → Primo accesso (A3); nessuna casa → A7 (o A10 se c'è un invito in sospeso); posizione mai chiesta su questo dispositivo → Posizione (A11); novità di un aggiornamento non ancora viste → `/news` ([`novita.md`](novita.md)); altrimenti l'hub. Il router legge solo questo stato. Lo sblocco (A1) copre l'app dall'esterno del router, senza cambiare rotta.
  - **Passi attivi oggi:** sessione, informativa, casa, posizione, novità e sblocco. Il passo della casa apre A7, da cui A8 e A10, oppure A10 al posto di A7 con un invito in sospeso; dopo "Crea" di A8 l'avvio mostra A9, passo tenuto solo in memoria che "Più tardi", "Continua" o l'indietro chiudono (a freddo non compare). Il passo della posizione (dalla 4.8) apre A11 finché su questo dispositivo non c'è la scelta della posizione: permesso concesso, città o "Salta".
  - **Attesa:** finché lo stato non è noto si vede la schermata d'avvio (`/start`, fuori dall'inventario) con il solo logo, senza testo: mai, nemmeno per un istante, una schermata sbagliata.
  - **Offline:** lo stato si legge da Supabase (proprio profilo, `user_settings`, membro attivo) e si salva sul dispositivo per account. Senza risposta (rete assente o nessuna risposta entro 8 secondi) o con un errore di Supabase si usa l'ultimo stato salvato. Senza stato salvato la schermata d'avvio mostra "Nessuna connessione. Controlla la rete e riprova." (o "Non è stato possibile caricare i dati. Riprova." se Supabase risponde con un errore) e il tasto "Riprova".
  - **Destinazione chiesta:** un link a una schermata interna resta valido dopo i passi: la schermata chiesta passa da un passo all'altro nel parametro `from` e si apre quando non manca più nulla, se è un percorso dell'app e non una schermata dei passi attivi (`/start`, A2, A3, A7 con le sue sottorotte, `/household/…`, e A11, `/location`, e le novità, `/news`, fuori dall'inventario come `/start`); altrimenti l'hub. Le schermate dei passi non sono mai una destinazione: anche all'avvio a freddo un percorso `/household/…` passa dalla schermata d'avvio e diventa A7. Dopo "Esci" si dimentica: il nuovo accesso apre l'hub.
  - **Link d'invito:** il router lo riconosce prima di ogni altro controllo, ne fa l'invito in sospeso (valore del dispositivo, [`accesso.md`](accesso.md), sezione 1) e prosegue come se fosse stata chiesta la schermata d'ingresso: il link non è mai una destinazione (`from`) né una rotta mostrata. Un link senza token o codice validi si ignora.
- **Finanze:** barra Riepilogo · Movimenti · Analisi · Conti, con etichette sempre visibili e il badge su Movimenti. Ogni scheda ricorda il proprio stato (filtri, scorrimento): una pila di navigazione per scheda (`StatefulShellRoute.indexedStack`).
- **Badge di Movimenti:** il numero da classificare di `unclassified_count()` salvato nella cache delle finanze, lo stesso del biscotto dell'hub e del segmento "Da classificare" ([`movimenti.md`](movimenti.md), D1.10); nascosto a 0, "99+" oltre 99; etichetta "Movimenti, 8 da classificare". Sulle due barre.
- **Tasto "+":** specifico per sezione; in Finanze apre direttamente F2 su Spesa, sopra la sezione: F1 è il segmented button in alto in F2 ([`inserimento.md`](inserimento.md)). Prima della data di inizio della casa F2 non si apre (snackbar).
- **Tasto indietro di Android:** chiude il foglio → chiude il dettaglio → dalla seconda, terza o quarta scheda torna alla prima (Riepilogo) → dalla prima torna all'hub → dall'hub esce dall'app. Indietro predittivo attivo. Con un foglio o un dialogo aperto l'indietro chiude solo quello, anche sopra un dettaglio dentro una scheda (E1, E6): il dettaglio sotto non accetta il gesto finché qualcosa lo copre.
- **Impostazioni:** si aprono dall'avatar dell'hub; l'indietro torna all'hub.
- **Link diretti** (notifiche, inviti, ritorno dal collegamento bancario): App Link su Cloudflare Pages; il link di invito apre A10 con il codice compilato (anche dopo A2 e A3, se manca l'account). Gli altri link da definire. Ogni link apre la schermata con sotto la sua sezione, così l'indietro funziona.
  - **Ritorno dal collegamento bancario:** il tasto "Torna a Home-made" della pagina di ritorno su Pages manda un intent di Android con il pacchetto del flavor e uno schema proprio, il pacchetto stesso: `io.github.davekingdoms.homemade://bank-link/app/?esito=…&codice=…` (`prod`) o `io.github.davekingdoms.homemade.dev://bank-link/app/?…` (`dev`). Lo schema non dipende dall'host di Pages; se l'app non si apre, la pagina invita ad aprirla dall'icona. Il router lo riconosce come il link d'invito, ne legge solo `esito` e `codice` (lettura rigida: altri parametri, ripetuti o valori sconosciuti = esito sconosciuto) e apre H4 sul risultato; il link non è mai una destinazione (`from`) né una rotta mostrata ([`conti.md`](conti.md), H4.3).
  - **Forma del link d'invito:** `{PAGES_BASE_URL}/invite/#t={token}&c={codice}` per l'app `prod`, `{PAGES_BASE_URL}/dev/invite/#t=…&c=…` per `dev`, così le due app, che possono stare sullo stesso telefono, non si contendono i link. Token e codice stanno nel frammento, che il browser non manda al server. Lettura rigida: esattamente `t` (43 caratteri base64url) e `c` (8 caratteri dell'alfabeto dei codici, anche minuscoli), una volta ciascuno; altrimenti il link non è valido. Senza l'app il link apre la pagina degli inviti su Pages, con le istruzioni e il codice.
- **Schermi larghi:** regole nella sezione 5.
- **Percorsi** in inglese (codice), titoli in italiano (interfaccia). I parametri (`:…Id`) sono identificativi, mai dati leggibili.

## 3. Rotte

### Livello 0

| Codice | Schermata | Percorso | Si apre da |
|---|---|---|---|
| A1 | Sblocco | `/unlock` | copre l'app all'avvio con sessione e al ritorno dopo il tempo di "Blocco automatico" (I9, 15 minuti se non scelto); il percorso è solo l'anteprima dell'indice |
| A2 | Accesso | `/sign-in` | avvio senza sessione; Esci (I2) |
| A3 | Primo accesso | `/welcome` | A2, al primo accesso |
| A7 | Crea o entra in una casa | `/household` | A3 |
| A8 | Crea casa | `/household/create` | A7 |
| A9 | Invita | `/household/invite`; dalle impostazioni `/settings/household/invite` | A8; I4 ("Invita un membro", sopra I4) |
| A10 | Entra con invito | `/household/join` | A7; link d'invito |
| A11 | Posizione | `/location` | dopo A9, A10 o l'accesso su un secondo dispositivo; una volta per dispositivo |
| B1 | Hub | `/` | avvio |
| I1 | Impostazioni | `/settings` | avatar dell'hub; da qui si aprono, sopra I1, I2, I3, I9, I11, I12, I4, I5 (con due membri o più) e I13, e H1 con la sua sezione ([`impostazioni.md`](impostazioni.md), I1) |
| I2 | Account | `/settings/account` | I1 |
| I3 | Aspetto | `/settings/appearance` | I1 |
| I3.1 | Posizione | `/settings/appearance/location` | I3: "Posizione", o "Cielo e meteo" acceso senza un luogo ([`hub.md`](hub.md), sezione 8.1) |
| I4 | Casa e membri | `/settings/household` | I1 |
| I4.1 | Animali di casa | `/settings/household/pets` | I4: "Animali di casa" ([`animali.md`](animali.md), sezione 2) |
| I5 | Quote predefinite | `/settings/shares` | I1 (sopra I1) |
| I6 | Categorie | `/settings/finance/categories` | I1 (sopra I1; `/settings/finance` non è una schermata e rimanda a I1) |
| I7 | Tag | `/settings/finance/tags` | I1 (sopra I1) |
| I8 | Rubrica persone esterne | `/settings/finance/people` | I1 (sopra I1) |
| I13 | PayPal | `/settings/finance/paypal` | I1 (sopra I1) |
| I9 | Sicurezza | `/settings/security` | I1 |
| I11 | Notifiche | `/settings/notifications` | I1 |
| I12 | Info | `/settings/info` | I1 |
| I12.1 | Novità | `/settings/info/news` | I12: "Novità" ([`novita.md`](novita.md)) |
| M1 | Animali | `/pets` | solo con la funzione in sviluppo "Animali" accesa ([`animali.md`](animali.md), sezione 4): sezione Animali e cuccia dell'hub ([`hub.md`](hub.md), sezione 3.3); con la funzione spenta porta all'hub |
| M2 | Scheda dell'animale | `/pets/:petId` | M1: riga dell'animale (sopra M1); come M1 solo con la funzione accesa |
| M3 | Patologia | `/pets/:petId/:conditionId` | M2: riga della patologia (sopra M2); come M1 solo con la funzione accesa |

### Livello 1 — schede di Finanze

| Codice | Schermata | Percorso | Si apre da |
|---|---|---|---|
| C1 | Riepilogo | `/finance/summary` | card Finanze e casa dell'hub; barra |
| D1 | Movimenti | `/finance/transactions`; con `?view=all&split=shared` o `?view=all&split=personal` o `?view=all&kind=income` apre Tutti con i filtri del Riepilogo ([`movimenti.md`](movimenti.md), D2.2; dal Riepilogo, [`riepilogo-saldi.md`](riepilogo-saldi.md), C1.6), poi l'indirizzo torna `/finance/transactions` | biscotto dell'hub; barra; Riepilogo; H2 ("Vedi tutti", Tutti con il filtro del conto) |
| G1 | Analisi | `/finance/analytics`; con `?month=2031-09&view=personal` o `?view=personal` (notifiche, [`notifiche.md`](notifiche.md)) apre quel mese o Personale, poi l'indirizzo torna `/finance/analytics` | barra; notifiche |
| H1 | I tuoi conti | `/finance/accounts` | pillola dell'hub con un membro; barra; saldo del Riepilogo; avvisi delle banche (B1, B2) |

### Livello 2 — dettagli

| Codice | Schermata | Percorso | Si apre da |
|---|---|---|---|
| C2 | Saldi | `/finance/summary/balances` | pillola dell'hub con due o più membri; C1 (card del conguaglio) |
| C3 | Dettaglio persona | `/finance/summary/balances/people/:personId` | C2 |
| C4 | Salvadanai | `/finance/summary/savings` | C1 (card dei salvadanai) |
| C4.1 | Dettaglio salvadanaio | `/finance/summary/savings/:piggyBankId` | C4; C1; G1; C4.2 dopo il salvataggio (al posto di C4.2) |
| C4.2 | Nuovo salvadanaio | `/finance/summary/savings/new` | C4; C1 senza salvadanai |
| E1 | Dettaglio transazione | `/finance/transactions/:transactionId`; con `?from=inbox` quando si apre da Da classificare (contatore e prossimo da classificare, [`dettaglio.md`](dettaglio.md), E1.5) | D1 |
| E6 | Dettaglio del piano a rate | `/finance/plans/:planId` (con `?from=inbox` da Da classificare) | D1; E1 delle rate (voce Collegamenti) |
| F2 | Nuovo movimento | `/finance/new/:kind` (`expense`, `income`, `transfer`); con `?edit=<id>` la modifica di un movimento nuovo ancora in coda | tasto "+" di C1 e D1 (e della barra laterale); E1 di un movimento non inviato ("Modifica", "Correggi") |
| G2 | Report | `/finance/analytics/reports` | G1 |
| G2.1 | Viaggio o etichetta | `/finance/analytics/reports/tags/:tagId` | G2 |
| G2.2 | Spese per il 730 | `/finance/analytics/reports/deductions` | G2 |
| H2 | Dettaglio conto | `/finance/accounts/:accountId` | H1; H5 dopo il salvataggio (al posto di H5) |
| H4 | Collega banca | `/finance/accounts/link`; con `?connection=<id>` il rinnovo dal passo 2 ([`conti.md`](conti.md), H4) | H1 ("Collega banca", "Rinnova"); H2 ("Rinnova"); avvisi dell'hub e B2 (pillola "Rinnova" con una banca sola); link di ritorno dalla banca |
| H5 | Conto manuale | `/finance/accounts/new` | H1 |
| H6 | La tua applicazione Enable Banking | `/finance/accounts/credentials` | H1; H4 senza applicazione o con l'applicazione rifiutata |
| H7 | Dettaglio investimento | `/finance/accounts/investments/:investmentId` | H1 (card Investimenti e investimenti archiviati); H8 dopo il salvataggio o con un ISIN già presente (al posto di H8); E1 di un movimento collegato |
| H8 | Nuovo investimento | `/finance/accounts/investments/new` | H1 ("Aggiungi", "Aggiungi un investimento") |

`/finance/accounts/link`, `/finance/accounts/credentials` e `/finance/accounts/new` si dichiarano prima di `/finance/accounts/:accountId`; `/finance/accounts/investments/new` prima di `/finance/accounts/investments/:investmentId`; `/finance/summary/savings/new` prima di `/finance/summary/savings/:piggyBankId`.

### Livello 3 — fogli dal basso

| Codice | Foglio | Si apre da |
|---|---|---|
| B2 | Avvisi | B1 ("+N" degli avvisi) |
| D2 | Filtri | D1 |
| E2 | Scelta categoria | E1; F2; D2 (a scelta multipla) e "Classifica N movimenti" |
| E3 | Ripartizione | E1; F2; "Classifica N movimenti" (sul totale della selezione) |
| E4 | Rimborsabile da terzi | E1 |
| E5 | Tipo di movimento | E1 |
| — | Tag | E1; D2 e "Classifica N movimenti" |
| — | Classifica N movimenti | D1 (selezione multipla); nella classe estesa nel pannello destro |
| H3 | Conta i contanti | H2 (Contanti) |
| C5 | Pagamento | C1 e C2 (riga di pagamento, "Ricevuto"), C2 e C3 (conguaglio dello storico, in modifica); rotta `/finance/summary/pay/:memberId`, con `?mode=received` per "Ricevuto" e `?settlement=<id>` per la modifica di un conguaglio ([`riepilogo-saldi.md`](riepilogo-saldi.md), C5) |
| C6 | Saldo iniziale tra i membri | C1 ("Per iniziare"), C2 (correzione); rotta `/finance/summary/initial-balance` |

Totale: 48 schermate e 9 fogli (C5 e C6 dall'iterazione 6) (F1 non è un foglio: è la scelta del tipo dentro F2), più il foglio dei tag, il foglio "Classifica N movimenti", il foglio "Trasforma in giroconti" di C1 (senza rotta), i fogli "Dividi in righe", della riga ("Riga 2") e "Addebiti su" di I13 e H2 e il foglio dell'animale di I4.1 senza un codice proprio, e i fogli degli investimenti ("Aggiorna i prezzi", "Acquisto", "Vendita", "Cedola", "Posizione iniziale", "Modifica", "Storico dei prezzi", "Versamento periodico", "Completa il versamento", "Scegli il movimento", e "Investimento" da E1; [`investimenti.md`](investimenti.md)) e dei salvadanai ("Accantona", "Preleva", "Collega un movimento", "Modifica", e "Salvadanaio" da E1; [`riepilogo-saldi.md`](riepilogo-saldi.md), C4) e degli animali ("Aggiungi", "Promemoria", "Si ripete", "Fatto", "Cosa fatta", "Dati", "Patologia", "Medicina", "Nuova medicina"; [`animali.md`](animali.md), sezione 4), senza codice né rotta. Le impostazioni dell'hub stanno in Aspetto (I3), senza un codice proprio.

E2, E3, E5, il foglio dei tag, "Classifica N movimenti", "Dividi in righe" e il foglio della riga (dal menu ⋮ e dall'importo delle card di E1, [`dettaglio.md`](dettaglio.md), E1.8) e "Addebiti su" di I13 e H2 e il foglio dell'animale di I4.1 non hanno una rotta (C5 e C6 sì, per tornare al foglio dopo PayPal.Me e dai link: una pagina di go_router che apre un `ModalBottomSheetRoute`); il menu ⋮ di E1 è un menu, il calendario del cambio di data, i campi di nome, nota e ora di E1 e le conferme con tasto rosso sono dialoghi: sono fogli dal basso (`showModalBottomSheet`) aperti da E1 (o da D1 e D2), e nella classe estesa stanno al centro, larghi al massimo 640 dp (sezione 5).

## 4. Indice delle schermate e catalogo dei componenti (sviluppo)

`/dev/screens`: elenco di tutte le schermate e i fogli con codice e nome, per aprirli durante lo sviluppo; si raggiunge da un link in fondo a I1, solo nella build di sviluppo. Le schermate di una funzione in sviluppo ci sono solo con la funzione accesa. È temporaneo: si toglie quando tutte le schermate sono costruite.

`/dev/components`: catalogo dei componenti della specifica dello stile (sezione 8), con dati inventati; si apre dall'indice delle schermate e l'indietro torna lì. In alto ha la scelta della palette e del tema, che cambiano tutta l'app senza salvarsi, e il testo al 100%, 130% e 200%. Sta fuori dall'inventario delle schermate (codice `DEV`) ed è temporaneo come l'indice.

## 5. Schermi larghi (tablet)

Una sola app adattiva, regolata dalla **larghezza della finestra**, non dal dispositivo: da Android 16 (SDK 36), sui dispositivi con lato corto ≥ 600 dp, i blocchi di orientamento e ridimensionamento sono ignorati, quindi un tablet può mostrare l'app in una finestra stretta (schermo diviso, finestra mobile).

1. **Classi di larghezza** Material 3: compatta < 600 dp (layout del telefono), media 600–839 dp, estesa ≥ 840 dp. Si calcolano dalla larghezza della finestra, mai dal dispositivo né dal display, in un solo punto del codice.
2. **Barra laterale:** da 600 dp la barra in basso di Finanze diventa un `NavigationRail` con le stesse quattro schede ed etichette sempre visibili; il "+" sta in cima (nel `leading`), solo su Riepilogo e Movimenti come in basso: nelle altre schede il suo spazio resta vuoto. Il badge su Movimenti sta sulle due barre (sezione 2). "‹ Finanze" resta in alto. **Nella classe estesa la barra laterale parte dal bordo alto della finestra in tutte le schede**, così non si sposta passando dall'una all'altra, e la barra in alto della sezione le sta accanto. Stessa `StatefulShellRoute` e stesso tasto indietro: cambia solo il guscio della sezione. Al cambio di classe (finestra ridimensionata, rotazione, schermo diviso) la scheda scelta e la sua pila non si perdono.
3. **Tutte le altre schermate:** layout del telefono centrato, larghezza massima circa 640 dp.
4. **Layout dedicati** solo per l'hub (B1) e per Movimenti + dettaglio dalla classe estesa (elenco a sinistra, E1 o E6 a destra, [`movimenti.md`](movimenti.md), Tablet). Le rotte di E1 (`/finance/transactions/:transactionId`) ed E6 (`/finance/plans/:planId`, che si apre sopra l'elenco senza esserne una sottorotta) stanno **dentro la scheda Movimenti**: nella classe estesa si aprono nel pannello destro con la barra laterale visibile; nelle classi compatta e media coprono tutto lo schermo, barra in basso o laterale compresa, con la freccia indietro. Nella classe estesa, sulla scheda Movimenti, la barra in alto della sezione non c'è: "‹ Finanze" sta in cima alla colonna dell'elenco. Un altro layout dedicato solo con una motivazione nella specifica del gruppo.
5. **Fogli dal basso:** restano fogli, larghezza massima 640 dp, scritta nel tema.
6. **Orientamento:** telefono solo in verticale; tablet in entrambi gli orientamenti; lo stato si conserva quando la finestra cambia. È un telefono il dispositivo con il lato corto del **display** (non della finestra) sotto i 600 dp: lo decide l'app all'avvio e a ogni cambio del display (pieghevole aperto o chiuso). Nessun blocco nel manifest, che fermerebbe anche i tablet fino ad Android 15.
7. **Golden test** in formato tablet solo per la barra laterale, l'hub e Movimenti + dettaglio.

## 6. Da definire

Niente per ora.
