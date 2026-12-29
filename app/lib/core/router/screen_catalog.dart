/// Catalog of every screen and bottom sheet of the app, from
/// `docs/spec/navigazione.md`. Routes, placeholders, the screen index and the
/// tests all read it.
library;

import 'package:homemade/features/development/development_feature.dart';

/// Navigation level of a screen (section 1 of the specification).
enum ScreenLevel {
  /// Level 0: no bottom bar.
  global('Livello 0 · globale'),

  /// Level 1: a tab of a section, with the bottom bar.
  section('Livello 1 · schede di Finanze'),

  /// Level 2: full screen above the section.
  detail('Livello 2 · dettagli'),

  /// Level 3: modal bottom sheet, not a route.
  sheet('Livello 3 · fogli dal basso'),

  /// Development screens (section 4 of the specification), outside the
  /// inventory: they are built, not placeholders.
  development('Sviluppo');

  new(this.title);

  final String title;
}

/// Identifier used in place of route parameters: never readable data.
const exampleId = 'example';

/// Code of the component catalog, a development screen.
const componentCatalogCode = 'DEV';

/// Path of invite (A9) opened from the settings (I4), on top of them;
/// `/household/invite` stays the step after "Crea" of A8.
const settingsInvitePath = '/settings/household/invite';

/// Path of Animali di casa (I4.1), on top of Casa e membri (I4).
const settingsPetsPath = '/settings/household/pets';

/// Values of `:kind` in the New entry route (F2), with their Italian names:
/// the segments of F2, which stand for F1 (`docs/spec/inserimento.md`).
const newEntryKinds = <String, String>{
  'expense': 'Spesa',
  'income': 'Entrata',
  'transfer': 'Giroconto',
};

class ScreenEntry {
  const new(
    this.code,
    this.title,
    this.level, {
    this.path,
    this.otherPaths = const {},
    this.opens = const [],
    this.opensOnTop = false,
    this.feature,
  });

  /// Inventory code (A1–M3), or the code of a development screen.
  final String code;

  /// Italian title shown in the interface.
  final String title;

  final ScreenLevel level;

  /// Route path; null for bottom sheets, which are not routes.
  final String? path;

  /// Other paths of the same screen, opened from elsewhere, with what tells
  /// them apart in the screen index: A9 from the settings. Not among the
  /// [exampleLocations], which the buttons of the placeholders open.
  final Map<String, String> otherPaths;

  /// Codes of the screens and sheets reachable from here: the "Si apre da"
  /// column of the specification, read backwards.
  final List<String> opens;

  /// Whether the route is pushed on top of the current screen instead of
  /// rebuilding the stack from its path.
  final bool opensOnTop;

  /// The feature still being built this screen belongs to: with it off the
  /// screen does not open and the screen index does not show it.
  final DevelopmentFeature? feature;

  bool get isSheet => level == ScreenLevel.sheet;

  /// Text of the placeholder title: "‹code› · ‹title›".
  String get label => '$code · $title';

  /// Example locations with their link labels: one per `:kind`, otherwise
  /// a single one with [exampleId] in place of the parameters.
  Map<String, String> get exampleLocations {
    final path = this.path;
    if (path == null) return const {};
    if (path.contains(':kind')) {
      return {
        for (final kind in newEntryKinds.entries)
          path.replaceFirst(':kind', kind.key): '$label · ${kind.value}',
      };
    }
    return {path.replaceAll(RegExp(r':\w+'), exampleId): label};
  }

  /// First example location; null for bottom sheets.
  String? get location => exampleLocations.keys.firstOrNull;
}

