# Impostazioni (I1–I13)

Specifica delle Impostazioni, aperte dall'avatar dell'hub. Rotte e tasto indietro in [`navigazione.md`](navigazione.md); stile in [`stile.md`](stile.md). Esempi inventati: membri Anna, Bruno e Carla, "Casa Esempio".

Stato: nel codice I1, I2 (senza "Elimina account"), I3 con I3.1, I4 (senza "Lascia la casa") con I4.1, I5, I6, I7, I8, I9, I11, I12 e I13. Le altre sezioni sono riassunte in fondo e si specificano con le loro pull request.

## 0. Regole comuni

- **Struttura:** I1 è un elenco in tre gruppi, **App**, **Casa** e **Finanze**. Ogni pagina è un elenco di card con righe a due livelli (titolo e sottotitolo); le scelte si fanno con un dialogo o un foglio dal basso. Le azioni frequenti restano dove servono (classificazione, conti, saldi).
- **Una riga compare quando la sua pagina esiste:** I1 non apre segnaposto. L'interruttore delle entrate arriva con la sua iterazione.
- **Membri:** nessun ruolo; ogni azione della casa la può fare qualunque membro. Con un membro le pagine sono le stesse, tranne Quote predefinite, che non c'è.
- **Tablet:** layout del telefono centrato, larghezza massima 640 dp (`ContentColumn`).
- **Offline:** le pagine si leggono; le modifiche che vanno al server falliscono con "Serve la connessione"; quelle del dispositivo (I9) funzionano.
- **Preferenze:** sull'account (`user_settings.preferences`) palette, tema, sezioni ed etichette dell'hub, notifiche; sul dispositivo (`shared_preferences`, mai sul server) il tempo del blocco automatico e la scelta delle app recenti. "Esci" non cancella i valori del dispositivo; "Elimina account demo" sì.

## I1 — Impostazioni

