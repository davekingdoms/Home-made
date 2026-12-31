# Schema dati

Specifica dello schema del database (Supabase, Postgres 17) per la fase 1: casa da 1 a N membri, conti e sincronizzazione bancaria, transazioni divise in righe con quote per membro, giroconti, rate, conguagli, salvadanai, anticipi. Regole di comportamento in [`accesso.md`](accesso.md) e [`categorie.md`](categorie.md). Esempi inventati (Anna, Bruno, Carla, "Casa di prova").

Le migrazioni stanno in `supabase/migrations/`, i test pgTAP in `supabase/tests/database/`. Nessun seed contiene dati di una casa reale: solo l'elenco generico delle categorie.

## 1. Convenzioni

- **Nomi** di tabelle, colonne e funzioni in inglese, `snake_case`; tutto nello schema `public`, salvo Vault.
- **Identificativi:** `uuid`, con `default gen_random_uuid()`. Le righe create dall'app (movimenti manuali, righe, conguagli, dispositivi…) arrivano con l'id **generato sul dispositivo**: alla sincronizzazione della coda offline si sommano senza conflitti, e una seconda chiamata con lo stesso id non crea doppioni.
- **Importi** in centesimi, `bigint`. Le transazioni e le righe hanno il **segno**: negativo = uscita, positivo = entrata. Le quote hanno lo stesso segno della riga. Gli altri importi (conguagli, obiettivi, anticipi) sono positivi.
- **Valuta:** codice ISO 4217 in `char(3)`; `XXX` per un conto multivaluta.
- **Date:** `date` per le date dei movimenti e le date di inizio; `timestamptz` per tutto il resto.
- **Colonne comuni** su ogni tabella che si modifica: `version int not null default 1`, `created_at`, `updated_at`. Un trigger comune (`touch_row`) incrementa `version` e aggiorna `updated_at` a ogni `update`.
- **Conflitti** (regola dell'app): l'app aggiorna con il filtro `version = <versione letta>`. Se non cambia nessuna riga, la riga è stata modificata altrove: l'app rilegge, riapplica la propria modifica (vince l'ultima) e mostra "Modificata da un altro dispositivo" o "da un altro membro". Le **funzioni della classificazione** (sezione 5) ricevono la `version` letta e non forzano mai il salvataggio: con una versione diversa rispondono `unchanged` o `conflict`, e la regola "vince l'ultima" la applica l'app richiamandole con la versione nuova.
- **Eliminazione logica** (`deleted_at`) per movimenti manuali, righe, giroconti, conguagli, piani a rate e voci dei salvadanai. Le righe con `deleted_at` restano visibili a chi le vedeva, così la cache dei dispositivi le toglie; non contano in nessun calcolo.
- **RLS** attiva su ogni tabella; `anon` non ha nessun permesso. Le funzioni di supporto e quelle che toccano più righe sono `security definer` con `set search_path = ''` e nomi completi (`public.…`). Nelle policy `auth.uid()` si scrive `(select auth.uid())`.
- **Operazioni su più righe** passano da funzioni (RPC), perché ogni chiamata REST è una transazione a sé e i vincoli sulle somme verrebbero violati a metà.
- **Insert dall'app su `accounts`, `transactions` e `transaction_lines`:** senza chiedere indietro la riga (niente `RETURNING`, cioè `return=minimal`) e senza `upsert`, perché la policy di select cerca la riga per id e una riga nuova non c'è ancora. L'id è già sul dispositivo; un secondo insert con lo stesso id dà `23505`, cioè la riga è già salvata.
- **Errori delle funzioni:** `raise exception` con codice `P0001` e un messaggio-chiave in inglese (`invite_expired`, `household_full`…), che l'app traduce nei testi delle schermate. **Eccezione:** `invite_preview` e `redeem_invite` non sollevano i propri errori ma restituiscono la chiave nella colonna `error` (null se è andata bene): un errore sollevato annullerebbe anche la riga di `invite_attempts`, e i tentativi falliti, quelli da limitare, non conterebbero mai.

## 2. Funzioni di supporto

| Funzione | Restituisce |
|---|---|
| `current_member_id()` | Il membro attivo (`left_at is null`) dell'utente collegato, o `null`. Un account sta in una sola casa. |
| `current_household_id()` | La casa di quel membro. |
| `is_household_member(household_id)` | Vero se l'utente è un membro attivo di quella casa. |
| `is_account_owner(account_id)` | Vero se il conto appartiene al membro attivo dell'utente. **Unico punto** in cui si decide la proprietà di un conto: un futuro conto cointestato cambierà solo questa funzione. |
| `can_see_transaction(transaction_id)` | Vero se l'utente è il proprietario del conto o, per un movimento manuale senza conto, chi l'ha inserito o chi l'ha pagato. |
| `can_see_line(line_id)` | Vero se: vede la transazione; oppure è chi ha pagato la riga o ha una quota; oppure la riga è un'entrata di un membro che mostra le proprie entrate, con data dalla data di inizio di chi guarda (sezione 7). |
| `is_line_linked(line_id)` | Vero se la riga, che chi chiama può modificare, ha un giroconto, un conguaglio, un anticipo aperto, è in un rimborso (`advance_repayments`) o in una restituzione (`debt_repayments`) o è collegata a un'operazione di un investimento (sezione 11); un anticipo trasformato in spesa (`written_off_at`) non conta; falso per una riga che non può modificare. Security definer: i rimborsi di un anticipo si vedono solo con la riga dell'anticipo. |
| `max_household_members()` | `8`. Contano i membri attivi e gli inviti aperti. Per cambiarlo basta una migrazione di una riga. |
| `split_cents(amount, weights, payer)` | La ripartizione in centesimi (sezione 6). |

## 3. Account, casa e membri

