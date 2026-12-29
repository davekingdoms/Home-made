# Notifiche push

Specifica delle notifiche: quali, con quali testi, come partono e che cosa fa l'app. La pagina delle scelte è I11 in [`impostazioni.md`](impostazioni.md); l'avviso della nuova versione in [`hub.md`](hub.md), sezione 7. Esempi inventati.

Stato: nel codice.

## 1. Regole

- **Mai a chi fa l'azione**, solo ai membri attivi. Solo in italiano. I promemoria e le medicine degli animali non sono un'azione: arrivano a tutti, anche a chi li ha scritti.
- **Testi:** i nuovi movimenti, il riassunto del mese e la nuova versione non dicono mai importi, banche, esercenti o nomi; la categoria sopra il solito dice solo il nome della categoria. Le notifiche su ciò che fanno gli altri membri dicono chi, l'esercente e la **propria** quota o l'importo; chi viene tolto da una spesa ne riceve solo la data. Quelle delle banche dicono il nome della banca, solo al proprietario; quelle degli animali il nome dell'animale e del promemoria, o della medicina con la dose.
- **Una per autore e tipo:** la prima modifica di un membro apre una finestra di **2 minuti**; alla fine l'altro riceve una notifica per ogni tipo, con il totale se sono più di una ("Anna ti ha aggiunto a 12 spese."). Si confronta com'era prima con com'è adesso: ciò che nel frattempo è stato annullato non si racconta. Chi modifica a sua volta la stessa cosa non riceve più la notifica: sa già com'è.
- **Solo le azioni di una persona:** sincronizzazioni, job e abbinamenti automatici non avvisano gli altri membri.
- **Un interruttore per gruppo, sull'account**, tutti accesi all'inizio: chiave `notifications.<gruppo>` di `user_settings.preferences`, `off` o `on` (assente = acceso). Il server non mette in coda quelle spente. Ogni gruppo è anche un **canale Android** con lo stesso nome, così ogni dispositivo lo silenzia da sé. Il gruppo `pets` "Animali" c'è, in I11 e tra i canali, solo con la funzione in sviluppo accesa.
- **Schermata di blocco:** visibilità privata; se la persona nasconde i contenuti sensibili, Android mostra solo il nome dell'app e "Nuova notifica".
- Una notifica non consegnata in **24 ore** si perde.

## 2. Quando

