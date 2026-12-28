<div align="center">

<img src="tools/logo/out/launcher-prod-full.svg" alt="Home-made logo" width="96">

# Home-made

**The finances of a household, from one member to many, in one app.**

Bank movements come in by themselves, you give them a category and split them among the members, and the app works out who owes what to whom.

</div>

<p align="center">
  <img src="app/test/golden/goldens/readme_hub.png" alt="Home: the house, the spending of the month, the movements to classify and the own balance" width="24%">
  <img src="app/test/golden/goldens/readme_summary.png" alt="Summary: the own balance, the spending of the month and the total of the accounts" width="24%">
  <img src="app/test/golden/goldens/readme_movements.png" alt="Movements: own and shared expenses, a transfer and an instalment, day by day" width="24%">
  <img src="app/test/golden/goldens/readme_split.png" alt="Split of an expense in equal shares between two members" width="24%">
</p>
<p align="center">
  <img src="app/test/golden/goldens/readme_balances.png" alt="Balances: who owes and who is owed" width="24%">
  <img src="app/test/golden/goldens/readme_analysis.png" alt="Analysis: the shared spending of a month by category" width="24%">
  <img src="app/test/golden/goldens/readme_savings.png" alt="A piggy bank with its target and what each member put aside" width="24%">
  <img src="app/test/golden/goldens/readme_investment.png" alt="An investment fund with its value and its gain" width="24%">
</p>

<p align="center"><sub>The app is in Italian. Every name, shop and amount in the screenshots is invented.</sub></p>

## Features

- **Bank sync.** Accounts, cards and PayPal are linked through PSD2 with [Enable Banking](https://enablebanking.com/) and read up to three times a day, or on request. Movements can also be added by hand, even offline.
- **Less to classify.** Transfers between own accounts, PayPal settlements between members and instalment plans are recognised automatically, and can be undone.
- **Shares on every line.** A movement can be split into lines, each with its category and a share for each member: the household's default shares, or amounts typed by hand.
- **Balances.** One net balance per member and the few payments that settle everything, with a PayPal.Me shortcut. Money advanced for people outside the household is tracked until it comes back.
- **Analysis and reports.** Shared and personal spending by category against the average, instalments and recurring expenses to come, trips and tags, deductible expenses for the Italian tax return, export to CSV and PDF.
- **Savings and investments.** Piggy banks, personal or shared, with a target; investment funds with gains and savings plans.
- **Private where it matters.** Members see the expenses that involve them, not each other's personal ones, and never each other's accounts. Income is visible to the household. The database enforces it, not the app.
- **A home screen with a house.** Its sky follows the time and the weather of the chosen place, and a household that adds a yellow Labrador sees it walk by.

Phones and tablets have their own layouts, with three palettes in light and dark:

<p align="center">
  <img src="app/test/golden/goldens/readme_tablet.png" alt="Tablet: the list of the movements beside the detail of the selected one" width="85%">
</p>

## Status

In active development, for Android. Builds go to a small group of testers through Firebase App Distribution; the app is not in any store. A pantry with receipts is planned after the finances.

## How it works

```mermaid
flowchart LR
  app["Flutter app<br/>(Android)"] <-->|"RLS, SQL functions"| db[("Supabase<br/>Postgres")]
  app --> fn["Edge Functions<br/>(Deno)"]
  cron["pg_cron"] --> fn
  fn <--> db
  fn <-->|PSD2| eb["Enable Banking"]
  eb <--> banks["Banks"]
  fn -->|push| fcm["Firebase Cloud<br/>Messaging"]
  fcm --> app
```

- **The rules live on the server.** Shares, net balances and visibility are in Postgres (schema, row-level security, SQL functions) and bank sync is in the Edge Functions, so every member gets the same numbers.
- **Bank keys stay on the server.** Each person uses their own Enable Banking application, set up once from the app; its private key is kept in Supabase Vault and never comes back to the device.
- **Amounts are integer cents**, never floating point.
- **Reading works offline** from a cache on the device, and classifications wait in a queue until the connection is back.

| Area | Built with |
|---|---|
| App | Flutter, Riverpod, go_router, drift, Material 3 |
| Backend | Supabase: Postgres, Auth with Google, Storage, Vault, Edge Functions in TypeScript on Deno |
| Banks | Enable Banking (PSD2) |
| Web pages | Cloudflare Pages: bank link return, invites, guide, privacy notice |
| CI and releases | GitHub Actions, Firebase App Distribution |

## Repository

| Folder | Content |
|---|---|
| [`app/`](app) | The Flutter app and its tests |
| [`supabase/`](supabase) | Migrations, pgTAP tests, Edge Functions and service scripts |
| [`docs/spec/`](docs/spec) | Specifications, one per module, written before the code (in Italian) |
| [`infra/pages/`](infra/pages) | Static web pages |
| [`infra/backup/`](infra/backup) | Placeholder: no database backup yet |
| [`tools/`](tools) | Scripts for the logo, the pets, the list of cities and the contrast checks |

## Development

You need [fvm](https://fvm.app/) (the Flutter version is in [`.fvmrc`](.fvmrc)), Docker with the [Supabase CLI](https://supabase.com/docs/guides/local-development) for the database, and [Deno](https://deno.com/) for the Edge Functions.

The app, from `app/`:

```sh
fvm flutter pub get
fvm dart run build_runner build -d        # generated code is not committed
fvm flutter analyze
fvm flutter test --exclude-tags golden    # golden tests run in CI, on Linux
```

The backend, from the root:

```sh
supabase start
supabase db reset                         # local database from the migrations
supabase test db                          # pgTAP tests
deno task --config supabase/functions/deno.json test
```

A build of the app also needs its configuration: [`app/env.example.json`](app/env.example.json) lists the keys, and the real values stay out of the repository.

The screenshots above are golden images drawn by [`readme_golden_test.dart`](app/test/golden/readme_golden_test.dart): when the app changes, the "Update goldens" workflow redraws them with the others.

## Contributing

The rules apply to people and agents alike, and are all in [`CLAUDE.md`](CLAUDE.md) (in Italian). In short: read the specification before writing code, work on a branch with a pull request and a green CI, and never commit secrets or **personal or real data**, not even in tests, commit messages or CI logs.

## Credits

- [Google Sans Flex](app/assets/fonts/OFL.txt), SIL Open Font License
- City list from [GeoNames](https://www.geonames.org/), CC BY 4.0
- Weather from [MET Norway](https://api.met.no/), CC BY 4.0
