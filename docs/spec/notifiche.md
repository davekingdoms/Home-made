# Notifiche push

Specifica delle notifiche: quali, con quali testi, come partono e che cosa fa l'app. La pagina delle scelte è I11 in [`impostazioni.md`](impostazioni.md); l'avviso della nuova versione in [`hub.md`](hub.md), sezione 7. Esempi inventati.

Stato: nel codice i nuovi movimenti e la nuova versione. In arrivo, con lo stesso meccanismo: spese condivise e salvadanai, conguagli e saldo iniziale, banche, casa e membri, categorie e tag.

## 1. Regole

- **Mai a chi fa l'azione**, solo ai membri attivi. Solo in italiano.
- **Nessun importo, banca, esercente o nome** nei testi di questi due gruppi.
- **Un interruttore per gruppo, sull'account**, tutti accesi all'inizio: chiave `notifications.<gruppo>` di `user_settings.preferences`, `off` o `on` (assente = acceso). Il server non mette in coda quelle spente. Ogni gruppo è anche un **canale Android** con lo stesso nome, così ogni dispositivo lo silenzia da sé.
- **Schermata di blocco:** visibilità privata; se la persona nasconde i contenuti sensibili, Android mostra solo il nome dell'app e "Nuova notifica".
- Una notifica non consegnata in **24 ore** si perde.

## 2. Quando

| Tipo (`kind`) | Gruppo | Quando | A chi |
|---|---|---|---|
| `new_movements` | `movements` "Nuovi movimenti" | dopo ogni giro programmato (8:30, 13:10 e 20:10 in Italia, [`sincronizzazione.md`](sincronizzazione.md), sezione 10) che ha portato movimenti: **una per giro e per persona**, con tutte le sue banche insieme | il proprietario dei conti |
| `app_release` | `updates` "Aggiornamenti dell'app" | quando `release.yml` ha mandato la versione al gruppo `casa` | chi ha un dispositivo con le notifiche attive |

- **Nuovi movimenti:** contano i movimenti delle banche creati durante il giro (esito `ok` o `partial`), non le righe scartate né quelle già presenti. Non contano i movimenti con soli giroconti, che si abbinano da soli. Un aggiornamento a mano o la prima sincronizzazione di un collegamento non mandano niente.
- **Nuova versione:** solo se la build è la più alta tra quelle annunciate.

## 3. Testi

| Tipo | Titolo | Testo | Il tocco apre |
|---|---|---|---|
| `new_movements` | "5 nuovi movimenti" ("1 nuovo movimento") | "Tocca per classificarli." ("Tocca per classificarlo.") | Movimenti, vista "Da classificare" |
| `app_release` | "Nuova versione di Home-made" | "La versione 1.1.0 è pronta da installare." | la pagina di Firebase App Distribution, nel browser |

## 4. Server

- **`notifications`:** la coda, una riga per notifica e persona: `kind`, `data` (solo ciò che serve al testo: `count`, oppure `version` e `url`), `status` (`pending`, `sent`, `no_device`, `failed`), tentativi. L'app non la legge. Si tiene 30 giorni.
- **`app_releases`:** `build` (numero di build di Android), `name` ("1.1.0"), `url`, `released_at`. La scrive `release.yml` dopo la distribuzione; la leggono tutti gli utenti con l'accesso. Un errore lì è un avviso nel log, non ferma il rilascio.
- **Job** (`pg_cron`, come quelli delle banche): `notify-movements-morning` e `notify-movements` 5, 15 e 25 minuti dopo ogni giro (`notify_new_movements()`): finché un'altra banca della stessa persona si sta sincronizzando (al più 20 minuti) si aspetta, così la notifica resta una; `notify-pending` ogni 10 minuti, se c'è qualcosa da mandare; `notify-cleanup` ogni domenica.
- **`sync_runs.notified_at`:** il giro già contato; ogni esecuzione conta una volta sola, e quelle iniziate più di un'ora prima non contano più.
- **Edge Function `notify`** (`POST` senza parametri): dai job con `x-sync-secret`, o con una chiave segreta in `apikey`; altrimenti `401`. Risponde subito (`202`) e invia dopo, come `eb-sync`. `claim_notifications()` prenota per 5 minuti le notifiche in attesa con i dispositivi di ogni persona; `finish_notification()` le chiude. Riuscita se arriva ad almeno un dispositivo; se nessuno può per ora, resta in coda: al più 5 tentativi, sempre più distanti, e 24 ore. Un dispositivo che Firebase non conosce più (`UNREGISTERED`) perde il suo indirizzo.
- **Firebase Cloud Messaging, HTTP v1:** token OAuth dall'account di servizio nel secret `FCM_SERVICE_ACCOUNT` (JSON, solo il ruolo di invio), un messaggio per dispositivo con il **Firebase Installation ID** (`fid`). Senza il secret, o se Google rifiuta l'accesso, la coda resta com'è e nessun tentativo si consuma (`fcm_not_configured`, `fcm_sign_in_failed`).
- Nei log solo passi, codici e conteggi: mai testi, indirizzi né account.

## 5. App

- **Configurazione:** gli identificativi pubblici del progetto Firebase vengono da `private/google-services.json` (nei workflow dal secret `GOOGLE_SERVICES_JSON_BASE64`) e diventano risorse della build in `build.gradle.kts`. Senza il file l'app funziona senza notifiche.
- **Permesso** (Android 13 e successivi): si chiede da solo **una volta**, la prima volta che si arriva all'hub sbloccato; poi solo da I11.
- **Indirizzo del dispositivo:** con il permesso l'app si registra e salva l'indirizzo in `devices.fcm_token` con `set_device_token(device_id, token)`; senza permesso lo toglie. Si ricontrolla a ogni avvio e al ritorno in primo piano. Un indirizzo sta su un dispositivo solo. "Esci" cancella la riga del dispositivo e la registrazione; senza rete la registrazione si chiude al primo avvio o ritorno in primo piano con la rete.
- **Tocco:** un percorso dell'app passa dal router, che apre prima gli eventuali passi mancanti; lo sblocco copre tutto come sempre. Un indirizzo `https` si apre nel browser. Il resto si ignora.
- **App aperta:** Android non mostra la notifica; l'app rilegge i numeri dell'hub, le finanze e la versione.

## 6. Criteri di accettazione

1. Un giro con 3 movimenti su due banche di Anna e nessuno di Bruno: una notifica ad Anna, "3 nuovi movimenti".
2. "Nuovi movimenti" spento su un dispositivo: niente su nessun dispositivo di quell'account.
3. Dopo un aggiornamento a mano: nessuna notifica.
4. Dispositivo spento per due giorni: nessuna notifica vecchia alla riaccensione.
5. "Esci": sul dispositivo non arriva più niente.