### `profiles` — scheda pubblica dell'account nella casa
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | = `auth.users.id`, `on delete cascade` |
| `display_name` | text | 1–80 caratteri dopo `btrim` |
| `avatar_url` | text null | foto dell'account Google |
| `avatar_source` | text | che cosa mostra il profilo: `google` (predefinito; senza `avatar_url`, l'iniziale), `upload`, `initial` |
| `avatar_path` | text null | file della foto propria nel bucket `avatars`, `{id}/{uuid}.jpg`: c'è se e solo se `avatar_source = 'upload'`, sempre nella propria cartella |
| `paypal_me` | text null | nome PayPal.Me: solo lettere (A–Z) e numeri, al massimo 20, come vuole PayPal.Me (verificato nell'iterazione 6); il link con l'importo è `https://paypal.me/<nome>/<importo>EUR`, con il punto decimale ([`riepilogo-saldi.md`](riepilogo-saldi.md), C5) |
| `is_demo` | bool | predefinito `false`; account demo, solo sviluppo ([`accesso.md`](accesso.md), sezione 12) |
| comuni | | `version`, `created_at`, `updated_at` |

RLS: **select** il proprietario e i membri attivi della stessa casa, solo se il profilo è di un membro attivo (chi è uscito compare come "Ex membro"); **insert** e **update** solo il proprietario; nessun delete (va con l'account).
Trigger (`check_profile_demo`, security definer perché legge l'interruttore): all'inserimento `is_demo = true` solo con l'interruttore degli account demo acceso (`demo_disabled`); poi `is_demo` non cambia mai, in nessun verso (`demo_immutable`).

**Bucket `avatars`** (Storage, privato): le foto proprie, `{user_id}/{uuid}.jpg`, al massimo 1 MB, `image/jpeg` o `image/webp`. Un nome nuovo a ogni foto: un file non cambia mai (nessun update). RLS di `storage.objects`: **select** i propri file e la foto mostrata da un profilo che si vede (decide la policy di `profiles`: chi è uscito dalla casa nasconde anche la foto); **insert** e **delete** solo nella propria cartella. L'app carica il file, aggiorna il profilo e poi cancella i file che non servono più; un errore in quest'ultimo passo non annulla la scelta e il cambio dopo riprova. I file non seguono le cascate: chi elimina un account demo li cancella prima.

### `user_settings` — impostazioni private dell'account
| Colonna | Tipo | Note |
|---|---|---|
| `user_id` | uuid PK | → `profiles.id`, `on delete cascade` |
| `privacy_notice_version`, `privacy_notice_read_at` | text, timestamptz | entrambe nulle o entrambe valorizzate |
| `show_income` | bool | predefinito `true`: le proprie entrate visibili agli altri membri |
| `preferences` | jsonb | predefinito `{}`; preferenze dell'account, testi: `hub.labels` (`icons`, predefinito, `text`), `appearance.palette` (`teal`, predefinito, `dollari`, `mauriziani`, `brescia`), `appearance.theme` (`system`, predefinito, `light`, `dark`), `analysis.category_chart` (`bars`, predefinito, `donutPercent`, `donutAmount`), `finance.onboarding_dismissed` (voci di "Per iniziare" nascoste con la "×", separate da virgole: `bank`, `cash`; predefinito nessuna). Un valore sconosciuto o mancante vale il predefinito; l'app cambia solo la sua chiave e lascia le altre, con `version`; senza rete la scelta resta da inviare sul dispositivo |
| comuni | | |

RLS: tutto solo il proprietario. `show_income` lo legge `can_see_line` (security definer).

### `households`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `name` | text | 1–80 caratteri |
| `start_date` | date | data di inizio della casa |
| `created_by` | uuid | → `profiles.id` (`on delete set null`); solo informazione, nessun permesso in più |
| comuni | | |

RLS: **select** i membri attivi; **update** del solo `name` i membri attivi (permesso sulla colonna); `start_date` cambia solo con una funzione futura (Impostazioni › Casa, con conferma). Insert solo con `create_household`.

### `members`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | → `households` |
| `user_id` | uuid null | → `profiles.id`, `on delete set null`: con l'account eliminato il membro resta come "Ex membro" |
| `joined_at` | timestamptz | |
| `start_date` | date | data di inizio del membro; ≥ `households.start_date` |
| `left_at` | timestamptz null | |
| comuni | | |

Vincoli: indice unico su `user_id` dove `left_at is null` (**un account in una sola casa**). Nella fase 1 ogni membro ha un account: lo garantiscono le funzioni di creazione, non lo schema (`user_id` resta nullable).
RLS: **select** i membri attivi della stessa casa (compresi i membri usciti, per mostrare "Ex membro"); nessuna scrittura diretta.

### `pets` — animali della casa ([`animali.md`](animali.md))
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | → `households`; predefinito `current_household_id()`, l'app non lo sceglie |
| `name` | text | 1–40 caratteri |
| `species` | text | `dog`, `cat`, `other` |
| `breed` | text null | solo per `dog`: `labrador` (disegnata) o `other`; null per le altre specie |
| `coat` | text null | solo con una razza disegnata, tra i suoi colori: per `labrador` `yellow` (Miele), `black` (Nero), `chocolate` (Marrone); altrimenti null |
| `with_toy` | boolean | il cane della casa dell'hub ha un peluche in bocca; predefinito false, conta solo con una razza disegnata |
| `sex` | text null | `female`, `male` |
| `neutered` | boolean null | sterilizzata o castrato; null = non si sa |
| `birth_date` | date null | dal 1950 a domani |
| `microchip` | text null | 15 cifre |
| `vet_name`, `vet_phone` | text null | nome (1–80 caratteri) e telefono del veterinario |
| `created_by` | uuid null | → `profiles.id` (`on delete set null`), predefinito `auth.uid()`; solo informazione |
| `deleted_at` | timestamptz null | eliminazione logica |
| comuni | | |

Vincoli: indice unico su `household_id` dove `species = 'dog'` e `deleted_at is null` (**un cane per casa**). Ogni razza nuova arriva con una migrazione che aggiunge i suoi colori.
RLS: **select**, **insert** (`name`, `species`, `breed`, `coat`, `with_toy`, `sex`, `neutered`, `birth_date`, `microchip`, `vet_name`, `vet_phone`) e **update** (le stesse colonne e `deleted_at`) i membri attivi della casa; nessun delete.

### `pet_reminders` — cose da fare per un animale ([`animali.md`](animali.md), sezione 4)
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | dal dispositivo |
| `household_id` | uuid | predefinito `current_household_id()`, l'app non lo sceglie; sempre la casa dell'animale |
| `pet_id` | uuid | → `pets` (`on delete cascade`); non cambia |
| `kind` | text | `vaccine`, `visit`, `parasite`, `surgery`, `other` |
| `name` | text | 1–60 caratteri |
| `due_date`, `due_time` | date, time null | |
| `repeat_every`, `repeat_unit` | int null, text null | ogni 1–365 `day`, `week`, `month`, `year`; tutti e due o nessuno |
| `notify_days_before` | int null | 0 (solo il giorno stesso), 1, 3, 7; null = mai; predefinito 3 |
| `note` | text null | 1–500 caratteri |
| `condition_id` | uuid null | → `pet_conditions` dello stesso animale |
| `closed_at` | timestamptz null | fatto e non si ripete; lo scrivono solo le funzioni |
| `created_by` | uuid null | come in `pets` |
| `deleted_at` | timestamptz null | eliminazione logica |
| comuni | | |

### `pet_conditions` — patologie di un animale
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | dal dispositivo |
| `household_id`, `pet_id` | uuid | come in `pet_reminders` |
| `name` | text | 1–60 caratteri |
| `start_date` | date null | fino a domani |
| `resolved_date` | date null | null = in corso; da `start_date` a domani |
| `note` | text null | 1–500 caratteri |
| `created_by` | uuid null | come in `pets` |
| `deleted_at` | timestamptz null | eliminazione logica |
| comuni | | |

### `pet_events` — cose fatte per un animale
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | dal dispositivo |
| `household_id`, `pet_id`, `kind`, `name`, `note`, `condition_id` | | come in `pet_reminders`; `kind` anche `heat`, sempre senza `condition_id` |
| `event_date` | date | fino a domani |
| `end_date` | date null | solo per `heat`: l'ultimo giorno, da `event_date` a domani |
| `reminder_id`, `previous_due_date` | null | → `pet_reminders` dello stesso animale, e la data che aveva; tutti e due o nessuno (voce a mano); li scrivono solo le funzioni |
| `next_due_date` | date null | la data che "Fatto" ha dato al promemoria; null se l'ha chiuso; la scrivono solo le funzioni |
| `undone_at` | timestamptz null | annullata con `undo_pet_event` (allora anche `deleted_at`); non torna |
| `created_by` | uuid null | chi l'ha segnata |
| `deleted_at` | timestamptz null | eliminazione logica |
| comuni | | |

### `pet_medicines` — medicine di un animale
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | dal dispositivo |
| `household_id`, `pet_id`, `condition_id` | uuid | come in `pet_reminders` |
| `name` | text | 1–60 caratteri |
| `dose` | text null | testo libero, 1–60 caratteri |
| `times` | time[] | da 1 a 4 orari italiani diversi, in ordine; più di uno solo se è di ogni giorno |
| `repeat_every`, `repeat_unit` | int, text | ogni 1–365 `day`, 1–52 `week` o 1–12 `month`; predefinito ogni giorno |
| `start_date`, `end_date` | date, date null | primo e ultimo giorno; la ripetizione si conta dal primo |
| `from_month`, `to_month` | int null | solo in quei mesi di ogni anno, anche a cavallo (11–2); tutti e due o nessuno, mai con `end_date`; se la ripetizione non ci cade mai: `medicine_never_given` |
| `suspended` | boolean | |
| `notify` | boolean | avviso all'ora della dose; predefinito `true` |
| `note` | text null | 1–500 caratteri |
| `expected_since` | timestamptz | da quando contano le dosi; la riscrive solo un trigger, quando cambiano orari, ripetizione, primo giorno o mesi, finisce una sospensione o si riapre una medicina finita |
| `created_by` | uuid null | come in `pets` |
| `deleted_at` | timestamptz null | eliminazione logica |
| comuni | | |

### `pet_doses` — dosi date
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | dal dispositivo |
| `household_id`, `medicine_id` | uuid | → `pet_medicines` (`on delete cascade`) |
| `dose_date`, `dose_time` | date, time | il giorno e l'orario previsti; **una riga non eliminata** per medicina, giorno e orario |
| `given_at` | timestamptz | quando è stata segnata |
| `created_by` | uuid null | chi l'ha segnata |
| `deleted_at` | timestamptz null | annullata |
| comuni | | |

RLS delle cinque tabelle: **select**, **insert** (solo per un animale non eliminato; una voce `heat` solo con `sex` = `female`; nessun insert diretto in `pet_doses`) e **update** (non `pet_id`; di `pet_doses` solo `deleted_at`) i membri attivi della casa; nessun delete.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `complete_pet_reminder(reminder_id, version, event_id, done_on, note, next_due_date, stop)` | "Fatto": scrive la voce, con la patologia del promemoria, e sposta il promemoria alla data successiva, o lo chiude se non si ripete o con `stop`. `next_due_date` sostituisce la data calcolata. Esito `{status, error, version}` (sezione 5), con la versione del promemoria; lo stesso `event_id` due volte: `unchanged`. Security definer. | `not_found`, `reminder_closed`, `done_in_future`, `invalid_note`, `next_date_not_valid`, `invalid_event_id` |
| `undo_pet_event(event_id, version)` | Annulla l'ultimo "Fatto" di un promemoria: elimina la voce e riapre il promemoria alla data che aveva. Esito con la versione della voce; già annullata: `unchanged`. Security definer. | `not_found` (anche per una voce a mano), `event_deleted`, `reminder_deleted`, `not_last_event`, `reminder_changed` (la data è cambiata dopo "Fatto") |
| `pet_next_due_date(done_on, repeat_every, repeat_unit)` | La data successiva, contata da `done_on`: la mostra il foglio "Fatto" prima di salvare. Security invoker. | — |
| `give_pet_dose(dose_id, medicine_id, dose_date, dose_time)` | "Fatto" di una dose. Esito `{status, error}`; lo stesso `dose_id` due volte: `unchanged`. Security definer. | `not_found`, `already_given`, `dose_not_expected` (medicina cambiata o sospesa, o giorno futuro), `invalid_dose_id` |
| `my_pet_doses(from_date, to_date, medicine)` | Le dosi tra due giorni (al massimo 400), di una medicina o di tutte: quelle previste, date o no, e quelle date che non sono più previste, con chi le ha date. Security invoker. | — |
| `my_pet_last_doses(medicine, today, now_time)` | Le ultime 14 dosi di una medicina, date o con l'ora passata, dalla più recente; se è finita, a ritroso dal suo ultimo giorno. Security invoker. | — |
| `my_pet_next_doses(today)` | Per ogni medicina non sospesa il prossimo giorno con una dose da dare, entro due anni. Security invoker. | — |
| `pet_medicine_on(medicine, day)` | Se una medicina si dà in un giorno: periodo, mesi e ripetizione. Security invoker. | — |
| `my_pet_summary(today, now_time)` | Per l'hub, sempre una riga: animali, cose da fare (promemoria di oggi e scaduti, più le dosi di oggi non date con l'ora passata; senza `now_time` solo i promemoria), data e ora della prossima visita, data e nome del prossimo promemoria dopo oggi. Security invoker. | — |
| `my_pet_next_heats()` | La data stimata del prossimo calore, una riga per ogni femmina non sterilizzata che ha abbastanza calori segnati ([`animali.md`](animali.md), sezione 4). Security invoker. | — |

### `development_features` — funzioni in sviluppo accese dalla casa ([`impostazioni.md`](impostazioni.md), I1)
| Colonna | Tipo | Note |
|---|---|---|
| `household_id` | uuid | → `households` (`on delete cascade`); predefinito `current_household_id()`, l'app non lo sceglie |
| `feature` | text | oggi solo `pets`; ogni funzione nuova arriva con una migrazione |
| `created_at` | timestamptz | |

Chiave primaria (`household_id`, `feature`): una riga = accesa, nessuna riga = spenta. La legge solo la build `dev`.
RLS: **select**, **insert** (`feature`) e **delete** i membri attivi della casa; nessun update.

### `invites`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | |
| `created_by_member_id` | uuid | |
| `label` | text null | "per chi", facoltativa |
| `token_hash` | bytea unique | SHA-256 del token lungo del link; il token non si salva |
| `code` | text unique | 8 caratteri da un alfabeto senza caratteri ambigui (niente `0 O 1 I L`); mostrato in due gruppi da 4 |
| `expires_at` | timestamptz | creazione + 7 giorni |
| `used_by_member_id`, `used_at` | null | |
| `revoked_at` | timestamptz null | |
| `created_at` | timestamptz | |

RLS: **select** i membri attivi della casa (senza `token_hash`: permesso sulle colonne); **update** di `revoked_at` i membri attivi; insert e uso solo con le funzioni. `revoked_at` si imposta una volta sola: da null a una data, poi non cambia né torna null, nemmeno dal server (`invite_revoked`).

### `invite_attempts`
`user_id`, `attempted_at`. Nessun accesso dall'app. Lo usano `invite_preview` e `redeem_invite`: al massimo **10 tentativi all'ora** per account (`too_many_attempts`).

### `devices`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | generato sul dispositivo alla prima apertura |
| `user_id` | uuid | |
| `platform` | text | `android` (in futuro `ios`) |
| `name` | text null | modello, per l'elenco dei dispositivi |
| `fcm_token` | text null | indirizzo per le notifiche push (Firebase Installation ID), di un dispositivo solo; lo scrive `set_device_token(device_id, token)` del proprietario (`device_not_found`, `invalid_token`) |
| `preferences` | jsonb | predefinito `{}`; **vince su quelle dell'account** per le stesse chiavi |
| `last_seen_at` | timestamptz | |
| comuni | | |

RLS: tutto solo il proprietario. La posizione per il meteo **non** si salva qui né altrove sul server.

### Funzioni di casa e inviti
| Funzione | Cosa fa | Errori |
|---|---|---|
| `create_household(id, name, start_date, cash_opening_cents)` | Crea la casa, il creatore come primo membro con la data di inizio della casa, poi (dai trigger) il conto Contanti, le quote predefinite e le categorie iniziali. Se `start_date` è oggi, `cash_opening_cents` (facoltativo) diventa il saldo iniziale dei contanti. | `no_profile`, `already_member`, `start_date_out_of_range` (da 90 giorni prima a 12 mesi dopo, con un giorno di tolleranza per i fusi orari) |
| `create_invite(label)` | Crea un invito; restituisce token e codice (unica volta in cui il token esiste in chiaro). | `not_member`, `household_full` |
| `invite_preview(code \| token)` | Prima di entrare: nome e data di inizio della casa (`household_start_date`), chi invita, nomi dei membri attivi. | nella colonna `error`: `invite_invalid`, `invite_expired`, `invite_used`, `invite_revoked`, `too_many_attempts` |
| `redeem_invite(code \| token, cash_opening_cents, start_date)` | Crea il membro con la data di inizio `start_date`, tra la data di inizio della casa e domani (un giorno di tolleranza per i fusi orari); senza, `max(data di inizio della casa, oggi)`. Con la casa non ancora iniziata la data è quella della casa e `start_date` si ignora. Il membro nasce con la sua data: le quote predefinite valgono da lì, senza `set_my_start_date`. Se la data è oggi, `cash_opening_cents` (facoltativo) diventa il saldo iniziale dei contanti. Segna l'invito come usato. Una seconda chiamata con lo stesso invito, dallo stesso account, restituisce lo stesso membro. Una casa è tutta demo o tutta vera: chi entra ha `is_demo` uguale a quello dei membri attivi della casa (controllo dopo l'invito, prima dei posti); la data si controlla per ultima. | nella colonna `error`: come sopra, più `no_profile`, `already_member`, `invite_demo_mismatch`, `household_full`, `start_date_out_of_range` |
| `set_my_start_date(date)` | Sposta la data di inizio del membro **all'indietro**, fino a quella della casa. Non è ammessa se la casa non è ancora iniziata (la data resta quella della casa). Sposta anche la versione delle quote predefinite nata con il suo ingresso. | `not_member`, `start_date_out_of_range`, `household_not_started` |

Il codice si accetta con o senza spazio e senza distinzione tra maiuscole e minuscole. `invite_preview` e `redeem_invite` ricevono il codice nel parametro `code` oppure il token del link nel parametro `token`; ogni chiamata conta come tentativo, tranne quelle rifiutate per `too_many_attempts`. **Lasciare la casa, rimuovere un membro ed eliminare l'account** arrivano con le impostazioni: lo schema ha già `left_at` e `user_id` nullable. Un membro uscito perde ogni accesso (`current_member_id()` è null). L'eliminazione degli account demo, solo per lo sviluppo, è qui sotto.

### Account demo (solo sviluppo)
Regole in [`accesso.md`](accesso.md), sezione 12.

- **Interruttore:** segreto `demo_accounts` in Vault, con valore `enabled`, inserito a mano su `dev`, mai su `prod`; nessun valore nel repository. In locale e in CI lo creano e lo tolgono i test pgTAP.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `demo_accounts_enabled()` | Vero solo con il segreto `demo_accounts` uguale a `enabled`. Interna: security definer, `search_path` vuoto, nessun `execute` ad `anon` né ad `authenticated`. | — |
| `delete_my_demo_account()` | Senza parametri, solo su `auth.uid()`, in una transazione. In ogni casa di cui l'utente è membro attivo, con un lock sulla casa: se non restano altri membri attivi cancella la casa e **tutti** i suoi dati nell'ordine delle chiavi esterne (il grezzo lascia prima i movimenti; anticipi e rimborsi, tag delle righe, quote, righe, giroconti, conguagli, salvadanai, movimenti, piani a rate, grezzo, saldi, conti, connessioni con le loro esecuzioni, richieste di collegamento, contatti, saldi iniziali, quote predefinite, tag, categorie, inviti, membri, casa); altrimenti il membro diventa ex membro (`left_at` = adesso) e le sue righe restano, senza ricalcolare le quote predefinite. Poi cancella l'utente da `auth.users`: le cascate tolgono profilo, `user_settings`, `devices`, `paypal_emails`, `invite_attempts` ed `eb_credentials` con il segreto di Vault. Se l'utente non c'è più (seconda chiamata dopo una risposta persa) non fa niente. Security definer, `execute` solo ad `authenticated`. | `demo_disabled` (interruttore spento), `not_demo` (profilo non demo) |

Errori solo come chiavi, senza dati nei messaggi. Il test pgTAP controlla che le tabelle che puntano a una casa, direttamente o no, siano proprio quelle che la funzione svuota: una tabella nuova lo fa fallire finché non entra nella funzione.

## 4. Conti e dati delle banche

### `eb_credentials` — applicazione Enable Banking della persona
| Colonna | Tipo | Note |
|---|---|---|
| `user_id` | uuid PK | |
| `app_id` | text | ID dell'applicazione |
| `private_key_secret_id` | uuid | riferimento al segreto in **Supabase Vault**, che contiene la chiave privata (PEM) |
| comuni | | |

**Nessun accesso dall'app** (né lettura né scrittura): la scrive e la legge solo una Edge Function con la service role, che salva il PEM con `vault.create_secret` e lo legge da `vault.decrypted_secrets`. Senza una riga la persona usa l'applicazione globale (chiave nei secrets delle Edge Functions).

### `bank_connections` — un consenso PSD2 per banca
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `member_id` | uuid | |
| `aspsp_name`, `aspsp_country` | text | banca come la nomina Enable Banking |
| `session_id` | text unique null | sessione di Enable Banking |
| `uses_global_app` | bool | |
| `status` | text | `pending`, `active`, `expired`, `revoked`, `error` |
| `valid_until` | timestamptz null | scadenza del consenso |
| `last_sync_at`, `last_success_at` | timestamptz null | |
| `last_error` | text null | solo un codice (`period_rejected`, `consent_expired`…), mai testo della banca |
| `daily_syncs` | smallint | giri programmati al giorno, da 1 a 3 (predefinito 3): 3 tutti, 2 mattina e sera, 1 solo mattina. Scende da sola dopo un giro programmato in `rate_limited`, salvo nelle 24 ore dopo un collegamento (ai giri `ok` di quel giorno italiano, almeno 1), non risale da sola, torna a 3 con un nuovo `session_id` (`docs/spec/sincronizzazione.md`, sezioni 4 e 10) |
| comuni | | |

RLS: **select** il membro proprietario; scrittura solo lato server.

### `accounts`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | |
| `owner_member_id` | uuid | letta solo da `is_account_owner` |
| `kind` | text | `bank` (conto, deposito), `card` (carta di credito), `paypal`, `cash`, `manual` |
| `connection_id` | uuid null | → `bank_connections`; null per `cash` e `manual` |
| `provider_account_id` | text null | identificativo del conto presso Enable Banking; unico per connessione |
| `cash_account_type` | text null | `CACC`, `CARD`, `OTHR`…; per un conto `manual` solo `CACC`, `CARD` o `OTHR` (o null) |
| `currency` | char(3) | `XXX` per PayPal |
| `display_name` | text | nome predefinito calcolato al collegamento ("Banca 1234"; **"PayPal"** per PayPal), rinominabile |
| `identifier` | text null | IBAN, carta mascherata o email del conto; solo il proprietario |
| `preferred_balance_type` | text null | saldo mostrato; null = regola predefinita (il disponibile) |
| `excluded_from_total` | bool | predefinito `false` |
| `opening_balance_cents` | bigint null | solo `cash` e `manual`: saldo iniziale alla **data di inizio del membro**, fuori dal bilancio |
| `archived_at` | timestamptz null | |
| `history_from` | date null | primo giorno dei movimenti dato dalla banca al primo aggiornamento riuscito (trigger `sync_runs_save_history_start`): `sync_runs` lo tiene solo per circa 180 giorni, i grafici sempre ([`grafici.md`](grafici.md)) |
| `archived_by_server` | boolean, default false | `true` se l'ha archiviato `complete_bank_link` perché un rinnovo non l'ha più restituito; un rinnovo che lo restituisce lo riprende. Vincolo: `true` solo con `archived_at` (il proprietario non lo ripristina) |
| `deleted_at` | timestamptz null | conto manuale eliminato dal proprietario con i suoi movimenti (`delete_manual_account`). Vincolo: solo `kind = 'manual'` e solo con `archived_at`, così chi salta gli archiviati salta anche gli eliminati |
| `funding_account_id` | uuid null | solo `paypal`: il conto `bank` o `card` dello stesso proprietario che lo **addebita** (I13); → `accounts`, `on delete set null` |
| comuni | | |

Vincoli: un solo conto `cash` per membro (indice unico parziale); `connection_id` obbligatorio per `bank`, `card`, `paypal` e assente per `cash`, `manual`; `opening_balance_cents` solo per `cash` e `manual`.
Trigger: alla creazione di un membro nasce il suo conto `cash` ("Contanti", EUR). `funding_account_id` (`check_account_funding`, security definer) si ammette solo su un conto `paypal` e indica un conto dello **stesso proprietario**, di tipo `bank` o `card`, non archiviato al momento della scrittura (`funding_account_not_valid`); si controlla solo quando cambiano la colonna, il tipo o il proprietario, così archiviare più tardi il conto di addebito lascia il valore.
RLS: **select** e **update** solo `is_account_owner` e non eliminati (`is_account_owner` resta vera per un conto eliminato: il proprietario legge ancora i suoi movimenti eliminati, così le cache li tolgono); update consentito solo su `display_name`, `preferred_balance_type`, `excluded_from_total`, `opening_balance_cents`, `archived_at`, `funding_account_id` (permessi sulle colonne); insert dall'app solo per `kind = 'manual'` (con `cash_account_type`); i conti delle banche li crea il server.

**Nome mostrato:** l'app mostra `display_name`, salvo un conto PayPal con il nome predefinito "PayPal" quando il proprietario ha **più di un** conto PayPal non archiviato: allora **"PayPal (email)"**, con l'email di `identifier`. Un nome scelto dall'utente vince sempre. La migrazione del conto di addebito ha dato il nome "PayPal" ai conti PayPal mai rinominati (`display_name` uguale a `identifier`), con la funzione interna `rename_default_paypal_accounts()` (nessun `execute` all'app).

**`delete_manual_account(account_id, version)`** ([`conti.md`](conti.md), H2): elimina un conto `manual` di chi chiama, anche archiviato, con tutti i suoi movimenti (`deleted_at`). In una transazione: annulla i giroconti del conto (`cancel_transfer`), toglie il lato collegato dai conguagli, che restano, cancella gli abbinamenti dei rimborsi su quel conto (gli anticipi si riaprono), chiude i PAC aperti del conto e, come `delete_investment_plan`, toglie `replaced_by_id` ai piani che non hanno più versamenti da aspettare; le operazioni degli investimenti collegate ai suoi movimenti restano, scollegate. Esito `{status, error, version}` come le funzioni della sezione 5; già eliminato: `unchanged`. Errori: `not_found` (anche per un conto di una banca, i Contanti e il conto di un altro membro), `account_has_advances` (un anticipo con `written_off_at` null su un suo movimento, anche già rimborsato). Security definer: l'app non scrive `deleted_at` né i lati dei conguagli. Un movimento salvato su un conto eliminato, anche mentre lo si elimina, è rifiutato (`account_not_allowed`).

### `account_balances` — saldi letti dalle banche
| Colonna | Tipo | Note |
|---|---|---|
| `account_id` | uuid | |
| `currency` | char(3) | un saldo per valuta (PayPal) |
| `balance_type` | text | `CLBD`, `XPCD`, `ITAV`, `ITBD`, `OTHR`… |
| `amount_cents` | bigint | con segno (una carta di credito ha il debito negativo) |
| `reference_date` | date null | |
| `fetched_at` | timestamptz | |

PK (`account_id`, `currency`, `balance_type`): si tiene l'ultimo valore. Il saldo di un conto bancario **non si calcola mai dai movimenti** (unica eccezione: i giorni passati del grafico, [`grafici.md`](grafici.md)). Il totale di Conti somma solo gli EUR. RLS: **select** `is_account_owner`; scrittura solo lato server.

### `account_balance_days` — un saldo per giorno
`account_id`, `currency`, `balance_type`, `day` (giorno italiano della lettura), `amount_cents`; PK le prime quattro. Lo scrive il trigger `account_balances_save_day` a ogni saldo salvato in `account_balances` (`save_balance_day`, security definer): l'ultimo del giorno. Serve ai grafici ([`grafici.md`](grafici.md)). Si cancella a cascata con il conto. RLS: **select** `is_account_owner`; scrittura solo lato server.

### `bank_raw_transactions` — grezzo delle banche
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `account_id` | uuid | |
| `entry_reference` | text null | |
| `dedup_hash` | text | hash dei campi della riga (data contabile, data valuta, data della transazione, stato, importo, segno, descrizione: [`sincronizzazione.md`](sincronizzazione.md), sezione 5) |
| `dedup_ordinal` | int | posizione della riga nel gruppo di righe identiche (1, 2, 3…) |
| `status` | text | `BOOK`, `PDNG`, `RJCT`, `CNCL` |
| `booking_date`, `value_date`, `transaction_date` | date null | |
| `movement_date` | date | data valuta, altrimenti della transazione, altrimenti contabile |
| `amount_cents` | bigint | con segno, da `credit_debit_indicator` |
| `currency` | char(3) | |
| `payload` | jsonb | risposta della banca per quella riga |
| `transaction_id` | uuid null | movimento creato da questa riga |
| `fetched_at` | timestamptz | |
| `missing_since` | timestamptz null | riga senza riferimento che la banca non manda più, da quando; null finché arriva ([`sincronizzazione.md`](sincronizzazione.md), sezione 5) |

**Deduplicazione** come vincolo: unico (`account_id`, `entry_reference`) dove `entry_reference` c'è; altrimenti unico (`account_id`, `dedup_hash`, `dedup_ordinal`). A ogni sincronizzazione, per ogni gruppo di righe identiche nella finestra scaricata, si inseriscono solo gli ordinali oltre quelli già salvati: **una riga uguale a un'altra non si scarta mai**.
**Diventano movimenti** solo le righe `BOOK` con `movement_date` ≥ data di inizio del membro proprietario del conto. Le righe precedenti, `PDNG`, `RJCT` e `CNCL` restano solo qui. Per PayPal il grezzo parte da circa 90 giorni prima della data di inizio, per trovare gli acquisti a rate precedenti.
**Nessun accesso dall'app**: solo il server.

## 5. Transazioni e righe

### `transactions`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | |
| `account_id` | uuid null | null solo per un movimento manuale senza conto (pagato da un altro membro, o da una persona esterna: `debts`, sezione 11) e per un pareggio (`source = 'offset'`) |
| `source` | text | `bank`, `manual` o `offset` (un lato di un pareggio con una persona esterna, sezione 11: solo EUR, senza conto, scritto solo dal server; dall'app non cambia, `offset_linked`) |
| `raw_id` | uuid null unique | → `bank_raw_transactions` |
| `paid_by_member_id` | uuid | chi ha pagato (o ricevuto, per un'entrata); **uno solo** |
| `entered_by_member_id` | uuid null | chi l'ha inserita (null per le importate) |
| `movement_date` | date | data della spesa |
| `movement_time` | time null | ora della spesa, al minuto: dal testo della banca se c'è ([`sincronizzazione.md`](sincronizzazione.md), 6.2) o scritta a mano; null = non si sa |
| `booking_date` | date null | |
| `booking_status` | text | `booked` o `pending` |
| `amount_cents` | bigint | con segno, ≠ 0 |
| `currency` | char(3) | |
| `original_amount_cents`, `original_currency`, `exchange_rate` | null | valuta originale e cambio, anche se oggi è sempre euro |
| `early_payment_on`, `early_payment_name` | date null, text null | addebito verso PayPal di un pagamento fatto **prima della data di inizio** ([`sincronizzazione.md`](sincronizzazione.md), 7.1): giorno e destinatario del pagamento. Li scrive solo il server, solo per `source = 'bank'`; il nome può mancare, mai il giorno se c'è il nome |
| `description` | text null | testo della banca |
| `counterparty` | text null | controparte normalizzata (campo dedicato o estratta dalla descrizione) |
| `custom_name` | text null | nome scritto da chi ha pagato (1–100 caratteri, senza spazi ai lati), mostrato al posto di `counterparty`, che non cambia: abbinamenti e regole usano sempre quella |
| `counterparty_email` | text null | email PayPal della controparte, per il riconoscimento dei conguagli |
| `bank_code` | text null | `bank_transaction_code` |
| `installment_plan_id` | uuid null | per le rate |
| `deleted_at` | timestamptz null | solo per i movimenti manuali |
| `transfer_suggestion_dismissed_at` | timestamptz null | quando il proprietario ha rifiutato il giroconto proposto verso PayPal ("No, è una spesa", [`sincronizzazione.md`](sincronizzazione.md) 7.5); solo con `dismiss_transfer_suggestion` |
| `merged_into_id` | uuid null | solo su un movimento manuale: il movimento della banca in cui è stato **unito** (con `deleted_at`) o da cui è stato **separato** (senza `deleted_at`: l'unione non si rifà); un manuale separato ed eliminato dopo lo perde, così "unito" è sempre `merged_into_id` con `deleted_at`. Indice unico: un solo manuale per movimento della banca; → `transactions` |
| comuni | | |

Vincoli e trigger:
- con un conto, `paid_by_member_id` = proprietario del conto;
- `movement_date` ≥ data di inizio di chi ha pagato: **nessun movimento prima della data di inizio**, anche cambiando la data (`movement_before_start_date`);
- per `source = 'bank'`, `amount_cents`, `currency`, `description`, `account_id`, `raw_id`, `early_payment_on` ed `early_payment_name` non cambiano dall'app;
- alla creazione nasce **una riga** con tutto l'importo e una quota del 100% a chi ha pagato (movimento in inbox); una rata prende la categoria del suo piano;
- se cambiano `movement_date`, `movement_time`, `counterparty`, `custom_name` o `paid_by_member_id`, il trigger aggiorna le copie sulle righe;
- se cambia l'importo di una transazione con **una sola riga** non eliminata, la riga lo segue e le quote si ricalcolano con gli stessi pesi; con più righe la modifica è rifiutata (`lines_sum_mismatch`) finché arriva la funzione con l'inserimento manuale.

RLS: tutto con `can_see_transaction`. Chi è solo coinvolto in una riga **non legge mai la transazione**, quindi non vede mai il totale né l'email della controparte. Insert dall'app solo con `source = 'manual'`, senza `merged_into_id` e non eliminato, e solo in due forme: su un proprio conto Contanti o manuale pagato da chi inserisce, oppure **senza conto** come spesa (importo negativo) pagata da un altro membro (quella pagata da una persona esterna la scrive `add_debt_movement`, sezione 11); `merged_into_id` non cambia dall'app e un manuale unito non torna visibile togliendo `deleted_at` (trigger `restrict_transaction_merge`): si separa solo con `separate_manual_movement`.

**Da classificare:** non c'è una colonna di stato. La definizione unica (transazioni con una riga senza `kind`, piani a rate senza categoria) è `unclassified_count()`, sezione 10.

### `transaction_lines`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `transaction_id` | uuid | |
| `household_id` | uuid | |
| `position` | smallint | |
| `amount_cents` | bigint | stesso segno della transazione |
| `kind` | text null | tipo di movimento: `expense` Spesa, `income` Entrata, `saving` Risparmio, `transfer` Giroconto, `settlement` Conguaglio, `advance` Anticipo, `refund` Rimborso, `repayment` Restituzione; null = da classificare |
| `category_id` | uuid null | |
| `excluded_from_budget` | bool | |
| `deductible_730` | bool | predefinito dalla categoria, modificabile |
| `movement_date`, `movement_time`, `counterparty`, `custom_name`, `paid_by_member_id` | | **copie** dalla transazione, così chi è coinvolto vede la riga senza leggere la transazione |
| `transfer_id`, `settlement_id`, `installment_plan_id` | uuid null | collegamenti |
| `deleted_at` | timestamptz null | |
| comuni | | |

Il **tipo di movimento sta sulla riga**: una transazione può essere in parte giroconto e in parte commissioni. Nel **bilancio** entrano solo le righe `expense` e `income` con `excluded_from_budget = false`.
Vincoli (trigger differiti a fine transazione):
- la somma delle righe non eliminate è uguale a `transactions.amount_cents` (`lines_sum_mismatch`); una transazione cancellata insieme alle sue righe non si controlla più (la chiave esterna non lascia righe senza transazione);
- una riga con una quota di un membro diverso da chi ha pagato ha una **categoria condivisa** e solo tag condivisi (`shared_line_personal_category`, `shared_line_personal_tag`);
- una categoria personale si usa solo dal suo proprietario, cioè sulle righe che ha pagato lui (`personal_category_not_owned`); lo stesso per i tag (`personal_tag_not_owned`).

Il flag 730: quando l'app cambia la categoria di una riga, la riga prende `deductible_730_default` della nuova categoria, salvo che la stessa modifica imposti il flag; `split_line` e `merge_categories` lasciano i flag come sono.

Collegamenti della riga, controllati anche per il server (`line_link_not_valid`): `settlement_id` è un conguaglio della stessa casa di cui chi ha pagato la riga è il pagatore o il ricevente; `transfer_id` è un giroconto della stessa casa e il conto della transazione è `from_account_id` o `to_account_id`; `installment_plan_id` è un piano della stessa casa con `account_id` uguale al conto della transazione.

RLS:
- **select** con `can_see_line`;
- **insert** ed eliminazione solo con `can_see_transaction` (dividere in righe richiede il totale);
- **update** da chi vede la transazione (tutto) o da chi è coinvolto (solo `kind`, `category_id`, `deductible_730`, `excluded_from_budget`: un trigger rifiuta il resto).

### `line_notes`
Una nota per riga: `line_id` (PK, → `transaction_lines`), `note` (1–500 caratteri, senza spazi ai lati), `created_at`, `updated_at`. L'ultima scritta vince.
- RLS: select, insert, update e delete con `can_edit_line`, cioè chi vede la transazione e chi ha una quota sulla riga.
- È una tabella e non una colonna della riga perché la riga di un'**entrata** la leggono anche gli altri membri (sezione 7): la nota no.

### `line_shares`
| Colonna | Tipo | Note |
|---|---|---|
| `line_id` | uuid | |
| `member_id` | uuid | |
| `household_id` | uuid | |
| `weight` | numeric(12,4) | > 0 |
| `amount_cents` | bigint | calcolato dal server |

PK (`line_id`, `member_id`). Ogni riga ha **almeno una quota**; la somma di `amount_cents` è uguale all'importo della riga (trigger differito, `line_shares_mismatch`). Un membro non ha quote su righe con data precedente alla sua data di inizio, anche cambiando la data della riga, né quote nuove se è uscito dalla casa (`member_not_eligible`).
**Mia, Condivisa, Per un altro membro non si salvano**: si ricavano dalle quote (Mia = una quota sola, di chi ha pagato; Per… = chi ha pagato non ha quota; altrimenti Condivisa).
RLS: **select** con `can_see_line`; nessuna scrittura diretta: solo `set_line_shares`.

### Funzioni della classificazione
Le usano E1, il foglio "Classifica N movimenti" (D1.8), E6 minimo e la coda offline. Nessuna colonna né tabella nuova.

**Esito comune:** ogni operazione restituisce `{status, error, version}`, con `status` = `ok`, `unchanged`, `conflict` o `error`, `error` = la chiave dell'errore (null se non c'è) e `version` = la versione attuale della riga dopo l'operazione (o quella letta, in caso di conflitto; null per `not_found`).

**Conflitti e ripetizioni** (senza tabelle nuove):
- ogni operazione porta la `version` letta; se coincide l'operazione si applica;
- se la riga (o il giroconto, il conguaglio, il piano) è **già nello stato chiesto** l'esito è `unchanged` e non si scrive niente, con qualunque versione: è la stessa operazione della coda offline mandata due volte;
- altrimenti, con una versione diversa, `conflict` senza scrivere niente. Nessuna funzione forza il salvataggio: "vince l'ultima" (E1.9) la applica l'app, rileggendo e richiamando con la versione nuova;
- la `version` sale sempre quando un'operazione cambia la riga, **anche se cambiano solo quote o tag** (`line_shares` e `line_tags` non hanno le colonne comuni): la funzione aggiorna anche la riga. Quando una categoria nuova porterebbe il proprio flag 730 al posto di quello chiesto, la riga si aggiorna due volte e la versione sale di due.

**Errori:** chiavi nell'esito, mai valori nei messaggi; solo una chiamata con una forma sbagliata solleva l'errore (`invalid_ops`, `P0001`). I controlli differiti delle righe (somme, quote, categorie e tag) si eseguono dentro il blocco di ogni operazione (`set constraints all immediate`), così la loro chiave finisce nell'esito di quell'operazione.

**Riga "come appena arrivata":** `kind`, `category_id`, `transfer_id`, `settlement_id` a null, `deductible_730` ed `excluded_from_budget` a false, nessun tag, una sola quota del 100% di chi ha pagato (peso 1). `installment_plan_id` resta. Con `early_payment_on` sulla transazione, `cancel_transfer` lascia `excluded_from_budget` a true: quella spesa è di prima della data di inizio.

**Scelta delle quote** (`shares`): `{mode: 'payer_only'}` (chi ha pagato, peso 1), `{mode: 'household_default'}` (i pesi di `default_shares_at` alla data della riga, o del piano), `{mode: 'custom', weights: [{member_id, weight}]}` (pesi maggiori di zero, ogni membro una volta). Il confronto per `unchanged` usa le **proporzioni** dei pesi (peso diviso per la somma dei pesi di ciascun membro): `household_default` e `custom` equivalenti risultano uguali. Funzioni di supporto: `classification_weights(shares, on_date, payer)` e `weights_equivalent(a, b)`, security invoker.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `classify_lines(ops)` | E1 (una riga) e "Classifica N movimenti" (più righe). `ops` = da 1 a 500 elementi, ognuno con lo **stato completo voluto** della riga: `line_id`, `version`, `kind` (`expense`, `income`, `saving`, `refund`), `category_id`, `shares`, `tag_ids` (sostituiscono i tag), `deductible_730` (null = valore predefinito della categoria), `excluded_from_budget`. Restituisce `[{line_id, status, error, version}]` nello stesso ordine. **Atomica per riga, non per gruppo:** ogni riga si salva tutta o niente, le altre vanno avanti ("2 non classificati: modificati altrove"). Spesa con entrambi i segni (un importo positivo è un reso o uno storno), Entrata solo positiva, Risparmio con entrambi i segni solo con la quota di chi ha pagato, senza categoria né tag; **Rimborso senza anticipo** ("Spesa prima dell'inizio") solo positivo, senza categoria (`category_kind_mismatch`), sempre fuori dal bilancio, con le quote scelte; chi è solo coinvolto usa solo Spesa ed Entrata. Una rata si classifica anche diversamente dal piano: il collegamento al piano resta. Security invoker: stessi permessi delle scritture dirette. | sollevato: `invalid_ops`; nell'esito: `not_found` (riga che chi chiama non può modificare, o eliminata), `line_linked` (giroconto, conguaglio, anticipo, rimborso o investimento: prima si annulla l'abbinamento), `kind_not_allowed`, `saving_not_personal`, `category_required`, `category_kind_mismatch`, `category_archived`, `personal_category_not_owned` (anche una categoria che chi chiama non vede), `personal_tag_not_owned` (anche un tag che non vede), `no_members`, `member_not_eligible`, e le chiavi dei controlli differiti (`shared_line_personal_category`, `shared_line_personal_tag`, `shared_line_cash_difference`) |
| `set_line_amount(line_id, version, amount_cents)` | E1.8: cambia l'importo di una riga che non è la prima (la riga non eliminata con `position` più bassa); la differenza va alla prima riga e le quote di entrambe si ricalcolano con gli stessi pesi. Solo chi vede la transazione. `unchanged` se la riga ha già quell'importo. Security invoker. | `not_found`, `first_line`, `line_linked` (la riga o la prima riga), `invalid_amount` (zero, segno diverso dalla transazione, prima riga che resterebbe a zero o cambierebbe segno) |
| `delete_line(line_id, version)` | E1.8: eliminazione logica di una riga che non è la prima; il suo importo torna alla prima riga, le cui quote si ricalcolano. Solo chi vede la transazione. Riga già eliminata: `unchanged`. Security invoker. Dividere in righe resta `split_line`. | `not_found`, `first_line`, `line_linked` (la riga o la prima riga) |
| `cancel_transfer(transfer_id, version)` | E1.11: annulla un giroconto, `auto` o `manual`. Solo il proprietario dei conti. Mette `deleted_at`; le righe dei movimenti della banca in uscita e in entrata collegate al giroconto tornano come appena arrivate, i **movimenti manuali** del giroconto (inseriti in F2, creati da E5 o dal prelievo riconosciuto) si eliminano, così il saldo dei Contanti torna; il pagamento finanziato non si tocca, tranne quello in valuta che aveva preso gli euro dell'addebito: torna al suo importo (trigger `transfers_restore_funded_payment`). Già eliminato: `unchanged`. Security invoker. | `not_found`, `funded_payment_linked` |
| `cancel_settlement(settlement_id, version)` | E1.11: annulla un conguaglio. Solo il pagatore o il ricevente. Mette `deleted_at`; le righe collegate dei **due lati**, anche quella dell'altro membro, tornano come appena arrivate (quote scritte direttamente, con `split_cents`). Già eliminato: `unchanged`. Security definer: tocca la riga dell'altro membro; chi chiama si controlla con `current_member_id()`. La notifica all'altro membro arriva con le notifiche. | `not_found` |
| `classify_plan(plan_id, version, category_id, shares, include_classified)` | E6.2: categoria e pesi del piano (`household_default` alla data dell'acquisto se è dalla data di inizio del proprietario, altrimenti a quella data di inizio), poi le **rate arrivate e libere** (righe non eliminate del piano, senza tipo, senza giroconto, conguaglio, anticipo o rimborso) per cui `installment_plan_classifies` è vero prendono Spesa, la categoria, il suo flag 730 e i pesi del piano, come in `apply_installments`; le altre restano da classificare e si contano. Le rate già classificate **non si toccano**, salvo con `include_classified` (facoltativo, predefinito false): allora quelle senza giroconto, conguaglio, anticipo o rimborso e diverse dal piano prendono anch'esse Spesa, categoria e pesi (con la stessa categoria il flag 730 resta il loro); quelle che non possono restano com'erano. Restituisce anche `classified`, `not_classified`, `updated` e `not_updated`. `unchanged`: stessa categoria, stesse proporzioni e nessuna rata da scrivere. Solo il proprietario del conto del piano. Security definer: `installment_plan_classifies` è interna; chi chiama si controlla con `is_account_owner()`. | sollevato: `invalid_ops`; nell'esito: `not_found`, `plan_deleted`, `category_required`, `personal_category_not_owned`, `category_kind_mismatch` (solo spese), `category_archived`, `no_members`, `member_not_eligible` |
| `cancel_plan(plan_id, version)` | E6.3: annulla un piano a rate. Solo il proprietario del conto. Mette `deleted_at`; le righe delle rate non cambiano: le classificate restano come sono, le altre contano da classificare una per una. Già annullato: `unchanged`. Security invoker. | `not_found` |
| `restore_plan(plan_id, version)` | E6.3: ripristina un piano annullato (`deleted_at` null); se ha una categoria, le rate libere la prendono come in `classify_plan`. Restituisce anche `classified` e `not_classified`. Non annullato: `unchanged`. Solo il proprietario del conto. Security definer: `classify_plan_lines` è interna. | `not_found` |
| `set_manual_transfer(line_id, version, other_account_id, other_transaction_id, funded_transaction_id)` | E5.3: giroconto a mano da una riga senza collegamenti, tra due conti diversi dello stesso proprietario, non archiviati: la riga su un conto `bank`, `card` o `paypal`, l'altro conto anche Contanti o un conto manuale (E5.3, nella stessa valuta). Il verso viene dal segno della riga: un'uscita va dal suo conto all'altro, un'entrata al contrario. `other_transaction_id` (facoltativo): un movimento non eliminato dell'altro conto, nella stessa valuta, con importo opposto e uguale alla riga, data entro **±7 giorni**, libero per `transfer_movement_state` (un abbinamento annullato in passato non lo blocca). `funded_transaction_id` (facoltativo), con la regola di `apply_transfers`: solo da un'uscita verso PayPal, un movimento della banca (`source = 'bank'`) non eliminato di quel conto, con un importo **uguale o maggiore** in valore assoluto (pagamento diviso tra saldo PayPal e banca; la scelta è dell'utente, senza la condizione del conto di addebito) e la stessa valuta della riga, oppure, se la riga è in EUR, in un'altra valuta e `is_payment_convertible` (prende allora gli euro della riga, [`sincronizzazione.md`](sincronizzazione.md) 7.1), diverso da `other_transaction_id` e in nessun giroconto non eliminato (non già finanziato); la sua classificazione, un conguaglio o un giroconto annullato in passato non lo bloccano, e il pagamento non si tocca (salvo l'importo di uno in valuta). **Verso Contanti o un conto manuale:** `other_transaction_id` (facoltativo) è il lato manuale di un giroconto `manual` in attesa di questo conto (lato di questo conto vuoto, importo opposto alla riga e uguale, stessa valuta, entro ±7 giorni): il giroconto prende la riga; senza, il giroconto in attesa **unico** con queste condizioni (con più di uno `transfer_side_not_valid`: si sceglie in E5); se non c'è, si crea il **lato manuale** sull'altro conto (importo opposto, stessa data, inserito da chi chiama) e il giroconto ha i due lati; nessun pagamento finanziato (`transfer_side_not_valid`). Crea il giroconto `manual`; la riga e la riga unica dell'altro movimento prendono `kind = 'transfer'` e il giroconto, nessuna categoria, flag a false, nessun tag, quota del 100% di chi paga. `unchanged`: la riga è già in un giroconto manuale con gli stessi conti e gli stessi lati. Si annulla con `cancel_transfer`. Security definer: `transfer_movement_state` è interna; chi chiama si controlla con `can_see_transaction()`. | `not_found`, `line_linked`, `account_not_allowed` (anche una riga senza conto o su un conto non ammesso), `transfer_side_not_valid` |
| `set_manual_settlement(line_id, version, other_member_id, settlement_id)` | E5.3: conguaglio a mano dalla riga **unica** di un movimento di chi chiama (pagato da lui, su un suo conto), senza collegamenti, non una rata, in **EUR**. Il verso viene dal segno: un'uscita è un pagamento di chi chiama a `other_member_id`, un'entrata il contrario. `other_member_id`: un membro attivo della stessa casa, diverso da chi chiama. Con `settlement_id` (facoltativo) il movimento diventa il lato libero di quel conguaglio: non eliminato, stessa coppia e verso, stesso importo e valuta; importo, data e origine non cambiano. Senza, un conguaglio nuovo con la data del movimento, creato da chi chiama, con `origin` dal conto: `paypal`, `bank_transfer` per banca e carta, `manual` per Contanti e conti manuali. Il movimento non deve essere un lato di un conguaglio o di un giroconto non eliminati (un abbinamento annullato in passato non lo blocca). La riga prende `kind = 'settlement'` e il conguaglio, nessuna categoria, flag a false, nessun tag, quota del 100% di chi paga. `unchanged`: la riga è già in un conguaglio non eliminato con quel membro e in quel verso (e, se dato, quel conguaglio). Si annulla con `cancel_settlement`. Security definer: scrive il conguaglio con i lati e prende il lock dei due membri; chi chiama si controlla con `current_member_id()`. | `not_found` (anche un movimento pagato da altri), `line_linked`, `kind_not_allowed` (più righe, una rata, importo zero), `currency_not_supported`, `account_not_allowed`, `member_not_eligible`, `settlement_side_not_valid` |

### Movimenti manuali (`inserimento.md`)
Inserimento, eliminazione e unione dei movimenti manuali. Esito come sopra (`{status, error, version}`, con la `version` della transazione); `unchanged` per un'operazione già fatta. Chiavi d'errore nell'esito, mai valori.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `save_manual_movement(movement)` | F2: salva una **Spesa**, un'**Entrata** o un **Giroconto** in una transazione. `movement` = `{id, kind, amount_cents, movement_date, account_id, …}`: `id` generato sul dispositivo (**idempotente**: un id già salvato dà `unchanged`), importo positivo (il segno viene dal tipo), data non oltre domani (un giorno di tolleranza per i fusi). Spesa ed Entrata: `account_id` = Contanti o un conto manuale di chi chiama, non archiviato; per una spesa **pagata da un altro membro** (`paid_by_member_id`) nessun conto; `category_id`, `shares`, `tag_ids` come `classify_lines`, che classifica la riga (stesse regole e chiavi); `counterparty` = descrizione facoltativa. `movement_time` facoltativa per tutti i tipi, `HH:MM`. Giroconto: `account_id` (Da) e `to_account_id` (A) di chi chiama, diversi, non archiviati, stessa valuta, **almeno uno Contanti o manuale**; un movimento manuale per ogni lato Contanti o manuale (`id` e, se servono due lati, `pair_id`) e il giroconto `manual`, con il lato di un conto della banca vuoto (lo collega `eb-sync`, `sincronizzazione.md` 7.4, o E5). Il movimento nasce classificato. Security invoker. | sollevato: `invalid_movement` (forma); nell'esito: `member_not_eligible`, `payer_not_allowed` (un altro pagatore con un conto o non per una spesa), `account_not_allowed`, `movement_in_future`, `movement_before_start_date`, `transfer_already_recorded` (un prelievo dello stesso importo verso gli stessi Contanti già riconosciuto dal codice della banca, a ±3 giorni) e le chiavi di `classify_lines` |
| `delete_manual_movement(transaction_id, version)` | E1.10: elimina (`deleted_at`) un movimento manuale che chi chiama vede (uno separato perde `merged_into_id`); uno in un giroconto annulla il giroconto (`cancel_transfer`, che elimina anche l'altro lato manuale); un rimborso si scollega e il suo anticipo si riapre per quell'importo. Già eliminato: `unchanged`. Security invoker. | `not_found`, `line_linked` (conguaglio o anticipo aperto) |
| `move_manual_to_cash(transaction_id, version)` | "Sposta sui miei Contanti" (F-6): una spesa senza conto pagata da chi chiama, non eliminata, va sui suoi Contanti. Già lì: `unchanged`. Security invoker. | `not_found` (anche per chi l'ha solo inserita), `account_not_allowed` |
| `separate_manual_movement(transaction_id, version)` | "Non è la stessa spesa" (F-7): `transaction_id` è il movimento della banca, di un conto di chi chiama; il manuale unito torna com'era (non eliminato, `merged_into_id` resta: l'unione non si rifà), il movimento della banca torna a una riga come appena arrivata e la sua `version` sale (sale anche all'unione: una chiamata con la versione letta prima è un conflitto). Già separato: `unchanged`. Security definer: il manuale può averlo inserito un altro membro; chi chiama si controlla con `is_account_owner()`. | `not_found`, `line_linked` |

### Anticipi e rimborsi (`dettaglio.md`, E4, E5.3 e Rimborsi; `riepilogo-saldi.md`, C3)
Esito come sopra. Tutte security invoker, `execute` solo ad `authenticated`: valgono le regole di accesso di righe, contatti e anticipi. Solo in **EUR**. Le quote di un rimborso sono sempre quelle del suo anticipo.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `save_advance(advance)` | E4: una riga in uscita senza collegamenti diventa un **anticipo**, o un anticipo aperto cambia. `advance` = `{line_id, version, contact_id, expected_cents, advance_line_id, category_id, shares, tag_ids, deductible_730}`: `contact_id` dalla propria rubrica, non archiviato (o quello che l'anticipo ha già); `category_id` facoltativa, di spesa; `shares` come `classify_lines`; `deductible_730` facoltativo (senza, resta quello della riga, o quello della categoria se cambia; sempre falso senza categoria). Con `expected_cents` minore della riga, la riga **si divide**: l'anticipo è la riga nuova `advance_line_id` (generata sul dispositivo) e il resto rimane com'era, anche da classificare; solo chi vede la transazione, mai una rata. Un anticipo aperto cambia persona, categoria, tag e flag 730; le quote solo **senza rimborsi**; l'importo mai (si toglie e si rifà). Una spesa nata da "Trasforma in spesa" può tornare anticipo. `version` restituita: quella della riga dell'anticipo. | sollevato: `invalid_advance` (forma); nell'esito: `not_found`, `line_linked`, `kind_not_allowed` (non un'uscita), `currency_not_supported`, `invalid_amount`, `split_not_allowed`, `contact_not_valid`, `advance_has_refunds`, e le chiavi di `classify_lines` per categoria, tag e quote |
| `clear_advance(line_id, version)` | E4 "Non rimborsabile": elimina l'anticipo; la riga torna Spesa, o da classificare se non ha categoria; il flag 730 resta. Senza un anticipo aperto: `unchanged`. | `not_found`, `advance_has_refunds` |
| `link_refund(line_id, version, advance_id, amount_cents, refund_line_id, rest)` | E5.3 e C3: una riga in entrata di un movimento di chi chiama, senza collegamenti, diventa il **rimborso** di un anticipo che può modificare: `kind = 'refund'`, senza categoria né tag, con le quote dell'anticipo. Se `amount_cents` è minore della riga, la riga si divide: il rimborso è la riga nuova `refund_line_id`, il resto rimane com'era (per un altro anticipo) o, con `rest` = `{category_id, shares, tag_ids}`, diventa Entrata. Già collegata: `unchanged`. | `not_found`, `line_linked`, `kind_not_allowed`, `currency_not_supported`, `invalid_amount`, `advance_not_found`, `advance_not_open`, `refund_exceeds_residual`, `member_not_eligible` (un membro delle quote è uscito, o non era ancora entrato alla data del rimborso), e le chiavi di `classify_lines` per il resto |
| `cancel_refund(line_id, version)` | E1.11 "Annulla il rimborso": la riga torna come appena arrivata e l'anticipo si riapre per quell'importo. Solo chi ha ricevuto il rimborso. Non in un rimborso: `unchanged`. | `not_found` |
| `save_cash_refund(id, advance_id, amount_cents, movement_date)` | C3 "Ricevuto in contanti": un movimento manuale sui Contanti di chi chiama, con il nome della persona come descrizione, collegato con `link_refund`. `id` generato sul dispositivo: due volte lo stesso, `unchanged`. Si elimina con `delete_manual_movement`. `version` restituita: quella della transazione. | `member_not_eligible`, `invalid_amount`, `movement_in_future`, `movement_before_start_date`, `account_not_allowed`, `invalid_movement_id` (id già usato per altro), e le chiavi di `link_refund` |
| `write_off_advance(advance_id, version, category_id, expense_line_id)` | C3 "Trasforma in spesa": quello che resta diventa Spesa con quella categoria e le quote (anche di chi è uscito), i tag e, se la categoria è la stessa, il flag 730 dell'anticipo. `version` è quella dell'**anticipo**, che sale a ogni rimborso: uno arrivato nel frattempo è un conflitto. **Senza rimborsi** diventa Spesa tutta la riga e l'anticipo si chiude con `written_off_at`. **Con rimborsi** la riga si divide: la spesa è la riga nuova `expense_line_id`, l'anticipo resta chiuso per la parte rimborsata; solo chi vede la transazione, mai una rata. Già chiuso: `unchanged`. | `not_found`, `split_not_allowed`, `invalid_line_id`, e le chiavi di `classify_lines` |
| `advance_residual(advance_id)` | Quanto resta da avere, in centesimi; 0 se chiuso, null se chi chiama non lo vede. | — |

L'unione automatica e il collegamento del lato della banca li fa il server dopo ogni sincronizzazione (`apply_manual_matches`, `sincronizzazione.md` 7.4).

Gli id delle transazioni **restano** su giroconti e conguagli annullati: così `transfer_movement_state` e `settlement_movement_state` li vedono come annullati e il server non ricrea l'abbinamento. Le funzioni che toccano gli abbinamenti (`cancel_transfer`, `cancel_settlement`, `classify_plan`, `set_manual_transfer`, `set_manual_settlement`) prendono lo stesso lock dei membri usato dagli abbinamenti automatici. `execute` solo ad `authenticated`.

## 6. Quote

### Calcolo dei centesimi (`split_cents`)
1. Per ogni membro: quota esatta = importo × peso / somma dei pesi; parte intera verso zero.
2. I centesimi che mancano si assegnano uno per volta ai **resti più grandi**.
3. A parità di resto: prima chi ha pagato, poi il membro con `joined_at` più vecchio, poi l'`id` più piccolo.

Esempio: 10,00 € tra Anna, Bruno e Carla a pesi 1:1:1 pagati da Bruno → Bruno 3,34, Anna 3,33, Carla 3,33. L'app usa lo stesso algoritmo solo per l'anteprima; i casi di test sono gli stessi in Dart e in SQL.

### Funzioni
| Funzione | Cosa fa |
|---|---|
| `set_line_shares(line_id, shares)` | `shares` = elenco di `{member_id, weight}`. Sostituisce le quote della riga e calcola i centesimi. Possono chiamarla chi vede la transazione e chi è coinvolto nella riga. Errori: `no_members`, `member_not_eligible` (uscito o con la data di inizio successiva alla riga). |
| `split_line(line_id, parts)` | `parts` = elenco di `{id, amount_cents}` con gli id generati sul dispositivo. Divide una riga in più righe: ogni parte è una **riga nuova che eredita** tipo, categoria, flag e pesi della riga da cui nasce, e la riga di partenza **tiene il resto** del suo importo (le parti hanno il segno della riga e non ne prendono tutto l'importo). Una seconda chiamata con gli stessi id non fa niente. Solo chi vede la transazione. Errore: `invalid_parts`. |
| `default_shares_at(date)` | Pesi predefiniti della casa validi a quella data (data della spesa), senza i membri usciti e quelli con la data di inizio successiva. |
| `set_default_shares(valid_from, weights)` | Nuova versione delle quote predefinite da quella data. Errori: `not_member`, `no_members`, `member_not_eligible`. |

Se cambia l'importo di una riga, i centesimi si ricalcolano con gli stessi pesi.

### `default_share_sets` e `default_share_weights`
- `default_share_sets`: `id`, `household_id`, `valid_from` (date), `reason` (`household_created`, `member_joined`, `manual`), `member_id` null (per `member_joined`), `created_by_member_id`, comuni. Unico (`household_id`, `valid_from`): una seconda modifica nello stesso giorno sostituisce la prima.
- `default_share_weights`: `set_id`, `member_id`, `weight` > 0.
- **Trigger:** alla creazione della casa una versione con il solo creatore; all'ingresso di un membro una versione con **pesi uguali per tutti i membri attivi, valida dalla data di inizio del nuovo membro**. Se il membro sposta la propria data di inizio, la versione si sposta con lei (e sostituisce una versione già in quella data); il membro entra con peso 1 anche nelle versioni successive create prima del suo ingresso, che non potevano comprenderlo.
- RLS: **select** i membri attivi; scrittura con le funzioni e i trigger.

## 7. Visibilità (riassunto delle regole RLS)

| Dato | Chi lo vede |
|---|---|
| Profilo (nome, foto, PayPal.Me) | il proprietario e i membri attivi della stessa casa |
| Impostazioni dell'account, dispositivi, email PayPal, credenziali | solo il proprietario (credenziali e grezzo: solo il server) |
| Conti, saldi, connessioni, transazioni | solo il proprietario del conto |
| Riga e quote | chi ha pagato e chi ha una quota; il proprietario della transazione |
| Nota di una riga | chi vede la transazione e chi ha una quota sulla riga; mai gli altri, nemmeno per un'entrata visibile |
| Riga di un'entrata | anche gli altri membri attivi, se chi la riceve ha `show_income = true` e la data della riga è dalla **data di inizio di chi guarda** |
| Conguaglio | i due membri coinvolti; gli altri ne vedono solo l'effetto sui saldi netti |
| Saldi netti di tutti i membri | tutti i membri attivi, **solo con `member_balances()`**: nessuna riga in più diventa visibile |
| Proprie spese per mese | chi chiama, **solo con `my_spending_by_month()`**: le sue quote e le altre quote delle stesse righe, nessuna riga in più diventa visibile |
| Categorie e tag condivisi | tutti i membri attivi; personali solo il proprietario |
| Scelte sulle spese ricorrenti | solo il proprietario |
| Salvadanaio e versamenti | i membri del salvadanaio; mai i saldi dei conti |
| Anticipi | come la riga da cui nascono |
| Investimenti, operazioni, prezzi e PAC | solo il proprietario |

Nessuna tabella espone il totale di una transazione a chi non ne è il proprietario.

## 8. Categorie e tag

### `categories`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | |
| `parent_id` | uuid null | null = macro |
| `name` | text | |
| `kind` | text | `expense` o `income` |
| `scope` | text | `shared` o `personal` |
| `owner_member_id` | uuid null | solo per `personal` |
| `system_key` | text null | `cash_difference` per la Differenza di cassa |
| `deductible_730_default` | bool | |
| `position` | smallint | |
| `archived_at` | timestamptz null | |
| `merged_into_id` | uuid null | |
| comuni | | |

Vincoli: una macro è sempre condivisa; una personale è sempre una sottocategoria (anche sotto una macro condivisa); nome unico tra le condivise non archiviate con lo stesso padre e lo stesso tipo (senza maiuscole e minuscole: spese ed entrate hanno entrambe una Varie); le categorie di sistema non si archiviano, non si uniscono e non diventano personali. Mai cancellate.
Seed: alla creazione della casa un trigger copia l'elenco iniziale di [`categorie.md`](categorie.md) (spese ed entrate, con il flag 730 e le due Differenza di cassa). Una categoria aggiunta dopo all'elenco arriva anche nelle case esistenti con la sua migrazione (Rimborsi, `20270101190000`), salvo in quelle che ne hanno già una condivisa con lo stesso nome, anche archiviata.
**Differenza di cassa:** due categorie di sistema condivise (spesa ed entrata, sotto Varie). Il contante è personale: una riga che le usa ha solo la quota di chi ha pagato (`shared_line_cash_difference`).
RLS: condivise → **select**, insert e update i membri attivi; personali → solo il proprietario. **Promozione** a condivisa: update di `scope` dal proprietario (con il controllo del nome); una condivisa non torna personale.
Una categoria di sistema tiene nome e macro; una categoria non va sotto una macro archiviata. `archived_at` lo cambia solo `archive_category`.
Funzioni:
- `merge_categories(from_id, into_id)`: sposta tutte le righe (anche quelle che chi chiama non vede) e i piani a rate, e archivia la categoria unita. Errori: `not_member`, `category_not_mergeable` (stessa categoria, tipi diversi, condivisa in una personale, di sistema, archiviata, macro con sottocategorie, non visibile a chi chiama).
- `archive_category(category_id, archived)`: archivia una categoria, con le sue sottocategorie se è una macro (anche le personali degli altri membri), o la ripristina: una macro riporta quelle archiviate con lei (stesso `archived_at`, non unite), una sottocategoria la sua macro. Già nello stato chiesto: nessun cambio. Errori: `not_member`, `category_not_archivable` (non visibile a chi chiama, di sistema o macro che ne contiene una), `23505` se intanto una condivisa ha preso il nome.

### `tags` e `line_tags`
- `tags`: `id`, `household_id`, `name`, `scope` (`shared`, `personal`), `owner_member_id` null, `archived_at`, comuni. Stesso modello delle categorie: condivisi o personali, mai cancellati, solo archiviati.
- `merge_tags(from_id, into_id)`: ogni riga con il primo tag (anche quelle che chi chiama non vede) prende il secondo, una volta sola, con la versione aumentata; il primo si archivia. Errori: `not_member`, `tag_not_mergeable` (stesso tag, condiviso in un personale, archiviato, non visibile a chi chiama).
- `line_tags`: (`line_id`, `tag_id`) PK. Una riga condivisa ha solo tag condivisi. RLS: **select** se si vedono la riga e il tag; insert e delete da chi può modificare la riga.

## 9. Giroconti e rate

### `transfers`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | |
| `from_account_id`, `to_account_id` | uuid | diversi, dello stesso proprietario |
| `out_transaction_id`, `in_transaction_id` | uuid null | **entrambe facoltative**, almeno una presente (verso PayPal manca l'entrata) |
| `funded_transaction_id` | uuid null | pagamento PayPal finanziato dall'addebito: con lo stesso importo o, se il resto viene dal saldo PayPal, con un importo maggiore in valore assoluto (sincronizzazione 7.1; E5) |
| `funded_amount_cents`, `funded_currency` | bigint null, text null | importo e valuta del pagamento in valuta prima di prendere gli euro dell'addebito (sincronizzazione 7.1); null se non convertito |
| `origin` | text | `auto` (riconosciuto dal server) o `manual` |
| `deleted_at` | timestamptz null | annullare un giroconto riconosciuto in automatico |
| comuni | | |

Le righe delle transazioni collegate hanno `kind = 'transfer'` e `transfer_id`. Vale per ricariche, addebito della carta di credito, banca → PayPal, PayPal → banca (mai un'entrata), prelievi (conto → contanti). Un giroconto inserito a mano verso o da un conto della banca (prelievo, versamento) ha solo il **lato manuale** finché `eb-sync` non collega il movimento della banca (`sincronizzazione.md` 7.4) o lo si collega da E5; un prelievo riconosciuto dal codice `CWDL` è un giroconto `auto` con il lato dei Contanti creato dal server.
RLS: tutto con `is_account_owner(from_account_id)`. Annullare un giroconto: `cancel_transfer`; giroconto a mano: `set_manual_transfer` (sezione 5, "Funzioni della classificazione").

### `installment_plans`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id`, `account_id` | uuid | |
| `merchant` | text | |
| `total_cents` | bigint | positivo |
| `installments_count` | smallint | |
| `purchase_date` | date | anche precedente alla data di inizio |
| `purchase_raw_id` | uuid null | → `bank_raw_transactions`: l'acquisto da cui nasce il piano |
| `installments_before_start` | smallint | rate addebitate prima della data di inizio (fuori dal bilancio), per mostrare "2/3 pagate" |
| `next_due_date` | date null | |
| `category_id` | uuid null | categoria del piano, ereditata da ogni rata |
| `status` | text | `active`, `completed` |
| `deleted_at` | timestamptz null | |
| comuni | | |

`installment_plan_shares` (`plan_id`, `member_id`, `weight`): pesi del piano; ogni rata li copia con `set_line_shares`. L'acquisto non è un movimento e non entra nel bilancio; **contano le rate** con data dalla data di inizio del membro proprietario del conto. RLS: il proprietario del conto e i membri con un peso sul piano. Categoria e pesi del piano, con le rate arrivate e libere: `classify_plan` (sezione 5, "Funzioni della classificazione").

## 10. Conguagli e saldi

### `settlements`
| Colonna | Tipo | Note |
|---|---|---|
| `id` | uuid PK | |
| `household_id` | uuid | |
| `payer_member_id`, `payee_member_id` | uuid | diversi |
| `amount_cents` | bigint | > 0 |
| `currency` | char(3) | |
| `settled_on` | date | ≥ data di inizio di entrambi |
| `origin` | text | `paypal`, `manual` ("Segna come pagato"), `bank_transfer` |
| `payer_transaction_id`, `payee_transaction_id` | uuid null | **lati facoltativi**; unici tra i conguagli non eliminati (indici parziali): un movimento di un conguaglio annullato si collega a mano a un altro |
| `created_by_member_id` | uuid null | null se creato dal server |
| `expense_line_id` | uuid null | **spesa di riferimento**, facoltativa e solo informativa (it6-8): una riga `expense` non eliminata della casa, pagata da uno dei due membri e con una quota dell'altro, così la vedono entrambi (altrimenti `expense_not_valid`, controllato quando cambia); `on delete set null`; non sposta i saldi |
| `deleted_at` | timestamptz null | |
| comuni | | |

Il primo lato che arriva crea il conguaglio; il secondo (stessa coppia, stesso importo e valuta, data entro ±3 giorni, lato libero) **si collega** a quello. L'abbinamento lo fa il server.
Pagatore, ricevente e chi lo crea sono membri attivi della casa, con la data di inizio non successiva a `settled_on`, anche dal server (`member_not_eligible`); ogni lato è un movimento del suo membro. Quando il server ha collegato almeno un lato, dall'app importo e data non cambiano più (`settlement_linked`); l'eliminazione resta possibile.
RLS: **select**, insert e update solo il pagatore e il ricevente. Dall'app solo conguagli `manual`, creati da uno dei due; cambiano solo importo, data, spesa di riferimento ed eliminazione (la spesa anche con un lato collegato); i lati li collega il server o, da E5, `set_manual_settlement`. Annullare un conguaglio con le righe dei due lati: `cancel_settlement` (sezione 5, "Funzioni della classificazione").

### `initial_balances` — saldo iniziale tra i membri
`household_id`, `member_id`, `amount_cents` (con segno: positivo = credito), `set_by_member_id`, comuni; PK (`household_id`, `member_id`).
- Funzione `set_initial_balances(balances)`: riguarda solo i membri attivi con la data di inizio uguale a quella della casa (gli altri: `member_not_eligible`); `balances` è un elenco con ogni membro al massimo una volta (altrimenti `invalid_balances`); i mancanti valgono zero; **somma zero** obbligatoria (`initial_balance_not_zero_sum`); chi chiama è un membro attivo (`not_member`). Ogni chiamata riscrive le righe di tutti quei membri, così la versione di ciascuna sale di uno: l'app ci applica la regola dei conflitti.
- **"Nessun saldo da riportare"** = la stessa funzione con tutti gli importi a zero. La voce "Per iniziare" è fatta quando esistono le righe.
- La usano qualunque membro e le correzioni da Saldi (regola dei conflitti).
- RLS: **select** i membri attivi; scrittura solo con la funzione.

### `member_balances()` — saldo netto per membro
Restituisce `member_id`, `net_cents` per la casa di chi chiama (security definer). Per ogni membro:

```
net = Σ righe pagate da lui (−amount_cents)
    + Σ sue quote (amount_cents)
    + Σ conguagli versati − Σ conguagli ricevuti
    + saldo iniziale
```

- Solo righe e transazioni non eliminate, in EUR (le altre valute restano fuori finché sono rimandate), e conguagli non eliminati, in EUR.
- Restituisce tutti i membri della casa, anche quelli usciti, così la somma resta zero.
- Positivo = credito. Le righe "Mia" si annullano da sole, quindi inbox, giroconti e righe di tipo Conguaglio non spostano il saldo; anticipi e rimborsi seguono le loro quote.
- La somma dei saldi netti di una casa è sempre zero (test).
- Il **piano dei pagamenti** (chi deve di più paga chi deve ricevere di più) si calcola nell'app dai saldi.

### Funzioni di lettura (hub, Movimenti, Riepilogo)
I numeri dell'hub, con **una sola definizione** per l'hub, il badge di Movimenti e il Riepilogo. Tutte `stable`, con `search_path` vuoto, `execute` solo ad `authenticated`; agiscono solo sul membro attivo di chi chiama (`current_member_id()`), senza parametri con un id di membro; **senza casa** danno 0 o, per i mesi, righe a zero. Errori solo come chiavi.

| Funzione | Restituisce | Errori |
|---|---|---|
| `visible_line_ids(from_date)` | Gli id delle righe che chi chiama vede (`can_see_line`) da una data, non eliminate né di un movimento eliminato: quelle che la cache dell'app tiene. Eliminare un movimento segna solo la transazione, che chi è solo coinvolto non legge: per questo è security definer. | — |
| `unclassified_count()` | **Da classificare**, numero esatto (il "99+" lo fa l'app). Somma di: le **transazioni** di chi chiama (`paid_by_member_id`; con un conto è il proprietario), non eliminate, con almeno una riga non eliminata senza `kind` che non è collegata (`transaction_lines.installment_plan_id`) a un piano non eliminato senza categoria; i **piani a rate** dei suoi conti, non eliminati, senza categoria, **qualunque sia lo stato** (anche `completed`, anche nati prima della data di inizio). Un piano conta **1** al posto delle sue rate; la rata senza tipo di un piano eliminato conta con la sua transazione. Security invoker: legge con le policy di chi chiama. | — |
| `my_spending_by_month(today, months)` | "Le tue spese": `month` (primo giorno del mese), `shared_cents`, `personal_cents` per ognuno degli ultimi `months` mesi (predefinito 6) **compreso quello di `today`**, dal più vecchio, anche a zero. `today` è la data locale del telefono (il server è in UTC). Contano le **proprie quote** delle righe `expense` non eliminate, con `excluded_from_budget = false`, con la data nel mese e dalla propria data di inizio, di transazioni non eliminate e in EUR (le altre valute restano rimandate). Spese in positivo, `-sum(amount_cents)` delle quote: un reso classificato come spesa riduce il totale. **Personali** = righe con la sola quota di chi chiama, pagate da lui (Mia); **Condivise** = tutte le altre righe con una sua quota (con altri membri, o pagate da un altro solo per lui); nessuna sovrapposizione. Le righe pagate per altri senza una propria quota non contano. Security definer, come `member_balances()`: legge solo le quote di chi chiama, le altre quote delle stesse righe (che vede, avendo una quota) e della transazione solo `deleted_at` e `currency`; con le policy, `can_see_line()` girerebbe su ogni quota di sempre. | `invalid_months` (fuori da 1–12 o null), `invalid_date` (`today` null) |
| `my_accounts()` | Una riga per conto di chi chiama, anche archiviato o escluso dal totale: `account_id`, `balance_cents`, `balance_type` e `balance_fetched_at` del saldo mostrato, con le regole di `my_accounts_total()`; nessuna riga per un conto senza saldo in EUR (contanti e manuali: tipo e data null). Security invoker. | — |
| `my_accounts_total()` | Totale in centesimi di EUR dei conti di chi chiama (`owner_member_id`), non archiviati e non esclusi dal totale: la somma di `my_accounts()`, così riga e totale non divergono. **Conti delle banche** (`bank`, `card`, `paypal`): il saldo in EUR di `account_balances` del tipo `preferred_balance_type`; se è null o il conto non ha un saldo in EUR di quel tipo, il primo presente tra `ITAV`, `CLAV`, `XPCD`, `ITBD`, `CLBD`, poi qualunque altro tipo in ordine alfabetico; senza un saldo in EUR, 0. Il saldo negativo di una carta resta negativo; PayPal solo in EUR. **Contanti e manuali** in EUR: `coalesce(opening_balance_cents, 0)` + `amount_cents` delle transazioni del conto non eliminate e in EUR; in un'altra valuta, 0. Security invoker. | — |

### Grafici di andamento ([`grafici.md`](grafici.md))
Una riga per linea, con il primo giorno e **un valore per ogni giorno** fino a `today` (il giorno del dispositivo, al massimo domani) in un array: l'API dà al massimo 1.000 righe. L'ultimo valore è il numero mostrato. Nessuna riga senza dati. `estimated_until` = ultimo giorno con una parte calcolata dai movimenti. `change_cents`: la variazione di un periodo è il suo ultimo valore meno quello del giorno prima del periodo, o meno il primo della linea se prima non c'è niente. Tutte **security definer**, solo per il membro attivo di chi chiama e con il proprietario controllato dentro (le policy, riga per riga su anni di dati, costano secondi); `execute` solo ad `authenticated`.

| Funzione | Restituisce |
|---|---|
| `my_account_history(account_id, today)` | H2: `first_day`, `cents`, `estimated_until`. Niente per un conto senza saldo in EUR, di un altro membro o eliminato. |
| `my_investment_history(investment_id, today)` | H7, anche archiviato: `first_day`, `cents`, `cost_cents`, `change_cents` (senza acquisti, vendite e posizione iniziale). |
| `my_wealth_history(today)` | H1: una riga per `kind` = `accounts`, `investments`, `net_worth`, con `first_day`, `cents`, `cost_cents` (solo `investments`), `change_cents` (null per `accounts`: vale `cents`), `estimated_until`. |
| `my_piggy_bank_history(piggy_bank_id, today)` | C4.1: `first_day`, `cents`; solo ai membri del salvadanaio. |

Interne, senza `execute` per nessun ruolo: `chart_end`, `account_days`, `investment_days`.

### Analisi e Report ([`analisi.md`](analisi.md))
**`recurring_choices`:** (`member_id`, `counterparty_key`) PK, `recurring`, `updated_at`: che cosa ha detto una persona di un esercente, "Segna come ricorrente" (true) o "Non è ricorrente" (false). `counterparty_key` è la controparte in minuscolo e senza spazi doppi. RLS: **select** solo il proprietario; scrive solo `set_recurring`. Con il membro si cancella a cascata.

Tutte agiscono sul membro attivo di chi chiama, senza parametri con un id di membro, `execute` solo ad `authenticated`. Sono **security definer**, come `my_spending_by_month()`: chi è solo coinvolto in una riga non legge la transazione, quindi con le sue policy non si potrebbero escludere i movimenti eliminati o in valuta. Restituiscono solo righe che chi chiama vede già (stesse regole di `can_see_line`). Contano le righe `expense` (e `income`) non eliminate, con `excluded_from_budget = false`, in EUR, dalla data di inizio di chi chiama; spese in positivo. **Condivise** e **Personali** come in `my_spending_by_month()`.

| Funzione | Restituisce | Errori |
|---|---|---|
| `my_analysis(from_date, to_date, today)` | jsonb con `whole` (condivise a importo intero), `own` (condivise, la propria quota), `personal` (tutte le proprie quote), `income` e `left_cents`. Ognuna delle tre viste: `cents`, `difference_cents` (speso fino a oggi meno la media dei mesi prima; null se il periodo non è un mese o non ci sono mesi interi prima), `year_ago_cents` e `year_difference_cents` (stesso periodo dell'anno prima, null se comincia prima della data di inizio), `months` (i mesi del trimestre in cui finisce il periodo, fino a quello in corso), `categories` (`id`, `name`, `cents`, `difference_cents`, per macro). `income`: `own_cents`, `cents` (la casa, solo ciò che chi chiama vede), `partial` (un altro membro non mostra le sue), `members` con le singole entrate; la categoria personale di un altro membro compare come la sua macro. `left_cents`: entrate proprie meno `personal`, null finché nel periodo non c'è un'entrata propria. | `invalid_period`, `not_member` |
| `my_open_installments()` | I piani a rate ancora da pagare (non annullati né finiti) del proprietario e di chi ha un peso: esercente, `is_owner`, `shared`, rate pagate e totali, quanto manca e la prossima rata (data, importo), intero e propria parte. Stessi numeri di E6. | — |
| `my_recurring(today)` | Le spese ricorrenti, riconosciute o segnate a mano: esercente, `shared`, importo tipico (intero e propria quota), cadenza in mesi, prossima data, `manual`, ultimi 3 addebiti. | — |
| `set_recurring(counterparty, recurring)` | Salva la scelta della persona per un esercente; `recurring` null la toglie e torna a valere la regola automatica. | `not_member`, `invalid_counterparty` |
| `my_tag_spending()` | Una riga per tag visibile a chi chiama, anche archiviato, con almeno una spesa: primo e ultimo giorno, totale intero e propria quota, categorie. | — |
| `my_deductions(year)` | Le spese con `deductible_730` dell'anno, anche fuori dal bilancio, e gli anticipi meno i loro rimborsi, per chi ha pagato e per categoria, a importo intero, con il numero di spese: tutte quelle pagate da chi chiama, degli altri solo quelle in cui ha una quota. Una macro tutta detraibile (Salute) è una riga sola. | `invalid_year` |

Interne, senza `execute` per nessun ruolo: `analysis_lines`, `analysis_income`, `analysis_spending`, `member_part`, `counterparty_key`.

### `paypal_emails`
`id`, `user_id`, `email` (minuscolo, **unica**: una persona per email), `source` (`linked_account`, `manual`), comuni.
RLS: tutto solo il proprietario; il riconoscimento dei conguagli la legge solo lato server.

## 11. Salvadanai, anticipi e investimenti

- **`piggy_banks`:** `id`, `household_id`, `name`, `target_cents` null, `created_by_member_id`, `archived_at`, comuni.
- **`piggy_bank_members`:** (`piggy_bank_id`, `member_id`).
- **`piggy_bank_entries`:** `id`, `piggy_bank_id`, `member_id`, `account_id` null, `kind` (`virtual` = quota accantonata sullo stesso conto; `real` = riga di tipo Risparmio, con `transaction_id` e `line_id`), `line_id` (solo e sempre se `real`; una riga sta in un solo salvadanaio), `amount_cents` (negativo = prelievo dal salvadanaio), `entry_date`, `deleted_at`, comuni.
- RLS: i membri del salvadanaio vedono salvadanaio, membri e versamenti (l'id del conto non dà accesso al conto). `account_id`, `transaction_id` e `line_id` non si leggono dalle tabelle: li dà `my_piggy_banks`, solo sulle proprie voci. Le scritture passano solo dalle funzioni; un versamento lo crea solo il membro stesso, sui propri conti.
- Chi crea un salvadanaio ne diventa il primo membro; ogni membro del salvadanaio lo rinomina o lo archivia e aggiunge o toglie membri (nessun ruolo). Creatore, membri e autori dei versamenti sono membri attivi della casa, e un versamento è di un membro del salvadanaio, anche dal server (`member_not_eligible`).
- **La voce segue la riga** (trigger): importo (con il segno opposto) e data cambiano con la riga; se la riga non è più Risparmio, o il movimento si elimina o non è più in euro, la voce si elimina.
- **Funzioni** (`security definer`, solo per i membri del salvadanaio; esito `{status, error, version}`):
  - `my_piggy_banks(today)`: i propri salvadanai, anche archiviati, dall'attività più recente, con membri, totale, quanto ha messo ciascuno, voci e totale a fine mese dal primo versamento a oggi;
  - `save_piggy_bank(piggy_bank_id, version, name, target_cents, member_ids)`: crea (`version` null) o modifica; `piggy_bank_last_member`, `member_not_eligible`;
  - `archive_piggy_bank(piggy_bank_id, version, archived)`;
  - `save_piggy_bank_entry(entry_id, version, piggy_bank_id, account_id, amount_cents, entry_date)` e `delete_piggy_bank_entry(entry_id, version)`: solo le proprie voci virtuali; `piggy_bank_archived`, `account_not_allowed`, `entry_in_future`, `not_enough_saved` (si preleva al massimo quello che si è messo);
  - `link_saving(line_id, piggy_bank_id)`: collega, sposta o (null) scollega una propria riga in euro di tipo Risparmio, o da classificare, che diventa Risparmio; `line_not_linkable`, `piggy_bank_archived` (anche per togliere una riga da un salvadanaio archiviato di cui si fa parte).

**Persone esterne e anticipi:**
- **`contacts`:** `id`, `household_id`, `owner_member_id`, `name`, `archived_at`, comuni. Rubrica **personale**: solo il proprietario, membro attivo della casa (`member_not_eligible`).
- **`advances`:** `id`, `line_id` (unico: la riga rimborsabile da terzi), `contact_id`, `contact_name` (copiato, così lo vedono gli altri coinvolti), `expected_cents`, `written_off_at` (diventata spesa normale), comuni.
- **`advance_repayments`:** `advance_id`, `line_id` (riga del rimborso, **unica**: un rimborso è di un solo anticipo), `amount_cents`.
- **Vincoli, controllati a fine transazione** per le righe e i movimenti non eliminati, anche dal server: una riga ha `kind = 'advance'` se e solo se ha un anticipo aperto (`written_off_at` null), un'uscita in EUR con `expected_cents` = tutta la riga (`invalid_advance`); la riga di un rimborso ha `kind = 'refund'` ed è un'entrata in EUR con `amount_cents` = tutta la riga (`invalid_refund`); i rimborsi non superano l'anticipo (`refund_exceeds_residual`); un anticipo con `written_off_at` non ha rimborsi e non ne prende (`advance_not_open`); una riga con rimborsi non si elimina (`line_linked`). Ogni rimborso blocca l'anticipo mentre si salva e ne fa salire la `version`. Le quote di un rimborso, e di un anticipo con rimborsi, non cambiano nemmeno con `set_line_shares` (`line_linked`). Un rimborso lo collega e lo scollega solo chi l'ha ricevuto; la persona nuova di un anticipo è della rubrica di chi la cambia (`contact_not_valid`).
- **Centesimi dei rimborsi:** i rimborsi di un anticipo hanno insieme, per ogni membro, i centesimi che avrebbe la riga dell'anticipo per quel totale (`split_cents`, a parità prima chi l'ha pagata); ogni rimborso prende la differenza dagli altri e, se uno si annulla, la prende il più grande tra i rimasti. A rimborsi completi non resta nessun centesimo nei saldi: il centesimo che non si divide lo paga in più una o più persone, come in ogni riga.
- Il rimborso eredita le quote della riga originale quando si collega all'anticipo; ogni membro di quelle quote è un membro attivo della casa (`member_not_eligible`). Aperto, parziale o chiuso si ricava dai rimborsi. RLS: come la riga dell'anticipo; collega anticipi e rimborsi chi può modificare le righe coinvolte, con un contatto della propria rubrica.

**Debiti con persone esterne** ([`debiti.md`](debiti.md)): il verso opposto degli anticipi.
- **`debts`:** `id`, `transaction_id` (unico: la spesa pagata dalla persona, dovuta per intero), `contact_id`, comuni. Il movimento è manuale, in EUR, senza conto, pagato e inserito da chi deve i soldi, verso una persona della sua rubrica (`invalid_debt`); non si sposta sui Contanti e non si unisce mai a un movimento della banca. Le righe si classificano e si condividono come le altre.
- **`debt_repayments`:** `debt_id`, `line_id` (riga della restituzione, **unica**), `amount_cents`. Aperto, parziale o chiuso si ricava da qui.
- **`person_settlements`:** `id` (generato sul dispositivo), `member_id`, `contact_id`, `created_at`: un pareggio con una persona. **`person_settlement_lines`:** `line_id` (PK), `settlement_id`: le righe del movimento che ha pagato la differenza; una riga scollegata da sola non è più del pareggio (trigger).
- **`debt_offsets`:** `id`, `settlement_id`, `refund_transaction_id` e `repayment_transaction_id` (i due movimenti `offset`: rimborso di un anticipo e restituzione di un debito, stesso importo).
- **Vincoli, controllati a fine transazione:** una riga ha `kind = 'repayment'` se e solo se è in una restituzione, per tutta la riga, in EUR, con la sola quota di chi deve (`line_linked`); le restituzioni non superano il debito (`repayment_exceeds_residual`) e un debito con restituzioni non si elimina (`debt_has_repayments`); la riga di un movimento `offset` è sempre in un rimborso o in una restituzione (`offset_linked`). Ogni restituzione blocca il debito mentre si salva e ne fa salire la `version`. Eliminando un movimento, anche con il suo conto, le sue restituzioni si tolgono e i debiti si riaprono.
- RLS: legge solo chi deve i soldi; gli altri membri coinvolti vedono la riga della spesa, pagata da lui, e la riga del rimborso di un anticipo condiviso. L'app scrive solo con le funzioni.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `save_manual_movement` con `creditor_contact_id` | F2, "Pagato da" una persona della rubrica: solo `expense`, senza conto. Il movimento lo scrive `add_debt_movement` (security definer). | `contact_not_valid`, `payer_not_allowed` |
| `debt_residual(debt_id)` | Quanto resta da restituire; 0 se chiuso. Security invoker. | — |
| `set_debt_contact(debt_id, version, contact_id)` | Cambia la persona, senza restituzioni. Security definer. | `not_found`, `contact_not_valid`, `debt_has_repayments` |
| `waive_debt(debt_id, version)` | "Non devo più restituirli": senza restituzioni elimina la spesa, altrimenti il suo importo diventa quello restituito, tolto dalle righe in proporzione. Chiuso: `unchanged`. Security definer. | `not_found`, `line_linked`, `invalid_advance`, `invalid_amount` |
| `link_repayment(line_id, version, debt_id, amount_cents, repayment_line_id, rest)` | Una riga di un'uscita su un proprio conto, o una sua parte (riga nuova `repayment_line_id`), restituisce i soldi; il resto resta com'era o, con `rest` = `{category_id, shares, tag_ids}`, diventa una Spesa. Come `link_refund`. Security invoker. | `not_found`, `line_linked`, `kind_not_allowed` (un'entrata, una rata, un altro debito), `currency_not_supported`, `invalid_amount`, `debt_not_found`, `debt_not_open`, `repayment_exceeds_residual` |
| `cancel_repayment(line_id, version)` | La riga torna come appena arrivata e il debito si riapre; un pagamento di prima della data di inizio (`early_payment_on`) resta fuori dal bilancio. Security invoker. | `not_found`, `offset_linked` |
| `move_debts(from_id, to_id)` | I8 "Unisci doppioni": tutti i debiti, anche già restituiti, e i pareggi con una persona passano a un'altra della propria rubrica. Security definer. | `contact_not_valid` (eccezione) |
| `save_cash_repayment(id, debt_id, amount_cents, movement_date)` | "Pagato in contanti": un movimento sui propri Contanti, idempotente per `id`. Security invoker. | quelli di `save_cash_refund` e `link_repayment` |
| `settle_person(settlement)` | Pareggia anticipi e debiti con una persona, tutto o niente: `{id, contact_id, movement_date, advances: [{id, amount_cents}], debts: [{id, amount_cents}], line_id, version, rest}`. I due lati si compensano nell'ordine dato (`offset_items`, security definer); quello che resta da un lato lo paga la riga `line_id`, divisa in una riga per voce; `rest` classifica l'eccedenza (Entrata o Spesa). Senza differenza `line_id` è null. Lo stesso `id` con un pareggio salvato: `unchanged`. Security invoker. | sollevato: `invalid_settlement`; nell'esito: `not_balanced`, `contact_mismatch`, `movement_in_future` e quelli di `link_refund` e `link_repayment` |
| `cancel_person_settlement(settlement_id)` | Annulla il pareggio: movimenti `offset` eliminati, voci riaperte, le sue righe del movimento che ha pagato la differenza come appena arrivate; il resto del movimento non cambia. Già annullato: `unchanged`. Security definer. | `line_linked` |

**Investimenti** ([`investimenti.md`](investimenti.md)): inseriti a mano, solo EUR; quote in **milionesimi** e prezzi in **milionesimi di euro**, interi (i prodotti si calcolano in `numeric`).
- **`investments`:** `id`, `household_id`, `owner_member_id`, `name`, `isin` null (cifra di controllo verificata, unico per proprietario anche se archiviato), `asset_class` (`equity`, `bond`, `balanced`, `money_market`, `other`), `archived_at`, comuni.
- **`investment_operations`:** `id`, `investment_id`, `kind` (`opening`, `buy`, `sell`, `income`), `operation_date`, `quantity` (null per una cedola, e per un acquisto con le quote da inserire), `amount_cents` (costo totale, pagato con le commissioni, incassato netto), `fees_cents` (solo `buy`), `line_id` null e unico, `plan_id` e `plan_due_date` null (il versamento del PAC che l'acquisto è: uno per data), `link_origin` (`manual`, `auto`), `link_dismissed_at` null (movimento scollegato o rifiutato: non se ne propongono altri), `refused_line_id` null (su un acquisto automatico scollegato: il movimento da non riabbinare), `deleted_at`, comuni. Una sola `opening` non eliminata. Dopo ogni modifica un trigger ricontrolla tutta la storia: `not_enough_quantity`, `operation_before_opening`.
- **`investment_prices`:** (`investment_id`, `price_date`), `price`, `source` (`manual`, `auto`), `confirmed_at` (null = automatico in attesa del proprietario: non si usa), comuni.
- **`investment_price_changes`:** `id`, `investment_id`, `price_date`, `old_price` e `old_source` null (quel giorno non aveva un prezzo in uso), `new_price` e `new_source` null (eliminato), `changed_at`. Una riga per ogni modifica dei prezzi in uso, scritta dal trigger `investment_prices_record_change` chiunque li cambi (app, lettura automatica, server); non si modifica mai e si cancella solo con l'investimento. Un prezzo non cambia giorno (`price_day_fixed`): si elimina e si riscrive.
- **`auto_price_access`:** `user_id`, `created_at`: gli account che possono accendere il prezzo automatico, aggiunti a mano sul server. Nessun accesso dall'app.
- **`investment_auto_prices`:** `investment_id` (chiave), `source` (`euromobiliare`), `source_ref` (il fondo sul sito), `last_price_date` (giorno dell'ultimo prezzo letto), `checked_at` (ultima lettura riuscita), `error` null (`unavailable`, `fund_missing`), comuni. Nessuna riga = spento. Cambiando l'ISIN la riga si elimina (trigger `investments_stop_auto_price`); un prezzo a mano dello stesso giorno o dopo elimina quello che aspetta (trigger `investment_prices_drop_waiting`).
- **`investment_plans`** (PAC): `id`, `investment_id`, `account_id`, `amount_cents`, `fees_cents`, `every_months` (1, 2, 3, 6, 12), `day_of_month`, `start_date`, `end_date`, `auto_link`, `suspended_at`, `closed_at`, `replaced_by_id` null (il piano che l'ha sostituito; chiuso senza = eliminato), comuni; uno solo non chiuso per investimento. **`investment_plan_skips`:** (`plan_id`, `due_date`): versamenti saltati.
- **Riga collegata**, controllata a fine transazione anche dal server: non eliminata, in EUR, Risparmio (Entrata per una cedola), con l'importo dell'operazione (`line_linked`); le sue quote non cambiano nemmeno con `set_line_shares`. Archiviando un investimento il suo piano si sospende (trigger `investments_suspend_plan`). Eliminando un movimento manuale l'operazione resta, senza riga (trigger `transactions_unlink_operations`).
- RLS: legge solo il proprietario (`is_investment_owner()`); l'app non scrive nelle tabelle, solo con le funzioni. Le chiavi esterne verso casa, membro, conto e investimento cancellano a cascata.

| Funzione | Cosa fa | Errori |
|---|---|---|
| `investment_position(investment_id, until)` | Quote, costo, versamenti senza quote e realizzato dopo le operazioni fino a un giorno (null = tutte). Security invoker. | sollevato: `not_enough_quantity` (mai con i dati salvati: lo usa il trigger) |
| `my_investments(today)` | Una riga per investimento di chi chiama, anche archiviato: quote, prezzo medio, costo, ultimo prezzo, valore, guadagno, guadagno dell'anno (null senza il prezzo del 31 dicembre), realizzato, peso (null se archiviato). Percentuali in punti base. `today` è il giorno del dispositivo: decide l'anno. Security invoker. | — |
| `my_investments_total()` | Una riga: valore, costo e guadagno dei non archiviati, e il patrimonio (`my_accounts_total()` + valore). Security invoker. | — |
| `save_investment(investment)` | H8 e "Modifica": `{id, version, name, isin, asset_class, archived}`; per uno nuovo (`version` null) anche `opening` = `{id, operation_date, quantity, amount_cents}` e `prices` = `[{price_date, price}]`. Security definer. | sollevato: `invalid_investment`; nell'esito: `member_not_eligible`, `not_found`, `isin_not_valid`, `isin_taken`, `operation_in_future`, `price_in_future` |
| `save_investment_operation(operation)` | Nuova (`version` null) o modificata: `{id, version, investment_id, kind, operation_date, quantity, amount_cents, fees_cents, price}`; investimento e tipo non cambiano, e nemmeno l'importo se è collegata. `price` = prezzo di quel giorno, salvato se il giorno non ne ha già uno a mano. Solo per una nuova: `line_id` (il movimento da collegare, tutto o niente), `link_dismissed` (movimenti proposti e rifiutati), `plan_id` con `plan_due_date` (il versamento del PAC; senza, un acquisto con l'importo di un versamento aperto, da 3 giorni prima a 7 dopo, è quel versamento, anche dopo una modifica). Security definer. | sollevato: `invalid_operation`; nell'esito: `not_found`, `operation_in_future`, `opening_exists`, `operation_before_opening`, `not_enough_quantity`, `operation_linked`, `payment_not_open`, `line_not_linkable`, `category_required` |
| `delete_investment_operation(operation_id, version)` | Eliminazione logica; il movimento si scollega come con `unlink_investment_operation`. Security definer. | `not_found`, `not_enough_quantity` |
| `save_investment_prices(prices)` | Da 1 a 200 `{investment_id, price_date, price}`, tutti o nessuno; `price` null elimina il prezzo di quel giorno. Quello a mano sostituisce l'automatico. `version` sempre null. Security definer. | sollevato: `invalid_prices`; nell'esito: `not_found`, `price_in_future` |
| `link_investment_operation(operation_id, version, line_id)` | Collega un movimento a un'operazione che non ne ha; la riga si classifica ([`investimenti.md`](investimenti.md), sezione 4). Security definer. | `not_found`, `operation_linked`, `line_not_linkable`, `category_required` |
| `unlink_investment_operation(operation_id, version)` | "Scollega", o "No" ai movimenti proposti. Collegata a mano: l'operazione resta e la riga resta classificata. Collegata dal server: l'operazione si elimina, la riga torna come appena arrivata, nessun abbinamento automatico la riprende e il versamento torna aperto. Security definer. | `not_found`, `not_enough_quantity` |
| `save_investment_plan(plan)` | PAC nuovo (`version` null) o modificato, sospeso o ripreso: `{id, version, investment_id, account_id, amount_cents, fees_cents, every_months, day_of_month, start_date, end_date, auto_link, suspended, successor_id}`. `start_date` cade in `day_of_month`, o nell'ultimo giorno di un mese più corto. Con versamenti fatti o saltati, un importo, una cadenza, un giorno, un conto o un primo versamento diversi chiudono il piano e aprono `successor_id` da `start_date` (senza `successor_id`: `conflict`). Prende gli acquisti già inseriti che sono suoi versamenti. L'esito ha anche `plan_id`, il piano aperto. Security definer. | sollevato: `invalid_plan`; nell'esito: `not_found`, `investment_archived`, `account_not_allowed`, `plan_exists`, `plan_start_not_valid` |
| `delete_investment_plan(plan_id, version)` | Chiude il piano; le operazioni restano. Security definer. | `not_found` |
| `skip_plan_payment(plan_id, due_date, skipped)` | "Salta" un versamento aperto, al più tra un mese, o lo riapre (`skipped` false). `version` sempre null. Security definer. | `not_found`, `payment_not_open` |
| `my_investment_plans(today)` | Per ogni piano aperto la data del prossimo versamento (null se è sospeso o finito). Security definer, dal membro di chi chiama, come le tre sotto. | — |
| `my_plan_payments(today)` | I versamenti che aspettano una risposta: `proposed` con i movimenti possibili, `manual` (conto non collegato alla banca), `missing` (oltre 10 giorni). | — |
| `my_open_operations()` | Le operazioni senza movimento con i movimenti possibili, e gli acquisti senza quote con la stima. | — |
| `investment_line_candidates(kind, amount_cents, operation_date)` | I movimenti collegabili a un'operazione così, dal più vicino. | — |
| `investment_price_history(investment_id)` | "Storico dei prezzi": un array JSON (così il limite di righe dell'API non lo taglia) con ogni giorno che ha o ha avuto un prezzo, dal più recente: `{price_date, price, source, change, change_bp, changes}`; `price` null se eliminato, `change` e `change_bp` rispetto al prezzo in uso precedente (null per il primo), `changes` le modifiche di quel giorno dalla più vecchia. Vuoto se l'investimento non è di chi chiama. Security invoker. | — |
| `my_auto_prices()` | Per ogni investimento di chi chiama: se il prezzo può essere automatico, se lo è, ultima lettura riuscita, errore (anche dopo due giorni senza letture) e prezzo che aspetta. Security definer. | — |
| `auto_price_request(investment_id)` | Nome, ISIN e fondo già trovato (null se è spento) per accendere il prezzo automatico o rileggerlo: la chiama `fund-prices` con il JWT del proprietario. Security definer. | sollevati: `not_found`, `auto_price_not_allowed`, `investment_archived`, `isin_required` |
| `resolve_auto_price(investment_id, price_date, accepted)` | "Conferma" o "Scarta" del prezzo che aspetta; uno scartato si elimina. `version` sempre null. Security definer. | `not_found` |
| `stop_auto_price(investment_id)` | Spegne il prezzo automatico; restano i prezzi in uso. `version` sempre null. Security definer. | `not_found` |

Interne: `linkable_lines`, `link_operation_line`, `detach_operation`, `reset_line`, `lock_investment` (lock del membro, poi dell'investimento), `plan_due_dates`, `open_plan_payments`, `attach_plan_purchases`, `is_line_refused`. Solo per il server: `match_investment_plans` ([`sincronizzazione.md`](sincronizzazione.md), 7.6); per `fund-prices` ([`investimenti.md`](investimenti.md), sezione 6) `auto_prices_to_read`, `start_auto_price` e `record_auto_price`.

Esito `{status, error, version}` come le funzioni della classificazione; un id nuovo salvato due volte dà `unchanged`. Date fino a domani (un giorno di tolleranza per i fusi).

## 12. Fuori da questo schema

- **Notifiche push:** `notification_changes` (modifiche dei membri da raccontare agli altri) e `notifications` (coda), senza accesso dall'app, e `app_releases` (lettura per chi ha l'accesso), con le loro funzioni, in [`notifiche.md`](notifiche.md), sezione 4.
- **Sincronizzazione della cache:** come l'app scopre le righe che non può più vedere (per esempio un membro tolto da una spesa), con la coda offline.
- **Funzioni di sincronizzazione bancaria** (importazione, abbinamenti, giroconti automatici, conguagli PayPal, piani a rate): Edge Functions con la service role; qui solo le tabelle e i vincoli. Regole in [`sincronizzazione.md`](sincronizzazione.md).
- **Lasciare la casa, rimozione di un membro, eliminazione dell'account; modifica della data di inizio della casa:** funzioni con le impostazioni.
- **Valute estere:** le colonne ci sono, i calcoli escludono le valute diverse da EUR.

## 13. Test (pgTAP)

Utenti inventati: **Anna**, **Bruno**, **Carla**; "Casa di prova" con 1, 2 e 3 membri; una seconda casa (di Dario, che vive da solo) per i controlli tra case. Ogni gruppo di tabelle ha almeno questi casi.

**Casa, membri, inviti**
- `create_household` crea casa, membro, conto Contanti, quote predefinite e categorie; un account non entra in una seconda casa; data fuori intervallo rifiutata.
- Inviti: scaduto, usato, revocato, casa piena (contano gli inviti aperti), troppi tentativi; con o senza spazio nel codice.
- Ingresso: data di inizio = oggi, oppure quella della casa se non è iniziata (e non si sposta); spostamento all'indietro fino a quella della casa; nuova versione delle quote uguali dalla data di inizio del nuovo membro.
- Profili: nome, foto e PayPal.Me visibili ai membri della casa, non a Dario; `user_settings` e `devices` solo al proprietario.
- Un membro uscito non vede più niente e non è visibile nei profili.

**Account demo** (utenti demo Anna e Bruno in "Casa demo", Carla vera in "Casa di prova")
- Interruttore spento: profilo demo e eliminazione rifiutati (`demo_disabled`); acceso: profilo demo creato, `is_demo` immutabile nei due versi (`demo_immutable`).
- `redeem_invite`: demo → casa vera e vero → casa demo rifiutati (`invite_demo_mismatch`, invito non consumato); demo → casa demo ammesso.
- Eliminazione con un altro membro demo: casa intatta, membro ex, utente cancellato. Eliminazione dell'ultimo membro, con righe in **ogni** tabella che punta alla casa: nessuna riga rimasta della casa né dell'utente (anche il segreto di Vault), controlli differiti superati, altre case intatte.
- Account vero → `not_demo`; seconda chiamata dopo l'eliminazione senza errori; `execute` negato ad `anon`, interruttore non leggibile dall'app.

**Animali: promemoria e storico** (`pet_reminders_test.sql`)
- Case con 1, 2 e 3 membri: ogni membro attivo aggiunge, segna e annulla; un'altra casa e chi è uscito non vedono niente.
- `complete_pet_reminder`: data successiva dal giorno in cui è stato fatto, mese corto, data a mano, fine della ripetizione; la stessa chiamata due volte: `unchanged`; un altro membro con la versione vecchia: `conflict`, una sola voce.
- `undo_pet_event`: solo l'ultima voce, a ritroso fino alla prima data; promemoria eliminato o con la data cambiata dopo, voce già eliminata: rifiutato.
- `my_pet_summary`: scaduti e di oggi, prossima visita, animale eliminato escluso, zeri senza casa.

**Animali: salute** (`pet_health_test.sql`)
- Sesso e sterilizzazione facoltativi; operazioni nei promemoria e nello storico; un calore solo nello storico e solo per una femmina, con la fine dopo l'inizio.
- `my_pet_next_heats`: un solo calore (cane e gatto), media degli intervalli, doppione, sterilizzata, un'altra casa.

**Animali: patologie** (`pet_conditions_test.sql`)
- Date in ordine e non nel futuro, animale che non cambia, nessun delete, un'altra casa e `anon` esclusi.
- Promemoria e voci collegati solo a una patologia dello stesso animale; "Fatto" la passa alla voce.

**Animali: medicine** (`pet_medicines_test.sql`)
- Orari in ordine e al massimo quattro, più di uno solo ogni giorno, mesi mai con un ultimo giorno, patologia dello stesso animale; un'altra casa e `anon` esclusi.
- Giorni previsti: ogni giorno, settimane, mese corto, mesi a cavallo dell'anno; dosi solo da quando la medicina esiste, da capo dopo una modifica o una sospensione, non dopo un altro ultimo giorno; le ultime dosi anche di una finita.
- `give_pet_dose`: una volta sola anche tra due membri, ripetizione `unchanged`, annullata e ridata, giorno futuro, orario sbagliato e medicina sospesa rifiutati.
- Il numero dell'hub e l'avviso all'ora: uno per orario, anche nella notte del cambio dell'ora, non se già data, spento o sospesa, solo con la funzione accesa; l'invio non dopo mezz'ora né dopo che è stata data.

**Conti e transazioni**
- Conti, saldi, connessioni e transazioni visibili solo al proprietario; grezzo e credenziali invisibili all'app.
- Deduplicazione: due righe identiche senza riferimento si salvano entrambe; la stessa riga scaricata due volte no.
- Nessun movimento prima della data di inizio del membro (anche cambiando la data).
- Una transazione nuova ha una riga con il 100% a chi paga e compare tra quelle da classificare.

**Movimenti manuali** (`manual_movements_test.sql`)
- `save_manual_movement`: spesa in contanti, entrata su un conto manuale, spesa condivisa, spesa pagata da Bruno senza conto; lo stesso id due volte: `unchanged`, nessuna copia; errori (altro pagatore con un conto, membro di un'altra casa, conto della banca o di Bruno, nessun conto, data futura o prima dell'inizio, categoria mancante, di entrata o personale su una riga condivisa) senza scrivere niente; forma sbagliata `invalid_movement`. Giroconti Contanti → manuale (due lati) e banca → Contanti (un lato); tra due conti della banca, sullo stesso conto o con un conto di Bruno: `account_not_allowed`.
- L'app non cambia `merged_into_id` e non inserisce un manuale eliminato.
- `delete_manual_movement` (conflitto, `unchanged`, un lato di un giroconto elimina anche l'altro), `move_manual_to_cash` (solo chi ha pagato), `separate_manual_movement` (solo il proprietario del movimento della banca; l'unione non si rifà).
- `apply_manual_matches`: prelievo collegato, unione con categoria e quote, prelievo dal codice e un altro codice; candidati alla pari e fuori finestra: niente; rilanciato: niente; annullato: non ricreato.
- `set_manual_transfer` verso Contanti: con il prelievo in attesa e senza (lato creato), di nuovo `unchanged`, annullato con il lato eliminato. Dario di un'altra casa: `not_found`.

**Debiti con persone esterne** (`debts_test.sql`)
- Spesa pagata da Marta, personale e condivisa con Bruno: conta una volta nel bilancio, Bruno deve la sua quota ad Anna e non vede il debito; persona di Bruno o archiviata, altro pagatore: rifiutati.
- Restituzioni dalla banca, da PayPal (in parte, il resto Spesa) e in contanti; oltre il residuo, in un'altra valuta, un'entrata: rifiutate; annullate, il debito si riapre.
- `waive_debt`: tutto, in parte, con più righe al centesimo.
- `settle_person`: la differenza in entrata e in uscita, più voci, eccedenza Entrata, senza movimento, anticipo condiviso con Bruno (saldi pari), due volte, annullato; un'altra persona e importi oltre il residuo non scrivono niente.
- `move_debts`: debiti e pareggi a un'altra persona, mai di un altro membro.
- `apply_manual_matches` non unisce mai un debito; eliminando un conto manuale il debito si riapre.

**Righe e quote**
- Bruno coinvolto in una riga di Anna la vede, con data, controparte, importo della riga e quote, ma **non vede la transazione** né le altre righe; Carla, non coinvolta, non vede niente.
- Bruno coinvolto cambia categoria e quote, non importo né divisione.
- Centesimi: 10,00 € a 1:1:1 (sezione 6), 0,01 € tra tre membri, "Per un altro membro" con il resto, somme sempre esatte.
- `split_line`: le righe nuove ereditano le quote; la somma resta il totale.
- Riga condivisa con categoria personale: rifiutata. Nessuna quota a un membro con data di inizio successiva alla riga.
- Entrate: visibili agli altri con `show_income = true`, invisibili con `false`, invisibili prima della data di inizio di chi guarda.
- Quote predefinite: la versione valida alla data della spesa.

**Funzioni della classificazione** (Anna e Bruno in "Casa di prova", Carla che entra dopo, Dario da solo nella sua)
- Permessi: `execute` ad `authenticated`, negato ad `anon`; `classify_lines`, `set_line_amount`, `delete_line` e `cancel_transfer` security invoker, `cancel_settlement`, `classify_plan`, `set_manual_transfer` e `set_manual_settlement` security definer.
- `classify_lines`: forma sbagliata (nessun elemento, 501, modo sconosciuto, id non uuid, peso a zero) senza scrivere niente; uno, due e tre membri; `household_default` con due righe di date diverse e due versioni delle quote predefinite; `custom`; `member_not_eligible` (altra casa, data di inizio successiva).
- Ripetizione: tutte `unchanged` con le versioni invariate; `household_default` e `custom` equivalenti `unchanged`; versione che sale con soli tag o sole quote.
- Tipi: entrata, reso positivo, Risparmio solo personale; entrata su un'uscita, altro tipo, categoria mancante, del tipo sbagliato, archiviata, non vista, tag non visto; flag 730 dalla categoria e flag chiesto che resta cambiando categoria.
- Gruppo misto: `conflict`, categoria archiviata, categoria personale su una riga condivisa (errore di un controllo differito, preso dal blocco), due righe salvate davvero.
- Chi è solo coinvolto: Spesa sì, Risparmio no, entrata solo vista e riga non vista `not_found`; importo, eliminazione e giroconto a mano `not_found`.
- `set_line_amount` e `delete_line`: somma uguale alla transazione, quote ricalcolate, `first_line`, `invalid_amount`, ripetizione `unchanged`, `conflict`.
- `cancel_transfer` di un giroconto `auto`: righe come appena arrivate, `apply_transfers` non lo ricrea; Bruno `not_found`; giroconto `manual` annullato; l'addebito di un pagamento prima della data di inizio resta fuori dal bilancio.
- `cancel_settlement` da Anna: anche la riga di Bruno torna come appena arrivata; Carla `not_found`; `apply_settlements` non lo ricrea.
- `classify_plan`: rata libera classificata, rata con un membro non ancora entrato alla sua data che resta senza tipo, rata già classificata non toccata, ripetizione `unchanged`, errori, piano eliminato, Bruno `not_found`.
- `classify_plan` con `include_classified`, `cancel_plan` e `restore_plan`: le rate già classificate prendono il piano (il flag 730 resta con la stessa categoria), quella che non può resta com'era e si conta; versione vecchia, ripetizione, piano di un altro membro; annullato, le classificate restano e una rata libera conta da sola; ripristinato, la prende il piano.
- `set_manual_transfer`: tra due conti di Anna con e senza l'altro lato, verso PayPal con il pagamento finanziato, lato a 7 giorni sì e a 8 no, verso Contanti, verso un conto di Bruno o lo stesso conto `account_not_allowed`; pagamento finanziato già classificato come Spesa ammesso (la classificazione resta), di un altro importo o già finanziato da un altro giroconto attivo `transfer_side_not_valid`.
- `unclassified_count()` coerente dopo le funzioni.

**Conguagli e saldi**
- Conguaglio visibile solo ai due membri; Carla vede solo i saldi netti.
- `set_manual_settlement` (`manual_settlements_test.sql`): conguaglio nuovo da un'uscita della banca (`bank_transfer`), da un'entrata su PayPal (`paypal`) e dai Contanti (`manual`), di nuovo `unchanged`; collegamento a un conguaglio segnato a mano e al conguaglio dell'altro membro; saldi netti; errori (`not_found` per un movimento di altri, `conflict`, `line_linked`, `currency_not_supported`, `kind_not_allowed` con due righe, `member_not_eligible` con sé, un ex membro e un'altra casa, `settlement_side_not_valid` per verso, importo o conguaglio sbagliati); dopo `cancel_settlement` lo stesso movimento si collega a un conguaglio nuovo, e due conguagli non eliminati non condividono un lato.
- Anticipi e rimborsi (`advance_functions_test.sql`): riga intera e parte di una riga, quote cambiate prima e bloccate dopo il primo rimborso, persona cambiata da chi è solo coinvolto; rimborsi ricevuti da più membri, anche da chi ha pagato senza quota, con i saldi netti; oltre il residuo, diviso con il resto Entrata, un solo anticipo per riga; annullato; in contanti ed eliminato; "Trasforma in spesa" con e senza rimborsi, e di nuovo anticipo; "Non rimborsabile"; Rimborso senza anticipo; ripetizioni `unchanged`, conflitti; chi non è coinvolto e Dario di un'altra casa; scritture dirette che violano i vincoli; anticipo che segue l'unione con il movimento della banca; un importo che non si divide per tre rimborsato in più volte, con un rimborso annullato e rifatto: saldi uguali a prima.
- `member_balances()` con tre membri su un caso calcolato a mano: spese condivise, una spesa "Per Carla", un'entrata condivisa, un anticipo con il rimborso, un conguaglio, il saldo iniziale; **somma zero**.
- Saldo iniziale: somma diversa da zero rifiutata; "Nessun saldo da riportare" salvato come zeri; escluso un membro entrato dopo la data di inizio della casa.
- Salvadanaio condiviso: i membri vedono i versamenti, non i conti; un non membro non vede il salvadanaio.

**Foto del profilo** (`avatars_test.sql`; Anna, Bruno e Carla in "Casa di prova", Dario da solo)
- Bucket privato con limite e tipi; solo la propria cartella e nomi con un uuid; nessun file cambia; `avatar_source` e `avatar_path` coerenti e mai il file di un altro.
- Bruno vede solo la foto mostrata da Anna, non gli altri suoi file; Dario e `anon` nessuna; dopo l'uscita di Carla la sua foto è nascosta e lei vede solo la propria.

**Investimenti** (`investments_test.sql`; Anna, Bruno e Carla in "Casa di prova", Dario da solo)
- ISIN con la cifra di controllo; l'app legge le tabelle e non le scrive.
- Numeri calcolati a mano: costo medio con una vendita, versamento senza quote, cedola esclusa, guadagno dell'anno con e senza il prezzo del 31 dicembre, posizione iniziale datata nell'anno, comprato nell'anno, senza prezzo, vendita di tutte le quote senza resti, pesi, patrimonio con `my_accounts_total()` invariato, archiviato fuori dal totale.
- Storia sempre valida: vendita oltre le quote, acquisto passato ridotto, spostato o eliminato, operazione prima della posizione iniziale, seconda posizione iniziale.
- Ripetizioni `unchanged`, `conflict`, forme sbagliate, date future; prezzo a mano che sostituisce l'automatico, automatico in attesa non usato.
- Bruno e Carla non vedono e non cambiano niente di Anna; lo stesso ISIN per due membri è ammesso.

**Prezzo automatico** (`auto_prices_test.sql`; Anna abilitata, Bruno no)
- Chi può accenderlo; l'elenco degli account e le funzioni del server chiusi all'app; niente per Bruno.
- Prezzo salvato, stesso giorno, giorno più vecchio, un altro fondo, prezzo a mano dello stesso giorno; limite del 10%, conferma, scarto senza ritorno, uno solo in attesa.
- Errore salvato e tolto, giorni senza letture; job; spento, account non più abilitato, ISIN cambiato.

**Storico dei prezzi** (`price_changes_test.sql`; Anna e Bruno in "Casa di prova")
- Una riga per prezzo inserito, corretto, eliminato, reinserito; nessuna per lo stesso prezzo; automatico in attesa solo dopo la conferma; stesso numero a mano sopra l'automatico.
- Differenza dal prezzo in uso precedente, saltando gli eliminati; niente per Bruno; tutto cancellato con l'investimento.

**Investimenti e movimenti, PAC** (`investment_links_test.sql`; Anna e Bruno in "Casa di prova", Dario da solo)
- Collegamento: movimenti possibili e non (importo, data, di Bruno, già collegati, condivisi), riga di un acquisto, una vendita e una cedola; riga collegata non riclassificata nemmeno con un update diretto; importo bloccato; "Scollega", rifiuto, operazione eliminata, movimento manuale eliminato.
- Date di un piano: giorno 31, ogni tre mesi, fine, posizione iniziale, data di inizio del membro.
- Versamenti: collegato dal server una volta sola, scollegato e mai ricollegato; due movimenti possibili, un acquisto a mano in attesa: niente; scelto dalla proposta; acquisto a mano che vale come versamento; non trovato; conto non collegato; saltato e riaperto.
- Piano cambiato (sostituito, stessa chiamata due volte), sospeso e ripreso, eliminato; forme sbagliate; niente per Bruno.

**Grafici di andamento** (`history_test.sql`; Anna, Bruno e Carla in "Casa di prova")
- Un saldo per giorno, l'ultimo; giorni prima stimati dai movimenti (esclusi quelli a mano su un conto della banca, in valuta, eliminati); storico della banca incompleto; tipo di saldo cambiato; contanti; movimento di domani; dispositivo ancora a ieri.
- Investimento con acquisto, vendita, versamento senza quote, primo prezzo dopo la posizione iniziale, prezzo in attesa; archiviato.
- Totali uguali a `my_accounts_total()` e `my_investments_total()` nell'ultimo giorno; conto escluso, archiviato, eliminato.
- Niente di Anna per Bruno; il salvadanaio solo ai suoi membri.

**Numeri dell'hub** (Anna e Bruno in "Casa di prova", Carla che entra dopo; Dario prima senza casa, poi da solo nella sua)
- Permessi: `execute` ad `authenticated`, negato ad `anon`; `unclassified_count()`, `my_accounts()` e `my_accounts_total()` security invoker, `my_spending_by_month()` security definer.
- `unclassified_count()`: una riga senza tipo (1); due righe senza tipo (1); divisa con una riga classificata (1); tutte classificate (0); riga eliminata; movimento manuale eliminato; una transazione di Bruno, anche inserita da Anna, non conta per Anna; piano senza categoria con due rate senza tipo (1); piano con categoria e rata senza tipo (1, la rata); piano eliminato (contano le sue rate senza tipo); piano `completed` e piano nato prima della data di inizio (1); Dario senza casa (0).
- `my_spending_by_month()`: un membro (tutto in Personali); due membri con Mia, condivisa 50/50, pagata da Bruno per Anna sola (Condivise), pagata da Anna per Bruno solo (non conta); tre membri con quote diverse e il centesimo di chi paga; esclusa dal bilancio, tipi diversi da `expense`, riga eliminata, movimento eliminato o in USD (nemmeno per chi ha solo una quota), reso positivo; ultimo e primo giorno del mese; mesi a zero; `months` = 1, 12, 0, 13 e null, `today` null; righe della casa di Dario mai contate; Dario senza casa (righe a zero).
- `my_accounts_total()`: tipo preferito, ordine dei tipi con `preferred_balance_type` null, tipo preferito senza saldo in EUR, conto senza saldo, carta negativa, PayPal con EUR e USD, conto escluso dal totale, conto archiviato, contanti con saldo iniziale e transazioni (una eliminata), conto manuale con una transazione in USD, conto manuale in USD, conti di Bruno mai contati, Dario senza casa (0).
- `my_accounts()` e conti dell'app (`account_settings_test.sql`): righe con i tipi predefiniti e preferiti, data del saldo, contanti con saldo iniziale e transazioni, conto senza saldo in EUR senza riga, conti esclusi e archiviati con la riga ma fuori dal totale, il totale uguale alla somma; conti di Bruno mai letti; conto manuale con `cash_account_type` (`CARD` sì, un altro tipo `23514`), conto della banca dall'app `42501`; rinnovo con meno conti: archiviato dal server con `archived_by_server`, quello archiviato dal proprietario resta suo; il proprietario non ripristina un conto archiviato dal server (`23514`) né cambia il segno (`42501`), ma lo rinomina; un rinnovo che lo restituisce lo riprende con il suo nome.
- `delete_manual_account` (`delete_accounts_test.sql`): conto con una spesa condivisa, giroconti con una banca e con i Contanti, un conguaglio e un rimborso; saldi prima e dopo; conto archiviato; anticipo aperto, versione vecchia, conto di una banca, Contanti, conto di un altro membro e di un'altra casa rifiutati; ripetizione `unchanged`; conto eliminato non più letto né ripristinabile dall'app.
- Nome, ora e note (`movement_details_test.sql`): testi della banca con data e ora, con la sola data, con date impossibili, future o troppo vecchie, mezzanotte; importazione con la data e l'ora del testo, acquisto prima della data di inizio, riga riscritta con l'ora; nome e ora scritti da chi ha pagato e letti da chi ha una quota, che non li cambia; nome in `analysis_income`; note scritte e lette solo da chi è coinvolto nella riga, mai da chi vede un'entrata altrui; `movement_time` in `save_manual_movement`; nome, ora e note nell'unione e nella separazione.