| Tipo (`kind`) | Gruppo | Quando | A chi |
|---|---|---|---|
| `new_movements` | `movements` "Nuovi movimenti" | dopo ogni giro programmato (8:30, 13:10 e 20:10 in Italia, [`sincronizzazione.md`](sincronizzazione.md), sezione 10) che ha portato movimenti: **una per giro e per persona**, con tutte le sue banche insieme | il proprietario dei conti |
| `app_release` | `updates` "Aggiornamenti dell'app" | quando `release.yml` ha mandato la versione al gruppo `casa` e, su `dev`, quando `distribute.yml` ha mandato una build di prova ai tester | chi ha un dispositivo con le notifiche attive |
| `share_added`, `share_removed`, `share_changed` | `shared` "Spese condivise" | un altro membro ti aggiunge a una spesa o a un'entrata, ti toglie (anche rendendola personale o eliminandola) o cambia la tua quota | il membro toccato |
| `expense_entered` | `shared` | un altro membro inserisce a mano una spesa pagata da te, anche senza una tua quota | chi ha pagato |
| `settlement_paid`, `settlement_received`, `settlement_changed`, `settlement_deleted`, `settlement_cancelled` | `settlements` "Conguagli e saldo iniziale" | pagamento segnato da chi paga o da chi riceve, modificato, eliminato; "Non è un conguaglio" se un movimento era collegato | l'altro dei due membri |
| `initial_balance_set`, `initial_balance_changed`, `initial_balance_none` | `settlements` | saldo iniziale inserito, corretto o tutto a zero | gli altri membri che partono con la casa |
| `piggy_bank_added` | `shared` | un altro membro ti aggiunge a un salvadanaio, nuovo o già esistente ([`riepilogo-saldi.md`](riepilogo-saldi.md), C4) | il membro aggiunto |
| `month_closed` | `month` "Riassunto del mese" | il 1°, dopo il giro del mattino, per il mese appena finito | i membri che nel mese hanno spese in "Personale" ([`analisi.md`](analisi.md)) |
| `spending_above` | `spending` "Categoria sopra il solito" | dopo il giro del mattino, quando la spesa del mese in una macrocategoria ha già superato la propria media | il membro, sui numeri di "Personale" |
| `pet_reminders` | `pets` "Animali" | alle 8:00 in Italia: il giorno del promemoria e i giorni prima scelti nel promemoria ([`animali.md`](animali.md), sezione 4). **Una al giorno per persona**, con tutti i promemoria insieme. Solo con la funzione in sviluppo accesa | tutti i membri |
| `pet_doses` | `pets` | all'ora di una dose che nessuno ha ancora segnato, se la medicina ha l'avviso acceso ([`animali.md`](animali.md), sezione 4). **Una per orario**, con tutte le medicine di quell'ora. Solo con la funzione in sviluppo accesa | tutti i membri |
| `consent_expiring`, `consent_expired` | `banks` "Banche" | dopo il giro del mattino: mancano 7 giorni o meno alla fine del consenso, o è finito (da non più di 7 giorni). Una volta ciascuna; un rinnovo ricomincia da capo | il proprietario |
| `member_joined`, `member_left`, `default_shares_changed`, `household_renamed` | `household` "Casa e membri" | ingresso, uscita, quote predefinite salvate, nome della casa | gli altri membri |
| `category_renamed`, `category_archived`, `category_merged`, `category_shared` e gli stessi con `tag_` | `categories` "Categorie e tag" | modifiche a categorie e tag condivisi, o resi condivisi | gli altri membri |

- **Nessuna notifica** per: categoria o tag nuovo o ripristinato, cambio di data o di categoria di una spesa, quota che passa da un movimento a un altro con lo stesso importo nella stessa operazione (per esempio dall'addebito al pagamento PayPal), movimento diviso in parti con la tua quota totale uguale, quote predefinite salvate di nuovo uguali, uscita da un salvadanaio, sincronizzazione non riuscita (avviso nell'hub).
- **Quota:** quella di tutto il movimento, anche se è diviso in più parti. Eliminare un movimento a mano condiviso avvisa come "tolto".
- **Saldo iniziale:** avvisa solo chi vede cambiare il proprio importo.
- **Categoria principale archiviata:** una notifica sola, senza le sue sottocategorie.
- **Categoria sopra il solito:** la media è quella dei mesi interi prima, fino a 6 e almeno 3, dalla propria data di inizio. Avvisa quando la spesa del mese fino a oggi la supera di almeno il **20%** e **20 €**: è già sopra la media del mese intero, non solo in anticipo. Solo le macrocategorie con spese in almeno 3 di quei mesi: un viaggio o una spesa una tantum non ha un solito. Un mese con soli resi non conta. **Una volta al mese per categoria**; più categorie lo stesso giorno in una notifica sola.
- **Nuovi movimenti:** contano i movimenti delle banche creati durante il giro (esito `ok` o `partial`), non le righe scartate né quelle già presenti. Non contano i movimenti con soli giroconti, che si abbinano da soli. Un aggiornamento a mano o la prima sincronizzazione di un collegamento non mandano niente.
- **Nuova versione:** solo se la build è la più alta tra quelle annunciate. Conta il numero di build, non la versione.

## 3. Testi

