# CLAUDE.md

Istruzioni per chi lavora su questo repository, agenti compresi.

## Il progetto

App Flutter per le finanze di una casa con uno o più membri: movimenti importati dalle banche (PSD2), classificazione, quote per membro su ogni riga, conguaglio tra i membri, bilancio. Backend su Supabase. Le specifiche sono in `docs/spec/`.

## Regole

1. **Leggi la specifica in `docs/spec/` prima di scrivere codice.** Se manca o è ambigua, chiedi: non inventare regole di business.
2. **Il repository è pubblico: nessuna informazione personale.** Mai nomi reali, email, telefoni, indirizzi o città, IBAN, numeri di carta (anche mascherati o le ultime 4 cifre), saldi, importi, date, descrizioni o esercenti di movimenti veri, datori di lavoro, dati di salute. Vale per codice, commenti, test, fixture, seed, specifiche, messaggi di commit, nomi dei branch e log della CI.
   - Dati di prova solo **inventati**: membri d'esempio Anna, Bruno, Carla; "Casa di prova"; esercenti, importi e date di fantasia; IBAN e numeri di carta palesemente finti.
   - Le risposte delle banche nei test si **ricostruiscono** sul formato (stessi campi, valori inventati), non si copiano da risposte vere.
   - Se un compito richiede dati reali, fermati e chiedi. I file locali con dati reali stanno in `private/`, che è ignorata da git.
   - Se un dato personale finisce in un commit, non basta un commit che lo cancella: va riscritta la cronologia prima del push.
3. **Nessun segreto nel repository, né in chiaro né cifrato.** La fonte unica è il password manager.
   - **Sul PC** i valori stanno in `private/` (ignorata da git) e arrivano all'app con `--dart-define-from-file`; il modello delle chiavi è `app/env.example.json`, con soli segnaposto.
   - **In CI** stanno nei secrets degli environment `dev` e `prod` di GitHub Actions; i file si salvano come base64, si ricostruiscono nel job e non si caricano mai come artifact.
   - **Lato server** stanno nei secrets delle Edge Functions e in Supabase Vault.
   - **Nell'app** solo valori pubblici per natura (URL e chiave publishable di Supabase, client ID OAuth), comunque fuori dal repository: nel codice si scrivono solo i nomi delle variabili.
   - **Mai**, in nessun file del repository né nell'app: chiave `service_role`, password del database, chiavi private, keystore.
   - **In caso di fuga:** rotazione immediata del segreto; cancellarlo dal repository non basta.
4. **Importi in centesimi interi**, mai numeri decimali in virgola mobile.
5. **Niente logica condivisa nell'app.** Le regole che valgono per più membri (quote, conguaglio, visibilità) stanno in Postgres (schema, RLS, funzioni SQL) e nelle Edge Functions.
6. **Ogni tabella nuova** arriva con le sue policy RLS e i suoi test pgTAP.
7. **Codice in inglese, testi dell'interfaccia in italiano.** Unica eccezione: i campi di `AppColors` e i token di `lib/theme/tokens.dart` tengono i nomi italiani di `docs/spec/stile.md` (`testoTerziario`, `banda`, `suPrimarioTenue`, `avviso`, `credito`, `debito`, `fuoriBilancio`, `nastroGiallo`, `nastroNero`, `ciambella`).
8. **Stile solo da `docs/spec/stile.md`:** nelle schermate si usano i ruoli colore, mai codici esadecimali. Dopo ogni modifica ai token: `python tools/contrasti/contrasti.py docs/spec/stile.md`.
9. **Branch e pull request** (GitHub Flow, sezione sotto). `main` è sempre rilasciabile; il merge solo con la CI verde: i controlli obbligatori sono `gitleaks`, `app`, `golden`, `tokens` e `database` (sezione CI).
10. **CI:** nei log solo esiti (riuscito, fallito), mai dati; nessun dump o dato come artifact dei workflow.
11. **Non leggere né copiare il contenuto di `private/`.** I file che contiene li legge solo la build; se serve sapere cosa c'è dentro, chiedi. Claude Code si avvia dalla radice del repository, dove vale `.claude/settings.json`, che nega lettura e modifica di `private/`.
12. **Analisi con `very_good_analysis`:** `fvm flutter analyze` deve dare zero problemi prima di ogni commit, e il codice deve essere formattato (`fvm dart format .`). Nessuna regola si disattiva senza chiedere.
13. **Il codice generato non si committa:** `*.g.dart` e `*.freezed.dart` sono in `.gitignore`. Dopo ogni checkout o pull si rigenerano con `build_runner`; la CI li genera da sola.
14. **Novità:** ogni pull request che cambia qualcosa di visibile a chi usa l'app aggiunge la sua voce in cima a `app/lib/features/news/news.dart`, con il numero successivo e la versione di `pubspec.yaml` (regole in `docs/spec/novita.md`). Testi generici, senza dati personali (regola 2).