Barra "Impostazioni" con l'indietro (torna all'hub). Tre gruppi con un titolo e una card ciascuno; ogni riga ha icona, titolo, sottotitolo e freccia, e apre la sua pagina sopra I1 (l'indietro torna a I1).

| Gruppo | Riga | Sottotitolo | Apre |
|---|---|---|---|
| App | foto e nome dell'account | email dell'account Google | I2 |
| App | Aspetto | "Teal · Automatico · Icone" (palette, tema, etichette della casa, cielo) | I3 |
| App | Sicurezza | "Blocco dopo 15 minuti", "Blocco dopo 1 minuto", "Blocco subito"; "Nessun blocco schermo" sul dispositivo senza blocco | I9 |
| App | Notifiche | "Tutte attive", "1 spenta", "2 spente"; "Bloccate da Android" senza il permesso | I11 |
| App | Info | "Versione 1.0.0" | I12 |
| Casa | Casa e membri | "Casa Esempio · 2 membri" ("1 membro") | I4 |
| Finanze | Quote predefinite (solo con due membri o più) | "50% · 50%": l'ultima versione, per i membri attivi, il proprio per primo | I5 |
| Finanze | Conti collegati | le banche collegate, separate da virgole, o "Nessuna banca collegata" | H1, con la sua sezione |
| Finanze | PayPal | "paypal.me/AnnaEsempio" o "Nessun PayPal.Me" | I13 |
| Finanze | Categorie | "Condivise e personali" | I6 |
| Finanze | Tag | "Condivisi e personali" | I7 |
| Finanze | Rubrica | "Persone esterne per anticipi e debiti" | I8 |

- Nome, foto, nome della casa e numero dei membri sono quelli che legge l'hub; le quote quelle della cache delle Finanze; se I1 si apre prima che l'hub li abbia mai letti, li legge I1. Banche e PayPal.Me si leggono a ogni apertura; senza risposta la riga resta senza sottotitolo.
- Nella build `dev` in fondo ci sono il gruppo "In sviluppo" e il link all'indice delle schermate.

### In sviluppo (solo build `dev`)

Le funzioni che si stanno costruendo, un interruttore ciascuna, **spente all'inizio**. Oggi: **Animali** · "Vaccini, visite e promemoria" ([`animali.md`](animali.md), sezione 4).

- **Spenta, non se ne vede niente** da nessuna parte dell'app: né sezione, né righe, né rotte, né avvisi. Tutto ciò che appartiene alla funzione chiede prima a `developmentFeaturesProvider`.
- **Vale per tutti i membri della casa:** se uno la accende o la spegne, cambia per tutti (`development_features`, [`schema.md`](schema.md), sezione 3). Si rilegge quando l'hub torna in vista e quando si apre I1; senza rete resta com'era all'ultima lettura di quell'account sul dispositivo.
- **Nella build `prod`** il gruppo non c'è, le funzioni sono sempre spente e il server non si legge.
- Il cambio si vede subito; se non si salva, l'interruttore torna com'era, con "Serve la connessione" o "Modifica non salvata. Riprova.".
- Una funzione pronta per tutti esce dall'elenco e il suo interruttore sparisce.
- Nota: "Solo in questa app di prova. Valgono per tutti i membri della casa: una funzione spenta non la vede nessuno."

## I2 — Account

- **Foto** grande al centro sul biscotto, con sotto **"Cambia"**: il tocco sulla foto o su "Cambia" apre il foglio **"Foto del profilo"**, con la spunta sulla scelta attuale:
  - **"Foto di Google"** ("Dall'account Google"), solo se l'account ne ha una;
  - **"Foto tua"** ("Scegli una foto dal dispositivo"): il selettore di foto del sistema, che dà all'app solo la foto scelta (nessun permesso), poi **"Ritaglia"**;
  - **"Iniziale"** ("La prima lettera del tuo nome").
- La scelta si salva subito in `profiles` ([`schema.md`](schema.md)); poi l'hub la rilegge. Esito: "Foto salvata"; senza rete "Serve la connessione"; altro errore "Foto non salvata. Riprova."; un file che non si apre "Questa foto non si può aprire.". Il cambio non manda notifiche.
- **"Ritaglia"**, a tutto schermo e senza rotta (senza la foto appena scelta non c'è niente da mostrare): la foto sotto un cerchio, "Sposta e ingrandisci con due dita." (fino a 5 volte; il cerchio resta sempre dentro la foto; con il lettore di schermo si ingrandisce e si riduce come un cursore), "Annulla" e **"Usa la foto"**. Si carica solo il quadrato attorno al cerchio, JPEG di 512 × 512 senza i dati del file originale (luogo, data, dispositivo).
- La foto si vede nell'hub, in I1, I2 e I4 e nel foglio del conguaglio (C5); altrove l'iniziale. Se non si carica, l'iniziale.
- Card con **Nome** e **Email**:
  - **Nome:** sottotitolo il nome attuale, icona della matita; apre il dialogo "Nome" con il campo (1–80 caratteri, spazi ai lati tolti, aiuto "Gli altri membri della casa ti vedono con questo nome."), "Annulla" e "Salva". Vuoto: "Scrivi un nome.". Il nome va in `profiles.display_name` (policy del proprietario); poi l'hub lo rilegge. Esito: "Nome salvato"; senza rete "Serve la connessione"; altro errore "Nome non salvato. Riprova.".
  - **Email:** sola lettura, "anna@esempio.test · Accesso con Google". Nessun cambio di password: l'accesso è solo con Google.
- Nota sotto la card: "Gli altri membri della casa ti vedono con questo nome e questa foto."
- **"Esci"**, tasto contornato rosso con l'icona, con la conferma di [`accesso.md`](accesso.md) (sezione 1). Un account demo ha anche "Elimina account demo" (sezione 12).
- Il cambio del nome non manda notifiche agli altri membri.
- **In arrivo:** "Elimina account" in fondo, tasto di testo rosso (con l'uscita dalla casa); cancellerà anche i file della foto.

## I4 — Casa e membri

Si legge dal server a ogni apertura (casa, membri attivi con il profilo, inviti aperti); intanto resta l'ultima lettura. Senza nessuna lettura: "Serve la connessione" (o "Non è stato possibile leggere la casa.") con "Riprova". Con l'ultima lettura fallita per la rete, "Nome della casa" e "Invita un membro" sono disattivati con "Serve la connessione".

- **Card della casa:**
  - **Nome della casa:** sottotitolo il nome, icona della matita; dialogo "Nome della casa" (1–80 caratteri, spazi ai lati tolti, aiuto "Lo vedono tutti i membri della casa.", vuoto "Scrivi un nome.", "Annulla" e "Salva"). Qualunque membro attivo lo cambia (`households.name`, permesso sulla colonna); poi l'hub lo rilegge. Esito "Nome della casa salvato"; senza rete "Serve la connessione"; altro errore "Nome non salvato. Riprova.". Agli altri membri arriva una notifica ([`notifiche.md`](notifiche.md)).
  - **Data di inizio:** "1° marzo 2031", sola lettura, con la nota "La data di inizio non si può cambiare.".
  - **Animali di casa** (dalla 12.4a): "Nessuno", "1 animale" o "N animali"; apre I4.1 ([`animali.md`](animali.md), sezione 2).
- **Membri** (titolo del gruppo): i membri attivi, il proprio per primo e poi in ordine d'ingresso, con la foto (o l'iniziale), il nome ("Anna (tu)") e "Nella casa dal 1° mar" (data di inizio del membro; con l'anno se non è quello corrente). Nessun ruolo, nessuna azione sugli altri membri.
- **"Invita un membro"**, ultima riga della card dei membri, nel colore primario: apre A9 sopra I4; al ritorno I4 si rilegge. Con membri attivi e inviti aperti a 8 è disattivato con "La casa è piena: 8 posti, inviti compresi.".
- **Inviti aperti** (solo se ce ne sono): le stesse righe di A9 (etichetta o "Invito senza nome", "Scade il …", ⋮ con il foglio e la conferma di "Annulla invito", [`accesso.md`](accesso.md), sezione 7); dopo l'annullamento I4 si rilegge.
- **In arrivo:** "Lascia la casa" (con l'eliminazione dell'account).

## I5 — Quote predefinite

Solo con due membri o più (con uno la riga di I1 non c'è). Si legge dalla cache delle Finanze (membri, versioni delle quote predefinite, data di inizio della casa), quindi si apre anche senza rete; il salvataggio serve la connessione.

- **"Quota di ciascuno"** con il tasto tonale **"Uguali"**; card con i membri attivi (il proprio per primo, "Anna (tu)") e un campo per la quota in percentuale, con una cifra decimale ("50,0", virgola o punto), da 0 a 100. All'apertura i campi hanno l'ultima versione, convertita in percentuali con i resti più grandi; pesi tutti uguali si mostrano come "Uguali" ("33,3" ciascuno con tre membri).
- **Somma:** "Salva" è attivo solo con la somma a 100,0 (o dopo "Uguali"); altrimenti sotto la card "La somma deve fare 100%: ora 105,0%." (con un campo non valido: "Scrivi una percentuale da 0 a 100.").
- **"Valide dal":** predefinito oggi; il calendario va da oggi indietro fino all'inizio dell'ultima versione, mai prima della data di inizio della casa e mai nel futuro; aiuto "Da oggi indietro fino al 1° marzo.". Se quel primo giorno è dopo oggi (la casa non è iniziata) la data è fissa su di esso, con il lucchetto e "Prima dell'inizio della casa valgono dalla data di inizio.". L'intervallo lo controlla l'app: `set_default_shares` accetta qualunque data.
- Nota: "Valgono per le spese da classificare con data da quel giorno; quelle già classificate non cambiano."
- **Salvataggio** con `set_default_shares(valid_from, weights)`: le percentuali sono i pesi ("60.5"), senza i membri a 0; dopo "Uguali" peso 1 per ciascuno. Una versione nello stesso giorno sostituisce quella che c'era. Esito "Quote salvate" e ritorno a I1; senza rete "Serve la connessione"; altro errore "Quote non salvate. Riprova.". Agli altri membri arriva una notifica ([`notifiche.md`](notifiche.md)).
- **Storico**, sola lettura: le versioni dalla più recente, "Dal 1° mar · 50% · 50%" con i membri ("Tu, Bruno"; chi è uscito "Ex membro").

## I6 — Categorie

Le categorie della casa e le proprie personali ([`categorie.md`](categorie.md), sezione 2). L'elenco viene dalla cache delle finanze e si rilegge a ogni apertura; ogni modifica vuole la rete: offline "Nuova categoria" e le azioni sono disattivate con "Serve la connessione". Uguale con uno o più membri.

- **Schede "Spese" ed "Entrate".** Nelle Spese ogni macro ha icona, nome, "12 sottocategorie" e la freccia: il tocco la apre, il ⋮ apre le sue azioni. Una macro senza sottocategorie si comporta come una categoria. Le Entrate sono su un livello.
- **Etichette** a destra: "730", "Personale", "di sistema".
- **"Nuova categoria"**, ultima riga: il modulo di E2 ([`dettaglio.md`](dettaglio.md)). Per un'entrata solo il nome: è su un livello e sempre condivisa.
- Tocco su una categoria → foglio con le azioni:
  - **Detraibile 730** (interruttore in cima, "Vale per le nuove classificazioni."): solo sulle spese condivise che prendono righe; cambia `deductible_730_default` e il foglio resta aperto;
  - **Rinomina** (1–60 caratteri): vale anche sui movimenti passati;
  - **Sposta:** solo sottocategorie, verso un'altra macro dello stesso tipo;
  - **Unisci in…:** l'elenco di E2, senza "Nuova categoria", la categoria stessa, quelle di sistema e le macro con sottocategorie; per una condivisa solo le condivise. Poi la conferma: i movimenti passano a quella scelta, l'altra si archivia e non si separano più;
  - **Rendi condivisa:** solo le personali. Se nella stessa macro c'è già una condivisa con quel nome, l'app propone di unirle o di rinominare la propria, che diventa condivisa con il nome nuovo;
  - **Archivia:** una macro archivia anche le sue sottocategorie, con la conferma "Archiviare «Casa»?" ("Si archiviano anche le sue 12 sottocategorie. Spariscono dalle scelte e restano sui movimenti passati. Puoi ripristinarle dalle Archiviate."). "Varie" non si archivia: "Contiene Differenza di cassa".
- Sul ⋮ di una macro con sottocategorie: solo Rinomina e Archivia.
- **Differenza di cassa:** solo la nota "Categoria di sistema: non si rinomina, non si sposta, non si unisce e non si archivia.".
- **Archiviate**, in fondo, se ce ne sono: con la macro e, se unita, "unita a Ristoranti"; unica azione **Ripristina**. Una macro riporta le sottocategorie archiviate con lei; una sottocategoria riporta anche la sua macro. Una categoria unita torna vuota.
- Un nome già usato: "Esiste già una categoria condivisa con questo nome".
- Rinominare, archiviare, unire e rendere condivisa una voce condivisa manda una notifica agli altri membri ([`notifiche.md`](notifiche.md)).

## I7 — Tag

Come I6, senza macro.

- **Condivisi** (se ce ne sono), **Personali** e **Archiviati** (se ce ne sono), in ordine alfabetico. Nota: "I tag condivisi li vedono tutti i membri; i personali solo tu."
- **"Nuovo tag"**, ultima riga dei Personali: crea un tag personale ("Personale: lo vedi solo tu. Puoi renderlo condiviso dopo.").
- Azioni: **Rinomina**, **Unisci in…** (un condiviso solo in un condiviso, con la conferma), **Rendi condiviso** (personali; con un nome già usato: unisci o rinomina), **Archivia** e **Ripristina**.

## I8 — Rubrica

Le persone esterne alla casa per gli anticipi ([`dettaglio.md`](dettaglio.md), E4) e per le spese che hanno pagato loro ([`debiti.md`](debiti.md)). È **personale**: la vede solo il proprietario (`contacts`). L'elenco viene dalla cache delle finanze; ogni modifica vuole la rete (offline righe disattivate e "Serve la connessione").

- **Persone**, in ordine alfabetico, e in fondo **"Nuova persona"** (dialogo con il nome, "Solo nella tua rubrica."); vuota: "La rubrica è vuota.". **Archiviate**, se ce ne sono. Nota: "La rubrica è solo tua: serve per gli anticipi a persone esterne alla casa e per le spese che hanno pagato loro per te."
- Tocco su una persona → foglio con le azioni:
  - **Rinomina:** cambia anche il nome copiato sui suoi anticipi, quello che leggono gli altri membri;
  - **Unisci doppioni** (con almeno due persone attive): si sceglie chi resta, poi la conferma; anticipi, debiti e pareggi (`move_debts`) passano a chi resta, con il suo nome, e l'altra si archivia. Per spostarne uno solo si cambia la persona dal movimento;
  - **Archivia:** non compare più in E4 né in "Pagato da"; i suoi anticipi e debiti restano in Saldi. **Ripristina** la riporta.
- Una persona non si elimina.

## I9 — Sicurezza

Valori del dispositivo. Card con tre righe e una nota.

- **Sblocco:** "Con l'impronta o il blocco schermo del dispositivo. Sempre attivo." Sola lettura: lo sblocco non si disattiva.
- **Blocco automatico:** sottotitolo la scelta; apre il dialogo "Blocco automatico" con "Quanto tempo dopo aver lasciato l'app chiedere lo sblocco.", le scelte **Subito**, **Dopo 1 minuto**, **Dopo 5 minuti**, **Dopo 15 minuti** (predefinito), "Annulla" e "OK". Vale subito e si salva sul dispositivo (`security.lockAfter`, in secondi; un valore che non è una scelta vale come il predefinito). Il tempo conta solo con l'app nascosta e il dispositivo acceso (orologio monotono), come in [`accesso.md`](accesso.md), sezione 2.
- **Nascondi il contenuto tra le app recenti** (interruttore, acceso all'inizio): "La miniatura resta coperta. Gli screenshot si possono fare." Con `setRecentsScreenshotEnabled(false)` di Android 13 e successivi; l'app si copre già all'avvio dell'attività e Dart applica la scelta "spento" salvata (`security.hideRecents`). Sotto Android 13 la riga non c'è (`FLAG_SECURE` bloccherebbe gli screenshot).
- **Dispositivo senza blocco schermo:** in cima la card "Il dispositivo non ha un blocco schermo" con **"Attiva"** (impostazioni di sicurezza di Android); "Blocco automatico" disattivato con "Serve un blocco schermo". Al ritorno nell'app lo stato si rilegge.
- Nota: "Queste scelte valgono solo su questo dispositivo. Il tempo del blocco conta solo mentre il dispositivo è acceso."

## I11 — Notifiche

Quali notifiche ricevere ([`notifiche.md`](notifiche.md)). Valori dell'account: valgono su tutti i suoi dispositivi.

- **Un interruttore per gruppo**, tutti accesi all'inizio, in quest'ordine:
  - **Nuovi movimenti** · "Quando gli aggiornamenti automatici ne trovano"
  - **Spese condivise** · "Quando ti aggiungono, ti tolgono o cambiano la tua quota"
  - **Riassunto del mese** · "Il 1°, quando il mese è chiuso"
  - **Categoria sopra il solito** · "Al massimo una volta al mese per categoria"
  - **Conguagli e saldo iniziale** · "Pagamenti segnati, ricevuti, modificati o eliminati"
  - **Banche** · "Consenso in scadenza o scaduto"
  - **Casa e membri** · "Ingressi, uscite, quote predefinite e nome della casa"
  - **Categorie e tag** · "Modifiche a quelli condivisi"
  - **Animali** · "Vaccini, visite e promemoria in arrivo", solo con la funzione in sviluppo accesa (I1); spenta non conta neanche nel sottotitolo di I1
  - **Aggiornamenti dell'app** · "Quando c'è una versione da installare"
- **Senza il permesso di Android**, in cima la riga "Android blocca le notifiche" ("Tocca per consentirle."): apre la richiesta di Android o, se non si può più chiedere, le sue impostazioni. Al ritorno nell'app lo stato si rilegge. Gli interruttori restano attivi: sono dell'account.
- Note: "Valgono su tutti i tuoi dispositivi. Non ricevi mai notifiche per le tue azioni. Sulla schermata di blocco Android può mostrare solo «Nuova notifica», se nelle sue impostazioni nascondi i contenuti sensibili." e "Su questo dispositivo puoi silenziarle anche dalle impostazioni di Android."

## I12 — Info

- **Versione:** il nome della versione dell'app installata ("1.0.0"; nella build `dev` "1.0.0 · dev"), letto da Android.
- **Novità** (I12.1): "Cosa è cambiato, versione per versione"; apre l'elenco di tutte le novità ([`novita.md`](novita.md)).
- **Informativa privacy:** "Letta il 2 mar 2031 · versione p2" (da `user_settings`); apre la pagina dell'informativa su Pages nel browser.
- **Licenze:** "Carattere, nomi delle città, meteo e librerie"; apre la pagina delle licenze di Flutter (`LicenseRegistry`): SIL Open Font License di Google Sans Flex, GeoNames (CC BY 4.0), MET Norway (CC BY 4.0: "Dati meteo: MET Norway (api.met.no), Locationforecast 2.0.", con il link alla licenza) e le librerie.
- Nota: "Licenze: SIL Open Font License (Google Sans Flex), GeoNames (CC BY 4.0), MET Norway (CC BY 4.0) e le librerie dell'app."

## I3 — Aspetto e I13 — PayPal

Già nel codice: I3 in [`hub.md`](hub.md) (Aspetto: anteprima, palette, tema, etichette della casa, cielo; Posizione I3.1); I13 in [`riepilogo-saldi.md`](riepilogo-saldi.md) e [`conti.md`](conti.md) (PayPal.Me, email PayPal, "Addebiti su").

## In arrivo

- **"Lascia la casa"** in I4, con l'eliminazione dell'account.
- **Interruttore "Mostra le mie entrate agli altri membri"** in I1, con Analisi.