| Tipo | Titolo | Testo | Il tocco apre |
|---|---|---|---|
| `new_movements` | "5 nuovi movimenti" ("1 nuovo movimento") | "Tocca per classificarli." ("Tocca per classificarlo.") | Movimenti, vista "Da classificare" (`?view=inbox`) |
| `app_release` | "Nuova versione di Home-made" | "La versione 1.1.0 è pronta da installare." | la pagina di Firebase App Distribution, nel browser |
| `month_closed` | "Settembre è chiuso" | "Guarda quanto hai speso e in cosa." | G1, "Personale", su quel mese (`?month=2031-09&view=personal`) |
| `spending_above` | "Categoria sopra il solito" | "«Cibo» ha già superato la tua media mensile." · "«Cibo» e «Casa» hanno già superato la tua media mensile." · con più di tre "4 categorie hanno già superato la tua media mensile." | G1, "Personale", mese in corso (`?view=personal`) |
| `pet_reminders` | "Animali" | "Micia: Vaccino annuale, tra 3 giorni." ("domani", "oggi", con l'ora se c'è "oggi alle 10:30") · con più di uno "2 promemoria per oggi." · "2 promemoria nei prossimi giorni." · "1 promemoria per oggi, 2 nei prossimi giorni." | M2 dell'animale; M1 se sono più di uno; l'hub con la funzione spenta |
| `pet_doses` | "Animali" | "Micia: Sciroppo Finto, 5 ml, alle 08:00." · con più di una "2 medicine da dare alle 08:00." | M1; l'hub con la funzione spenta |

Quelle su ciò che fanno gli altri (titolo: "Spese condivise", "Conguagli", "Saldo iniziale", "Banche", "Casa e membri", "Categorie", "Tag", "Salvadanai"):

| Tipo | Testo | Con più di una | Il tocco apre |
|---|---|---|---|
| `share_added` | "Anna ti ha aggiunto a una spesa: Bar Finto, tua quota 12,00 €" | "Anna ti ha aggiunto a 12 spese." | E1; D1 se sono più di una |
| `share_removed` | "Anna ti ha tolto da una spesa del 18 nov." | "Anna ti ha tolto da 3 spese." | D1 |
| `share_changed` | "Anna ha cambiato la tua quota di Bar Finto: ora 9,00 €" | "Anna ha cambiato la tua quota di 3 spese." | E1; D1 |
| `expense_entered` | "Anna ha inserito una tua spesa: Tende Finte, 58,00 €" | "Anna ha inserito 3 tue spese." | E1; D1 |
| `piggy_bank_added` | "Anna ti ha aggiunto al salvadanaio «Vacanze»." | "Anna ti ha aggiunto a 2 salvadanai." | C4.1; C4 |
| `settlement_paid` | "Anna ha segnato un pagamento a te: 50,00 €" | "Anna ha segnato 2 pagamenti a te." | C2 |
| `settlement_received` | "Anna ha segnato come ricevuto il tuo pagamento di 50,00 €" | "Anna ha segnato come ricevuti 2 tuoi pagamenti." | C2 |
| `settlement_changed` | "Anna ha modificato il pagamento del 3 gen: ora 45,00 €" (con la data nuova, se cambia: ", 5 gen") | "Anna ha modificato 2 pagamenti tra voi." | C2 |
| `settlement_deleted` | "Anna ha eliminato il pagamento di 50,00 € del 3 gen." | "Anna ha eliminato 2 pagamenti tra voi." | C2 |
| `settlement_cancelled` | "Anna ha indicato che il pagamento di 20,00 € del 3 gen non era un conguaglio. Classificalo di nuovo." (l'ultima frase solo se c'è un tuo movimento) | "Anna ha indicato che 2 pagamenti non erano conguagli." | E1; C2 |
| `initial_balance_set` | "Anna ha inserito il saldo iniziale: il tuo è −15,00 €" | | C2 |
| `initial_balance_changed` | "Anna ha corretto il saldo iniziale: il tuo ora è −10,00 €" | | C2 |
| `initial_balance_none` | "Anna ha indicato che non c'è nessun saldo da riportare." | | C2 |
| `consent_expiring` | "Il consenso di Banca Finta scade tra 7 giorni. Rinnovalo per continuare a ricevere i movimenti." ("domani", "oggi") | | H1 |
| `consent_expired` | "Il consenso di Banca Finta è scaduto: i movimenti non arrivano più." | | H1 |
| `member_joined` | "Carla ora fa parte della casa. Le quote predefinite sono uguali per tutti." | | I5 |
| `member_left` | "Carla ha lasciato la casa." | | I4 |
| `default_shares_changed` | "Anna ha cambiato le quote predefinite dal 1° feb." | senza la data | I5 |
| `household_renamed` | "Anna ha rinominato la casa in «Casa nuova»." | | I4 |
| `category_*` | "Anna ha rinominato «Cinema» in «Film»." · "Anna ha archiviato «Film»." · "Anna ha unito «Film» in «Svago»." · "Anna ha reso condivisa «Film»." | "Anna ha rinominato 3 categorie." e simili | I6 |
| `tag_*` | gli stessi, con "il tag" ("Anna ha reso condiviso il tag «mare».") | "Anna ha rinominato 3 tag." e simili | I7 |