## Branch e pull request

- **Un branch per funzionalità**, creato da `main` aggiornato e di vita breve. Nomi in inglese, minuscoli, con il tipo del commit come prefisso (sezione Commit): `feat/`, `fix/`, `docs/`, `chore/`, `test/`, `refactor/`, `ci/` (es. `feat/cash-reconciliation`). Unica eccezione: i branch delle sessioni di Claude nel cloud, il cui nome `claude/…` lo assegna l'ambiente; il tipo sta allora nel titolo della pull request. Mai dati personali nei nomi.
- **Su `main` non si fa push diretto:** ogni modifica arriva da una pull request (lo impone il ruleset del repository).
- **Una pull request per funzionalità**, piccola. Titolo e descrizione **in inglese**, e il titolo nel formato Conventional Commits (es. `feat(sync): add bank transaction deduplication`): diventano titolo e testo del merge commit su `main`. Nella descrizione: specifica di riferimento, cosa è stato fatto, come si prova.
- **Nel branch** si può riscrivere la cronologia (rebase, force push) finché la pull request è aperta; su `main` mai.
- **Prima del merge:** branch aggiornato con `main` (tasto "Update branch" o `git merge main`), CI verde, conversazioni risolte.
- **Merge solo con merge commit**, niente squash né rebase: su `main` restano i singoli commit e un merge commit per funzionalità. `git log --first-parent main` mostra una riga per funzionalità; per annullarne una intera basta `git revert -m 1 <merge commit>`.
- Dopo il merge il branch si cancella (impostazione del repository).
- Le pull request di Dependabot (branch `dependabot/…`, titoli `build(deps): …` e `ci(deps): …`) seguono le stesse regole: CI verde e merge commit.
- **Rilasci:** tag `vX.Y.Z` su un commit di `main`; i tag `v*` non si spostano né si cancellano.

## Commit