const screenCatalog = <ScreenEntry>[
  // Level 0
  ScreenEntry('A1', 'Sblocco', ScreenLevel.global, path: '/unlock'),
  ScreenEntry(
    'A2',
    'Accesso',
    ScreenLevel.global,
    path: '/sign-in',
    opens: ['A3', 'A11'],
  ),
  ScreenEntry(
    'A3',
    'Primo accesso',
    ScreenLevel.global,
    path: '/welcome',
    opens: ['A7'],
  ),
  ScreenEntry(
    'A7',
    'Crea o entra in una casa',
    ScreenLevel.global,
    path: '/household',
    opens: ['A8', 'A10'],
  ),
  ScreenEntry(
    'A8',
    'Crea casa',
    ScreenLevel.global,
    path: '/household/create',
    opens: ['A9'],
  ),
  ScreenEntry(
    'A9',
    'Invita',
    ScreenLevel.global,
    path: '/household/invite',
    otherPaths: {settingsInvitePath: 'dalle impostazioni'},
    opens: ['A11'],
  ),
  ScreenEntry(
    'A10',
    'Entra con invito',
    ScreenLevel.global,
    path: '/household/join',
    opens: ['A11'],
  ),
  ScreenEntry('A11', 'Posizione', ScreenLevel.global, path: '/location'),
  ScreenEntry(
    'B1',
    'Hub',
    ScreenLevel.global,
    path: '/',
    opens: ['C1', 'D1', 'H1', 'H4', 'C2', 'I1', 'B2', 'M1'],
  ),
  ScreenEntry(
    'I1',
    'Impostazioni',
    ScreenLevel.global,
    path: '/settings',
    opens: ['I2', 'I3', 'I9', 'I11', 'I12', 'I4', 'I5', 'H1', 'I13'],
  ),
  ScreenEntry(
    'I2',
    'Account',
    ScreenLevel.global,
    path: '/settings/account',
    opens: ['A2'],
  ),
  ScreenEntry(
    'I3',
    'Aspetto',
    ScreenLevel.global,
    path: '/settings/appearance',
    opens: ['I3.1'],
  ),
  ScreenEntry(
    'I3.1',
    'Posizione',
    ScreenLevel.global,
    path: '/settings/appearance/location',
  ),
  ScreenEntry(
    'I4',
    'Casa e membri',
    ScreenLevel.global,
    path: '/settings/household',
    opens: ['A9', 'I4.1'],
  ),
  ScreenEntry(
    'I4.1',
    'Animali di casa',
    ScreenLevel.global,
    path: settingsPetsPath,
  ),
  ScreenEntry(
    'I5',
    'Quote predefinite',
    ScreenLevel.global,
    path: '/settings/shares',
  ),
  ScreenEntry(
    'I13',
    'PayPal',
    ScreenLevel.global,
    path: '/settings/finance/paypal',
  ),
  ScreenEntry(
    'I6',
    'Categorie',
    ScreenLevel.global,
    path: '/settings/finance/categories',
  ),
  ScreenEntry('I7', 'Tag', ScreenLevel.global, path: '/settings/finance/tags'),
  ScreenEntry(
    'I8',
    'Rubrica persone esterne',
    ScreenLevel.global,
    path: '/settings/finance/people',
  ),
  ScreenEntry(
    'I9',
    'Sicurezza',
    ScreenLevel.global,
    path: '/settings/security',
  ),
  ScreenEntry(
    'I11',
    'Notifiche',
    ScreenLevel.global,
    path: '/settings/notifications',
  ),
  ScreenEntry(
    'I12',
    'Info',
    ScreenLevel.global,
    path: '/settings/info',
    opens: ['I12.1'],
  ),
  ScreenEntry(
    'I12.1',
    'Novità',
    ScreenLevel.global,
    path: '/settings/info/news',
  ),
  ScreenEntry(
    'M1',
    'Animali',
    ScreenLevel.global,
    path: '/pets',
    opens: ['M2'],
    feature: DevelopmentFeature.pets,
  ),
  ScreenEntry(
    'M2',
    "Scheda dell'animale",
    ScreenLevel.global,
    path: '/pets/:petId',
    opens: ['M3'],
    feature: DevelopmentFeature.pets,
  ),
  ScreenEntry(
    'M3',
    'Patologia',
    ScreenLevel.global,
    path: '/pets/:petId/:conditionId',
    feature: DevelopmentFeature.pets,
  ),

  // Level 1: Finance tabs. The "+" button of C1 and D1 opens F2 on Spesa:
  // its segmented button stands for F1.
  ScreenEntry(
    'C1',
    'Riepilogo',
    ScreenLevel.section,
    path: '/finance/summary',
    opens: ['C2', 'C4', 'C5', 'C6', 'H1', 'H4', 'D1', 'F2'],
  ),
  ScreenEntry(
    'D1',
    'Movimenti',
    ScreenLevel.section,
    path: '/finance/transactions',
    opens: ['E1', 'E6', 'D2', 'F2'],
  ),
  ScreenEntry(
    'G1',
    'Analisi',
    ScreenLevel.section,
    path: '/finance/analytics',
    opens: ['G2'],
  ),
  ScreenEntry(
    'H1',
    'I tuoi conti',
    ScreenLevel.section,
    path: '/finance/accounts',
    opens: ['H2', 'H4', 'H5', 'H6', 'H7', 'H8'],
  ),

  // Level 2: details
  ScreenEntry(
    'C2',
    'Saldi',
    ScreenLevel.detail,
    path: '/finance/summary/balances',
    opens: ['C3', 'C5', 'C6'],
  ),
  ScreenEntry(
    'C3',
    'Dettaglio persona',
    ScreenLevel.detail,
    path: '/finance/summary/balances/people/:personId',
    opens: ['C5', 'E1'],
  ),
  ScreenEntry(
    'C4',
    'Salvadanai',
    ScreenLevel.detail,
    path: '/finance/summary/savings',
    opens: ['C4.1', 'C4.2'],
  ),
  ScreenEntry(
    'C4.1',
    'Dettaglio salvadanaio',
    ScreenLevel.detail,
    path: '/finance/summary/savings/:piggyBankId',
    opens: ['E1'],
  ),
  ScreenEntry(
    'C4.2',
    'Nuovo salvadanaio',
    ScreenLevel.detail,
    path: '/finance/summary/savings/new',
    opens: ['C4.1'],
  ),
  ScreenEntry(
    'E1',
    'Dettaglio transazione',
    ScreenLevel.detail,
    path: '/finance/transactions/:transactionId',
    opens: ['E2', 'E3', 'E4', 'E5'],
  ),
  // Next to D1, not under it: pushed on top of the list.
  ScreenEntry(
    'E6',
    'Dettaglio del piano a rate',
    ScreenLevel.detail,
    path: '/finance/plans/:planId',
    opensOnTop: true,
  ),
  ScreenEntry(
    'F2',
    'Nuovo movimento',
    ScreenLevel.detail,
    path: '/finance/new/:kind',
    opens: ['E2', 'E3'],
    opensOnTop: true,
  ),
  ScreenEntry(
    'G2',
    'Report',
    ScreenLevel.detail,
    path: '/finance/analytics/reports',
    opens: ['G2.1', 'G2.2'],
  ),
  ScreenEntry(
    'G2.1',
    'Viaggio o etichetta',
    ScreenLevel.detail,
    path: '/finance/analytics/reports/tags/:tagId',
    opens: ['D1'],
  ),
  ScreenEntry(
    'G2.2',
    'Spese per il 730',
    ScreenLevel.detail,
    path: '/finance/analytics/reports/deductions',
    opens: ['D1'],
  ),
  ScreenEntry(
    'H2',
    'Dettaglio conto',
    ScreenLevel.detail,
    path: '/finance/accounts/:accountId',
    opens: ['H3', 'H4', 'D1'],
  ),
  ScreenEntry(
    'H4',
    'Collega banca',
    ScreenLevel.detail,
    path: '/finance/accounts/link',
    opens: ['H6'],
  ),
  ScreenEntry(
    'H5',
    'Conto manuale',
    ScreenLevel.detail,
    path: '/finance/accounts/new',
    opens: ['H2'],
  ),
  ScreenEntry(
    'H6',
    'La tua applicazione Enable Banking',
    ScreenLevel.detail,
    path: '/finance/accounts/credentials',
  ),
  ScreenEntry(
    'H7',
    'Dettaglio investimento',
    ScreenLevel.detail,
    path: '/finance/accounts/investments/:investmentId',
  ),
  ScreenEntry(
    'H8',
    'Nuovo investimento',
    ScreenLevel.detail,
    path: '/finance/accounts/investments/new',
    opens: ['H7'],
  ),

  // Level 3: bottom sheets
  ScreenEntry('B2', 'Avvisi', ScreenLevel.sheet, opens: ['H1', 'H4']),
  ScreenEntry('D2', 'Filtri', ScreenLevel.sheet),
  ScreenEntry('E2', 'Scelta categoria', ScreenLevel.sheet),
  ScreenEntry('E3', 'Ripartizione', ScreenLevel.sheet),
  ScreenEntry('E4', 'Rimborsabile da terzi', ScreenLevel.sheet),
  ScreenEntry('E5', 'Tipo di movimento', ScreenLevel.sheet),
  ScreenEntry('H3', 'Conta i contanti', ScreenLevel.sheet),
  // Sheets with a route, to come back after PayPal.Me and from the links
  // (`docs/spec/navigazione.md`).
  ScreenEntry(
    'C5',
    'Pagamento',
    ScreenLevel.sheet,
    path: '/finance/summary/pay/:memberId',
  ),
  ScreenEntry(
    'C6',
    'Saldo iniziale tra i membri',
    ScreenLevel.sheet,
    path: '/finance/summary/initial-balance',
  ),

  // Development: opened from the screen index, back returns there.
  ScreenEntry(
    componentCatalogCode,
    'Catalogo dei componenti',
    ScreenLevel.development,
    path: '/dev/components',
    opensOnTop: true,
  ),
];

/// The catalog entry with the given inventory [code].
ScreenEntry screenByCode(String code) =>
    screenCatalog.firstWhere((entry) => entry.code == code);