Per un'entrata: "a un'entrata", "una tua entrata", "3 entrate"; spese ed entrate insieme: "3 movimenti". Senza esercente il testo salta solo quello.

## 4. Server

- **`notification_changes`:** ciò che un membro ha cambiato negli ultimi minuti: argomento, oggetto, chi deve saperlo, chi l'ha fatto e com'era prima. La scrivono i trigger sulle tabelle, quindi vale da qualunque schermata o funzione. Ogni minuto il job `notify-changes` (`notify_household_changes()`) prende le modifiche che hanno 2 minuti, le confronta con lo stato di adesso e mette in coda le notifiche. L'app non la legge.
- **`notify_bank_consents()`:** job `notify-consents`, 25 minuti dopo il giro del mattino.
- **`notify_analysis(today)`:** job `notify-analysis`, insieme ai consensi, con la data italiana: mese chiuso e categorie sopra il solito, con le righe di `analysis_lines` ([`schema.md`](schema.md), sezione 10).
- **`notify_pet_reminders(today)`:** job `notify-pets`, alle 8:00 in Italia, solo per le case con la funzione accesa (`development_features`). Un promemoria scaduto non avvisa più.
- **`notify_pet_doses(moment)`:** job `notify-pet-doses`, ogni minuto, con l'ora italiana e per le stesse case: le dosi la cui ora è arrivata negli ultimi 10 minuti. `claim_notifications()` non manda più quelle in coda da oltre mezz'ora, né quelle con tutte le medicine già date.

- **`notifications`:** la coda, una riga per notifica e persona: `kind`, `data` (solo ciò che serve al testo), `status` (`pending`, `sent`, `no_device`, `failed`), tentativi. L'app non la legge. Si tiene 30 giorni.
- **`app_releases`:** `build` (numero di build di Android), `name` ("1.1.0"), `url`, `released_at`. La scrive `release.yml` dopo la distribuzione e, su `dev`, `distribute.yml` con la build nel nome ("1.1.0 (66)"), perché più build di prova hanno la stessa versione; la leggono tutti gli utenti con l'accesso. Un errore lì è un avviso nel log, non ferma il rilascio.
- **Job** (`pg_cron`, come quelli delle banche): `notify-movements-morning` e `notify-movements` 5, 15 e 25 minuti dopo ogni giro (`notify_new_movements()`): finché un'altra banca della stessa persona si sta sincronizzando (al più 20 minuti) si aspetta, così la notifica resta una; `notify-pending` ogni 10 minuti, se c'è qualcosa da mandare; `notify-cleanup` ogni domenica; `notify-cleanup-runs` ogni notte, che toglie lo storico dei job più vecchio di 7 giorni.
- **`sync_runs.notified_at`:** il giro già contato; ogni esecuzione conta una volta sola, e quelle iniziate più di un'ora prima non contano più.
- **Edge Function `notify`** (`POST` senza parametri): dai job con `x-sync-secret`, o con una chiave segreta in `apikey`; altrimenti `401`. Risponde subito (`202`) e invia dopo, come `eb-sync`. `claim_notifications()` prenota per 5 minuti le notifiche in attesa con i dispositivi di ogni persona; `finish_notification()` le chiude. Riuscita se arriva ad almeno un dispositivo; se nessuno può per ora, resta in coda: al più 5 tentativi, sempre più distanti, e 24 ore. Un dispositivo che Firebase non conosce più (`UNREGISTERED`) perde il suo indirizzo.
- **Firebase Cloud Messaging, HTTP v1:** token OAuth dall'account di servizio nel secret `FCM_SERVICE_ACCOUNT` (JSON, solo il ruolo di invio), un messaggio per dispositivo con il **Firebase Installation ID** (`fid`). Su un dispositivo spento vale un giorno, l'avviso di una dose 2 ore. Senza il secret, o se Google rifiuta l'accesso, la coda resta com'è e nessun tentativo si consuma (`fcm_not_configured`, `fcm_sign_in_failed`).
- Nei log solo passi, codici e conteggi: mai testi, indirizzi né account.