Ogni commit segue [Conventional Commits](https://www.conventionalcommits.org/) ed è scritto **in inglese**.

- **Formato:** `<type>(<scope>): <description>`, con lo scope facoltativo. Descrizione all'imperativo, in minuscolo, senza punto finale, entro 72 caratteri (es. `fix(settlement): round shares with largest remainder`).
- **Tipi:** `feat` (funzionalità nuova), `fix` (correzione), `docs`, `test`, `refactor`, `perf`, `style`, `build`, `ci`, `chore`, `revert`.
- **Scope:** l'area toccata, in inglese (es. `db`, `sync`, `auth`, `settlement`, `theme`, `hub`). Le migrazioni del database usano lo scope `db` (es. `feat(db): add member shares table`).
- **Corpo** (facoltativo, dopo una riga vuota): cosa cambia e perché.
- **Modifiche incompatibili:** `!` dopo il tipo o lo scope (es. `feat(db)!: ...`) e un piè di pagina `BREAKING CHANGE: ...`.
- Commit piccoli e coerenti: uno per passo logico, non uno per file.
- Nessun dato personale nei messaggi (regola 2).

## Struttura

| Cartella | Contenuto |
|---|---|
| `app/lib/core/config/` | Configurazione letta da `--dart-define-from-file` (`AppConfig`), flavor della build (`AppFlavor`) e loro coerenza |
| `app/lib/core/display/` | Orientamento: solo verticale sui telefoni (lato corto del display sotto i 600 dp), libero sui tablet |
| `app/lib/core/links/` | Apertura delle pagine web nel browser (`url_launcher`), testi e file al foglio di condivisione (`share_plus`), sostituibili nei test |
| `app/lib/core/money/` | `Money`: importo in centesimi interi e valuta ISO 4217, formato italiano |
| `app/lib/core/push/` | Notifiche push con Firebase Cloud Messaging, sostituibili nei test |
| `app/lib/core/remote/` | Errori delle richieste a Supabase: connessione o risposta d'errore, codice per i log |
| `app/lib/core/router/` | Router (go_router), redirect dello stato dell'avvio, catalogo delle schermate e dei fogli, fogli dal basso con una rotta (`SheetPage`) |
| `app/lib/core/shortcuts/` | Scorciatoie dell'icona dell'app (`quick_actions`), sostituibili nei test |
| `app/lib/core/storage/` | `LocalStore`: piccoli valori del dispositivo (`shared_preferences`), mai dati delle finanze |
| `app/lib/core/system/` | Impostazioni di Android (canale dell'app in `MainActivity.kt`), sostituibili nei test |
| `app/lib/theme/` | Sistema grafico da `docs/spec/stile.md`: token delle otto combinazioni (`tokens.dart`), `AppColors`, `CasaColors` (colori della casa, calcolati in OKLab), scala tipografica in Google Sans Flex, spaziature, raggi, dimensioni e limiti delle classi di larghezza (`dimens.dart`), classe di larghezza della finestra (`window_class.dart`), durate e transizioni, temi dei componenti Material, varianti dei bottoni (`AppButtonStyles`), palette e tema scelti (`appearance.dart`) |
| `app/lib/design/` | Componenti fatti a mano, condivisi tra le schermate: biscotto, banda diagonale, card in evidenza, avviso, card di sezione dell'hub, tessere, riga movimento, riga di pagamento, barra dei Saldi, grafico di andamento, pagine da scorrere, campo importo, barra laterale delle sezioni, "fade through" tra le schede; più il segnaposto, il logo (`AppLogo`), la colonna centrata (`ContentColumn`) e il layout del telefono centrato. Ricevono valori già pronti: niente logica di business |
| `app/assets/fonts/` | Google Sans Flex con la sua licenza `OFL.txt`: istanza del file variabile ufficiale con opsz, ROND e slnt fissati, restano gli assi `wght` e `wdth` (comando in `docs/spec/stile.md`, sezione 3) |
| `app/assets/pets/` | Camminate degli animali della casa dell'hub (WebP, i fotogrammi di un ciclo del passo), scritte da `tools/animali/sprite.py` e lette da `PetSprite` (`app/lib/design/pet_sprite.dart`) |
| `app/lib/features/startup/` | Stato dell'avvio (`StartupGate`): primo passo mancante, stato dell'account letto e salvato per account, schermata d'avvio |
| `app/lib/features/auth/` | Sblocco, accesso, primo accesso (A1–A3), uscita dall'account con conferma |
| `app/lib/features/device/` | Registrazione del dispositivo in `devices` e suo id locale |
| `app/lib/features/household/` | Crea o entra in una casa, inviti (A7–A10) |
| `app/lib/features/location/` | Posizione (A11) |
| `app/lib/features/hub/` | Hub (B1), con le sezioni (`finance_section.dart`, `pets_section.dart`) e il cane della casa che cammina (`hub_dog.dart`); in `sky/` l'ora e il meteo del cielo della casa: posizione del sole, luogo del cielo dalla scelta di A11 (sul server solo arrotondato, per il meteo), meteo dalla Edge Function `weather` |
| `app/lib/features/finance/` | Sezione Finanze: `cache` (cache drift delle finanze, un database per account, cancellato all'uscita), `summary`, `transactions` (D1 e doppio pannello), `manual_entry`, `analytics` (G1: periodo, numeri, fogli; G2: report, CSV e PDF), `accounts`, `history` (linee dei grafici di andamento di H1, G1, H2, H7 e C4.1: `docs/spec/grafici.md`), `investments` (card di H1, H7, H8 e i loro fogli), `savings` (salvadanai: C4, C4.1, C4.2, i loro fogli, le card di C1 e G1) |
| `app/lib/features/news/` | Novità dopo un aggiornamento (`docs/spec/novita.md`): elenco delle voci (`news.dart`), pagina dopo lo sblocco e I12.1 |
| `app/lib/features/notifications/` | Notifiche push (`docs/spec/notifiche.md`): permesso e indirizzo del dispositivo, tocco, nuova versione dell'app per l'avviso dell'hub |
| `app/lib/features/development/` | Funzioni in sviluppo (`docs/spec/impostazioni.md`, I1): elenco, scelta della casa, solo nella build `dev`; `DevelopmentGate` chiude le schermate di una funzione spenta |
| `app/lib/features/pets/` | Animali della casa (`pets`): specie, razze con i loro mantelli, dati, repository; la sezione Animali, solo con la funzione in sviluppo accesa (`docs/spec/animali.md`, sezione 4): M1 (`pet_care_screen.dart`), M2 (`pet_screen.dart`), promemoria e storico (`pet_care*.dart`) con i loro fogli |
| `app/lib/features/profile_photo/` | Foto del profilo (I2 e A3): scelta (Google, propria, iniziale), selettore di foto del sistema sostituibile nei test, ritaglio, repository sul bucket privato `avatars`; le foto si mostrano con `AccountPhoto` (`app/lib/design/`) |
| `app/lib/features/settings/` | Impostazioni (I1–I13): elenco (I1), Account (I2, nome e foto), Aspetto (I3, anche le etichette e il cielo della casa dell'hub, con Posizione I3.1), Casa e membri (I4, con Animali di casa I4.1), Quote predefinite (I5), Rubrica (I8), Categorie e Tag (I6, I7), Sicurezza (I9: blocco automatico, app recenti), Notifiche (I11), Info (I12), PayPal (I13: PayPal.Me, email PayPal, conto di addebito), preferenze dell'account (`PreferencesStore`) |
| `app/lib/features/dev/` | Indice delle schermate e catalogo dei componenti (`/dev/components`), temporanei |
| `app/test/` | Test dell'app; in `test/golden/` i golden test dei componenti (tag `golden`), con le immagini in `test/golden/goldens/`; `readme_golden_test.dart` disegna le schermate del `README.md` (in inglese), sempre con dati inventati |
| `supabase/` | Configurazione locale di Supabase; migrazioni, test pgTAP ed Edge Functions (`eb-*` per le banche, `weather` per il meteo del cielo, `notify` per le notifiche push, `fund-prices` per il prezzo automatico degli investimenti) |
| `.github/` | Workflow (`ci.yml` per le pull request, `goldens.yml` per le immagini dei golden test, `distribute.yml` per le build di prova, `deploy-dev.yml` per migrazioni ed Edge Functions su `dev`), azione comune `actions/flutter-setup`, template della pull request, Dependabot |

Rotte, livelli e tasto indietro: `docs/spec/navigazione.md`. Ogni schermata nuova si aggiunge prima al catalogo (`app/lib/core/router/screen_catalog.dart`).

Ogni componente nuovo si aggiunge anche al catalogo dei componenti (`app/lib/features/dev/component_catalog.dart`): da lì lo leggono la schermata `/dev/components`, i widget test e i golden test. Le icone sono Material Symbols Rounded (`Symbols.*_rounded` di `material_symbols_icons`), mai `Icons.*`.

L'interfaccia Material si importa da `package:material_ui/material_ui.dart`, non da `package:flutter/material.dart` (deprecato). Flutter e Dart si usano sempre tramite fvm: la versione è fissata in `.fvmrc`.

## Comandi

In PowerShell. Da `app/`:

```powershell
fvm flutter pub get                       # dipendenze
fvm dart run build_runner build -d        # generazione del codice (*.g.dart, *.freezed.dart): dopo ogni checkout o pull
fvm flutter analyze                       # analisi: zero problemi
fvm dart format .                         # formattazione
fvm flutter test --exclude-tags golden    # test (i golden girano solo in CI, su Linux)
fvm flutter build apk --release --flavor dev --dart-define-from-file=../private/env.dev.json   # build della release firmata, solo per misurarla
```

La build release richiede `private/key.properties` e il keystore; le build debug no.

**Sul telefono solo build delle Actions:** `distribute.yml` per `dev` (avviato sul branch da provare) e `release.yml` per `prod`, installate da Firebase App Distribution. Mai `fvm flutter run` né `fvm flutter install` dal PC: una build locale ha il numero di build 1 di `pubspec.yaml`, non aggiorna quella di App Distribution e la sostituisce solo disinstallandola, con i dati dell'app.

**Flavor Android:** `dev` (pacchetto `io.github.davekingdoms.homemade.dev`, "Home-made dev") e `prod` (`io.github.davekingdoms.homemade`, "Home-made"), con la stessa chiave di firma. Senza `--flavor` la build fallisce (Gradle costruisce i due flavor, poi Flutter non trova l'APK). Il flavor `prod` si costruisce solo con `release.yml` (dalla 4.12). All'avvio l'app controlla che flavor e `APP_ENV` corrispondano (`dev` solo con `APP_ENV` = `dev`), altrimenti mostra la schermata della configurazione. Le app di `dev` e di `prod` stanno insieme sul telefono.

## CI

`.github/workflows/ci.yml` gira su ogni pull request verso `main` e su ogni push su `main`. Un job per controllo, con il nome usato nel ruleset di `main`:

| Job | Cosa controlla |
|---|---|
| `gitleaks` | Segreti nei commit |
| `app` | Formattazione dei file committati, generazione del codice, `flutter analyze` (anche le info), test senza i golden |
| `golden` | Golden test (`--tags golden`) |
| `tokens` | Contrasti dei token di `docs/spec/stile.md` |
| `database` | Migrazioni e test pgTAP su Supabase avviato nel runner (salta se non ce ne sono) |

**Golden test:** le immagini di riferimento si generano **solo su Linux**, nella CI, perché Windows disegna i caratteri in modo diverso. Per aggiornarle: etichetta `update-goldens` sulla pull request, oppure workflow "Update goldens" avviato a mano sul branch (mai su `main`). Il workflow rigenera le immagini, le committa sul branch a nome di `github-actions[bot]` e fa ripartire la CI; poi `git pull` sul branch. Sul PC i golden non si lanciano.

**Build di prova:** il workflow "Distribute test build" (`distribute.yml`), avviato a mano su un branch, compila l'APK di release del flavor `dev`, firmato con la chiave di caricamento, lo manda ai tester con Firebase App Distribution e annuncia la build nell'app di `dev` (`app_releases`): è l'unico modo di provare un branch sul telefono. Prima della build controlla la configurazione, le chiavi della firma e il gruppo `testers`. Usa i secrets dell'environment `dev`; l'APK non diventa mai un artifact.

**Deploy su `dev`:** il workflow "Deploy to dev" (`deploy-dev.yml`), avviato a mano sul branch da provare, porta su `dev` le migrazioni e le Edge Functions del branch; predefinita la prova (`dry_run`: elenca le migrazioni da portare, senza modifiche). Usa i secrets `SUPABASE_*` dell'environment `dev`, con un token limitato a `dev`. Sostituisce `supabase link` e `db push` dal PC.

**Rilascio:** il workflow "Release" (`release.yml`, environment `prod`) controlla la configurazione, le chiavi della firma e il gruppo `casa`, costruisce l'APK firmato del flavor `prod` (build 1000 + numero dell'esecuzione, versione da `pubspec.yaml`), porta su `prod` migrazioni ed Edge Functions e solo dopo manda l'APK con Firebase App Distribution al gruppo `casa` e annuncia la versione nell'app (`app_releases`). Prima di ogni rilascio si alza la versione in `pubspec.yaml`, con una pull request: il secondo numero con funzionalità nuove (0.7.0), il terzo con sole correzioni (0.6.1). Si avvia a mano da `main`, prima con la prova (`dry_run`, predefinita: costruisce l'APK senza distribuirlo e controlla solo le migrazioni) e poi senza; un tag `v*` rilascia senza prova. L'APK non diventa mai un artifact.

Nei workflow: niente `pull_request_target`, niente segreti nei job delle pull request, nessun artifact, nei log solo esiti.

Dalla radice del repository:

```powershell
supabase start                            # avvia Supabase in locale (serve Docker)
supabase db reset                         # ricrea il database locale dalle migrazioni
supabase test db                          # test pgTAP
supabase stop                             # ferma Supabase
python tools/contrasti/contrasti.py docs/spec/stile.md   # controllo dei contrasti
python tools/logo/logo.py                 # icone Android e SVG del logo (poi node tools/logo/render_png.cjs per i PNG)
```

**Edge Functions** in `supabase/functions/` (Deno, versione in `.dvmrc`; codice comune in `_shared/`), script di servizio in `supabase/scripts/`. Dalla radice: `deno task --config supabase/functions/deno.json fmt:check` (e `lint`, `test`; `fmt` corregge la formattazione).
Le funzioni non leggono mai `private/`: i segreti arrivano dai secrets delle Edge Functions e da Vault.