## 5. App

- **Configurazione:** gli identificativi pubblici del progetto Firebase vengono da `private/google-services.json` (nei workflow dal secret `GOOGLE_SERVICES_JSON_BASE64`) e diventano risorse della build in `build.gradle.kts`. Senza il file l'app funziona senza notifiche.
- **Permesso** (Android 13 e successivi): si chiede da solo **una volta**, la prima volta che si arriva all'hub sbloccato; poi solo da I11.
- **Indirizzo del dispositivo:** con il permesso l'app si registra e salva l'indirizzo in `devices.fcm_token` con `set_device_token(device_id, token)`; senza permesso lo toglie. Si ricontrolla a ogni avvio e al ritorno in primo piano. Un indirizzo sta su un dispositivo solo. "Esci" cancella la riga del dispositivo e la registrazione; senza rete la registrazione si chiude al primo avvio o ritorno in primo piano con la rete.
- **Tocco:** un percorso dell'app passa dal router, che apre prima gli eventuali passi mancanti; lo sblocco copre tutto come sempre. Un indirizzo `https` si apre nel browser. Il resto si ignora.
- **Canale "Animali":** l'app lo crea quando legge che la funzione in sviluppo è accesa e lo toglie quando è spenta o si esce dall'account; su un dispositivo che non l'ha ancora letta la notifica usa il canale "Aggiornamenti dell'app".
- **App aperta:** Android non mostra la notifica; l'app rilegge i numeri dell'hub, le finanze e la versione.

## 6. Criteri di accettazione

1. Un giro con 3 movimenti su due banche di Anna e nessuno di Bruno: una notifica ad Anna, "3 nuovi movimenti".
2. "Nuovi movimenti" spento su un dispositivo: niente su nessun dispositivo di quell'account.
3. Dopo un aggiornamento a mano: nessuna notifica.
4. Dispositivo spento per due giorni: nessuna notifica vecchia alla riaccensione.
5. "Esci": sul dispositivo non arriva più niente.
6. Anna classifica 12 spese "Con tutti" in un minuto: Bruno riceve una notifica, "Anna ti ha aggiunto a 12 spese.".
7. Anna aggiunge Bruno a una spesa e lo toglie subito: nessuna notifica.
8. Anna spende di solito 100 € al mese in Cibo; il 20 maggio è a 120 €: una notifica ad Anna, nessuna il giorno dopo.
9. Il 1° ottobre: "Settembre è chiuso" a chi ha spese in settembre; il tocco apre Analisi su settembre.
10. Il consenso di Anna scade tra 7 giorni: una notifica ad Anna la mattina, nessuna a Bruno e nessuna il giorno dopo.
11. Il vaccino di Micia è il 13 maggio, avviso 3 giorni prima: una notifica ad Anna e una a Bruno il 10 e il 13, nessuna negli altri giorni. Funzione spenta: nessuna.
