import 'package:homemade/core/money/amount_input.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/amount_field.dart';
import 'package:homemade/design/avatar_stack.dart';
import 'package:homemade/design/balance_bar.dart';
import 'package:homemade/design/category_chart.dart';
import 'package:homemade/design/chip_arrow_label.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/design/diagonal_band.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/highlight_segments.dart';
import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_header.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/design/hub_notice.dart';
import 'package:homemade/design/hub_section_card.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/design/location_scene.dart';
import 'package:homemade/design/mini_month_columns.dart';
import 'package:homemade/design/month_columns.dart';
import 'package:homemade/design/notice_card.dart';
import 'package:homemade/design/number_tile.dart';
import 'package:homemade/design/palette_radio_tile.dart';
import 'package:homemade/design/payment_row.dart';
import 'package:homemade/design/pet_sprite.dart';
import 'package:homemade/design/qr_code_box.dart';
import 'package:homemade/design/quick_tiles.dart';
import 'package:homemade/design/section_rail.dart';
import 'package:homemade/design/selection_bar.dart';
import 'package:homemade/design/share_list.dart';
import 'package:homemade/design/swipe_pages.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/design/trend_chart.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:homemade/features/hub/finance_section.dart';
import 'package:homemade/features/hub/hub_notices.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A component of section 8 of `docs/spec/stile.md`, shown with invented
/// data in the component catalog and in the golden tests.
class CatalogEntry {
  const new(
    this.id,
    this.title,
    this.builder, {
    this.hasText = true,
    this.hasGolden = true,
  });

  /// Name of the golden files, in English.
  final String id;

  /// Italian name, as in the specification.
  final String title;

  final WidgetBuilder builder;

  /// Whether it also gets a golden image with the text at 200%.
  final bool hasText;

  /// Whether it has golden images of its own; without, it is in the ones of
  /// its screen.
  final bool hasGolden;
}

/// Every component of the table in section 8.
const componentCatalog = <CatalogEntry>[
  CatalogEntry('navigation_bar', 'Barra di navigazione', _navigationBar),
  CatalogEntry('navigation_rail', 'Barra laterale', _navigationRail),
  CatalogEntry('top_bar', 'Barra in alto', _topBar),
  CatalogEntry('filled_button', 'Bottone principale', _filledButton),
  CatalogEntry('tonal_button', 'Bottone tonale', _tonalButton),
  CatalogEntry('outlined_button', 'Bottone con contorno', _outlinedButton),
  CatalogEntry('text_button', 'Bottone di testo', _textButton),
  CatalogEntry('fab', 'FAB "+"', _fab, hasText: false),
  CatalogEntry('segmented_button', 'Segmented button', _segmentedButton),
  CatalogEntry('chip', 'Chip filtro', _chip),
  CatalogEntry('switch', 'Interruttore', _switch),
  CatalogEntry('radio', 'Radio', _radio),
  CatalogEntry('text_field', 'Campo di testo', _textField),
  CatalogEntry('bottom_sheet', 'Foglio dal basso', _bottomSheet),
  CatalogEntry('notice', 'Avviso', _notice),
  CatalogEntry('card', 'Card', _card),
  CatalogEntry('hub_section_card', "Card sezione dell'hub", _hubSectionCard),
  CatalogEntry('hub_feature_card', "Card Finanze dell'hub", _hubFeatureCard),
  CatalogEntry('quick_tiles', "Tessere dell'hub", _quickTiles),
  CatalogEntry('hub_sections', "Sezioni dell'hub", _hubSections),
  CatalogEntry('hub_header', "Intestazione dell'hub", _hubHeader),
  CatalogEntry('hub_notice', "Avviso dell'hub", _hubNotice),
  CatalogEntry(
    'hub_notices',
    'Zona degli avvisi',
    _hubNotices,
    hasGolden: false,
  ),
  CatalogEntry('number_tile', 'Tessera numerica', _numberTile),
  CatalogEntry('transaction_row', 'Riga movimento', _transactionRow),
  CatalogEntry('selection_bar', 'Barra di selezione', _selectionBar),
  CatalogEntry('total_row', 'Riga di totale', _totalRow),
  CatalogEntry('category_chart', 'Grafico delle categorie', _categoryChart),
  CatalogEntry('month_columns', 'Colonne dei mesi', _monthColumns),
  CatalogEntry(
    'mini_month_columns',
    'Colonne dei mesi piccole',
    _miniMonthColumns,
  ),
  CatalogEntry('trend_chart', 'Grafico di andamento', _trendChart),
  CatalogEntry('avatar_stack', 'Avatar sovrapposti', _avatarStack),
  CatalogEntry(
    'highlight_segments',
    'Scelta nella card in evidenza',
    _highlightSegments,
  ),
  CatalogEntry('danger_dialog', 'Conferma con tasto rosso', _dangerDialog),
  CatalogEntry('share_list', 'Elenco delle quote', _shareList),
  CatalogEntry(
    'member_share_tile',
    'Elenco dei membri con spunta e quota',
    _memberShareTile,
  ),
  CatalogEntry('balance_bar', 'Barra dei Saldi', _balanceBar),
  CatalogEntry('payment_row', 'Riga di pagamento', _paymentRow),
  CatalogEntry('amount_field', 'Campo importo', _amountField),
  CatalogEntry('refresh_indicator', 'Trascina per aggiornare', _refresh),
  CatalogEntry('cookie', 'Biscotto', _cookie),
  CatalogEntry('diagonal_band', 'Banda diagonale', _band, hasText: false),
  CatalogEntry('qr_code', 'Codice QR', _qrCode, hasText: false),
  // With its own golden images, also with large text.
  CatalogEntry('hub_house', "Casa dell'hub", _hubHouse, hasText: false),
  CatalogEntry(
    'hub_house_weather',
    "Casa dell'hub con il meteo",
    _hubHouseWeather,
    hasText: false,
  ),
  CatalogEntry(
    'hub_house_sky',
    "Casa dell'hub con il cielo dell'ora",
    _hubHouseSky,
    hasText: false,
  ),
  CatalogEntry(
    'hub_house_dog',
    "Casa dell'hub con il cane",
    _hubHouseDog,
    hasText: false,
  ),
  CatalogEntry(
    'hub_house_dog_coats',
    "Casa dell'hub con il cane nero e marrone",
    _hubHouseDogCoats,
    hasText: false,
  ),
  CatalogEntry(
    'hub_house_dog_toy',
    "Casa dell'hub con il cane e il peluche",
    _hubHouseDogToy,
    hasText: false,
  ),
  CatalogEntry(
    'location_scene',
    'Scena della posizione',
    _locationScene,
    hasText: false,
  ),
];

// Invented data: example members, merchants and amounts.
const _members = ['Anna', 'Bruno', 'Carla'];
const _toClassify = 8;

void _noop() {}

/// A value that the demo of a component changes when it is used.
class _Demo<T> extends StatefulWidget {
  const new({required this.initial, required this.builder});

  final T initial;
  final Widget Function(BuildContext context, T value, ValueChanged<T> set)
  builder;

  @override
  State<_Demo<T>> createState() => _DemoState<T>();
}

class _DemoState<T> extends State<_Demo<T>> {
  late T _value = widget.initial;

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _value,
    (value) => setState(() => _value = value),
  );
}

/// The variants of a component, one under the other.
class _Variants extends StatelessWidget {
  const new(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: AppSpacing.sm,
    children: children,
  );
}

Widget _navigationBar(BuildContext context) => _Demo<int>(
  initial: 1,
  builder: (context, index, select) => NavigationBar(
    selectedIndex: index,
    onDestinationSelected: select,
    destinations: const [
      NavigationDestination(
        icon: Icon(Symbols.dashboard_rounded),
        selectedIcon: Icon(Symbols.dashboard_rounded, fill: 1),
        label: 'Riepilogo',
      ),
      NavigationDestination(
        icon: Badge(
          label: Text('$_toClassify'),
          child: Icon(Symbols.receipt_long_rounded),
        ),
        selectedIcon: Badge(
          label: Text('$_toClassify'),
          child: Icon(Symbols.receipt_long_rounded, fill: 1),
        ),
        label: 'Movimenti',
        tooltip: 'Movimenti, $_toClassify da classificare',
      ),
      NavigationDestination(
        icon: Icon(Symbols.insights_rounded),
        selectedIcon: Icon(Symbols.insights_rounded, fill: 1),
        label: 'Analisi',
      ),
      NavigationDestination(
        icon: Icon(Symbols.account_balance_rounded),
        selectedIcon: Icon(Symbols.account_balance_rounded, fill: 1),
        label: 'Conti',
      ),
    ],
  ),
);

/// Height of the side bar in the catalog: the "+" and the four tabs, also
/// with the labels at their limit.
const _railHeight = 360.0;

// In a row, as in the Finance shell: the bar is as wide as its tabs.
Widget _navigationRail(BuildContext context) => _Demo<int>(
  initial: 1,
  builder: (context, index, select) => SizedBox(
    height: _railHeight,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionRail(
          selectedIndex: index,
          onDestinationSelected: select,
          action: const FloatingActionButton(
            heroTag: null,
            tooltip: 'Aggiungi',
            onPressed: _noop,
            child: Icon(Symbols.add_rounded),
          ),
          destinations: const [
            NavigationRailDestination(
              icon: Icon(Symbols.dashboard_rounded),
              selectedIcon: Icon(Symbols.dashboard_rounded, fill: 1),
              label: Text('Riepilogo'),
            ),
            NavigationRailDestination(
              icon: Icon(Symbols.receipt_long_rounded),
              selectedIcon: Icon(Symbols.receipt_long_rounded, fill: 1),
              label: Text('Movimenti'),
            ),
            NavigationRailDestination(
              icon: Icon(Symbols.insights_rounded),
              selectedIcon: Icon(Symbols.insights_rounded, fill: 1),
              label: Text('Analisi'),
            ),
            NavigationRailDestination(
              icon: Icon(Symbols.account_balance_rounded),
              selectedIcon: Icon(Symbols.account_balance_rounded, fill: 1),
              label: Text('Conti'),
            ),
          ],
        ),
      ],
    ),
  ),
);

Widget _topBar(BuildContext context) => _Variants([
  // Level 1: back to the hub.
  SizedBox(
    height: AppSizes.topBarHeight,
    child: AppBar(
      primary: false,
      automaticallyImplyLeading: false,
      titleSpacing: AppSpacing.xxs,
      title: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: _noop,
          icon: const Icon(Symbols.chevron_left_rounded),
          label: const Text('Finanze'),
        ),
      ),
    ),
  ),
  // Level 2: back arrow.
  SizedBox(
    height: AppSizes.topBarHeight,
    child: AppBar(
      primary: false,
      leading: const BackButton(onPressed: _noop),
      title: const Text('Dettaglio'),
    ),
  ),
]);

Widget _filledButton(BuildContext context) => _Variants([
  const FilledButton(onPressed: _noop, child: Text('Continua')),
  FilledButton(
    style: context.buttonStyles.compact,
    onPressed: _noop,
    child: const Text('Compatto'),
  ),
  FilledButton.icon(
    onPressed: _noop,
    icon: const Icon(Symbols.add_rounded),
    label: const Text('Nuovo movimento'),
  ),
  const FilledButton(onPressed: null, child: Text('Disattivato')),
]);

Widget _tonalButton(BuildContext context) => _Variants([
  FilledButton.tonal(
    style: context.buttonStyles.tonal,
    onPressed: _noop,
    child: const Text('Promemoria'),
  ),
  FilledButton.tonal(
    style: context.buttonStyles.tonal,
    onPressed: null,
    child: const Text('Disattivato'),
  ),
]);

Widget _outlinedButton(BuildContext context) => _Variants([
  const OutlinedButton(onPressed: _noop, child: Text('Annulla')),
  OutlinedButton(
    style: context.buttonStyles.destructive,
    onPressed: _noop,
    child: const Text('Esci'),
  ),
  const OutlinedButton(onPressed: null, child: Text('Disattivato')),
]);

Widget _textButton(BuildContext context) => const _Variants([
  TextButton(onPressed: _noop, child: Text('Saldi')),
  TextButton(onPressed: null, child: Text('Disattivato')),
]);

Widget _fab(BuildContext context) => const FloatingActionButton(
  heroTag: null,
  tooltip: 'Aggiungi',
  onPressed: _noop,
  child: Icon(Symbols.add_rounded),
);

Widget _segmentedButton(BuildContext context) => _Variants([
  _Demo<bool>(
    initial: true,
    builder: (context, mine, select) => SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: true, label: Text('Miei')),
        ButtonSegment(value: false, label: Text('Casa')),
      ],
      selected: {mine},
      onSelectionChanged: (selection) => select(selection.single),
    ),
  ),
  _Demo<int>(
    initial: 0,
    builder: (context, period, select) => SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 0, label: Text('Mese')),
        ButtonSegment(value: 1, label: Text('Anno')),
        ButtonSegment(value: 2, label: Text('Tutto')),
      ],
      selected: {period},
      onSelectionChanged: (selection) => select(selection.single),
    ),
  ),
]);

Widget _chip(BuildContext context) => Wrap(
  spacing: AppSpacing.xs,
  runSpacing: AppSpacing.xs,
  children: [
    _Demo<bool>(
      initial: true,
      builder: (context, selected, select) => FilterChip(
        label: const Text('Da classificare'),
        selected: selected,
        onSelected: select,
      ),
    ),
    _Demo<bool>(
      initial: false,
      builder: (context, selected, select) => FilterChip(
        label: const Text('Condivise'),
        selected: selected,
        onSelected: select,
      ),
    ),
    const ActionChip(label: ChipArrowLabel('Questo mese'), onPressed: _noop),
    const ActionChip(label: ChipArrowLabel('Tutti i conti')),
  ],
);

Widget _switch(BuildContext context) => _Variants([
  _Demo<bool>(
    initial: true,
    builder: (context, on, set) => SwitchListTile(
      title: const Text('Notifiche'),
      value: on,
      onChanged: set,
    ),
  ),
  const SwitchListTile(
    title: Text('Disattivato'),
    value: false,
    onChanged: null,
  ),
]);

Widget _radio(BuildContext context) => _Demo<AppPalette>(
  initial: AppPalette.teal,
  builder: (context, palette, select) => RadioGroup<AppPalette>(
    groupValue: palette,
    onChanged: (value) => select(value ?? palette),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        for (final option in AppPalette.values)
          PaletteRadioTile(palette: option),
      ],
    ),
  ),
);

Widget _textField(BuildContext context) => const _Variants([
  TextField(decoration: InputDecoration(labelText: 'Descrizione')),
  TextField(
    decoration: InputDecoration(
      labelText: 'Importo',
      errorText: 'Scrivi un importo maggiore di zero',
    ),
  ),
  TextField(
    enabled: false,
    decoration: InputDecoration(labelText: 'Disattivato'),
  ),
]);

Widget _sheetContent(BuildContext context) => Padding(
  padding: const EdgeInsets.fromLTRB(
    AppSpacing.screenMargin,
    0,
    AppSpacing.screenMargin,
    AppSpacing.xl,
  ),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.sm,
    children: [
      Text('Categoria', style: Theme.of(context).textTheme.titleLarge),
      const Text('Scegli la categoria del movimento.'),
    ],
  ),
);

/// A bottom sheet as it looks when open, without a route under it.
class _SheetPreview extends StatefulWidget {
  const new();

  @override
  State<_SheetPreview> createState() => _SheetPreviewState();
}

class _SheetPreviewState extends State<_SheetPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      BottomSheet.createAnimationController(this)..value = 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BottomSheet(
    animationController: _controller,
    // The preview stays in the list: dragging it scrolls the catalog.
    enableDrag: false,
    showDragHandle: true,
    // Dragging the preview closes nothing: it goes back in place.
    onClosing: () => _controller.value = 1,
    builder: _sheetContent,
  );
}

Widget _bottomSheet(BuildContext context) => _Variants([
  const _SheetPreview(),
  FilledButton.tonal(
    style: context.buttonStyles.tonal,
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (context) => SafeArea(child: _sheetContent(context)),
    ),
    child: const Text('Apri il foglio'),
  ),
]);

Widget _notice(BuildContext context) => const _Variants([
  NoticeCard(
    kind: NoticeKind.error,
    title: 'Collegamento scaduto',
    subtitle: 'Collega di nuovo la Banca di prova.',
    actionLabel: 'Collega',
    onAction: _noop,
  ),
  NoticeCard(
    kind: NoticeKind.warning,
    title: 'Movimenti da classificare',
    subtitle: 'Ne restano $_toClassify di questo mese.',
    actionLabel: 'Apri',
    onAction: _noop,
  ),
  NoticeCard(
    kind: NoticeKind.info,
    title: 'Conguaglio in pari',
    subtitle: 'Nessuno deve niente alla casa.',
  ),
]);

Widget _card(BuildContext context) {
  final textTheme = Theme.of(context).textTheme;
  return _Variants([
    Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Casa di prova', style: textTheme.titleMedium),
            Text(
              '${_members.length} membri',
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
    HighlightCard(
      onTap: _noop,
      child: Builder(
        builder: (context) {
          // Inside the card the text styles are the white ones.
          final onCard = Theme.of(context).textTheme;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Saldo della casa',
                style: onCard.titleMedium?.copyWith(
                  color: context.appColors.suPrimarioTenue,
                ),
              ),
              // A large amount shrinks to stay on one line.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  const Money(184250).format(),
                  maxLines: 1,
                  softWrap: false,
                  style: onCard.headlineMedium?.amount,
                ),
              ),
            ],
          );
        },
      ),
    ),
  ]);
}

Widget _hubSectionCard(BuildContext context) => _Variants([
  HubSectionCard(
    icon: Symbols.account_balance_wallet_rounded,
    name: 'Finanze',
    status: '$_toClassify movimenti da classificare',
    facts: [
      HubQuickFact(value: const Money(184250).format(), label: 'Saldo'),
      HubQuickFact(
        value: const Money(-4520).format(sign: MoneySign.always),
        label: 'Conguaglio',
      ),
    ],
    onTap: _noop,
  ),
  const HubSectionCard(icon: Symbols.kitchen_rounded, name: 'Dispensa'),
]);

/// The tiles in cells as wide and as tall as on a phone.
Widget _quickTiles(BuildContext context) {
  final colors = context.appColors;
  PillTile balance(int cents, String caption, {Color? color}) => PillTile(
    label: 'Il tuo saldo',
    value: Money(cents).format(sign: MoneySign.always),
    caption: caption,
    valueColor: color,
    onTap: _noop,
  );
  return Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      for (final tile in <Widget>[
        for (final (value, spoken) in const [
          ('$_toClassify', '$_toClassify transazioni da classificare'),
          ('99+', '120 transazioni da classificare'),
          (
            unknownValue,
            'Da classificare: nessun dato prima della data di inizio',
          ),
        ])
          CookieTile(
            value: value,
            label: 'da classificare',
            semanticLabel: spoken,
            onTap: _noop,
          ),
        PillTile(
          label: 'I tuoi conti',
          value: const Money(564215).format(),
          caption: 'saldo',
          onTap: _noop,
        ),
        // With two members and with three.
        balance(-4730, 'Devi', color: colors.debito),
        balance(3120, 'Ti devono', color: colors.credito),
        balance(0, 'In pari'),
      ])
        SizedBox(width: 100, height: 111, child: tile),
    ],
  );
}

const _bars = [112600, 143700, 95100, 170900, 128100, 155330];

/// The large card of Finance as it usually is.
final _financeFeature = HubFeature(
  label: 'Le tue spese di dicembre',
  value: const Money(155330).format(),
  bars: _bars,
  semanticLabel:
      'Finanze, Le tue spese di dicembre: ${const Money(155330).format()}',
);

Widget _hubFeatureCard(BuildContext context) => _Variants([
  for (final feature in [
    _financeFeature,
    HubFeature(
      label: 'Le tue spese di dicembre',
      value: const Money(0).format(),
      badge: 'Per iniziare',
      semanticLabel:
          'Finanze, Per iniziare, Le tue spese di dicembre: '
          '${const Money(0).format()}',
    ),
    const HubFeature(
      label: 'La casa parte il',
      value: '1° gennaio',
      semanticLabel: 'Finanze, la casa parte il 1° gennaio',
    ),
    null,
  ])
    SizedBox(
      width: 230,
      height: 234,
      child: HubFeatureCard(name: 'Finanze', feature: feature, onTap: _noop),
    ),
]);

/// Four sections of example, with invented numbers: only Finance is built.
/// They are here and in the tests, never in the hub.
final exampleHubSections = <HubSection>[
  HubSection(
    id: 'finance',
    icon: Symbols.account_balance_wallet_rounded,
    name: 'Finanze',
    feature: _financeFeature,
    cookie: const HubCookie(
      value: '$_toClassify',
      label: 'da classificare',
      semanticLabel: '$_toClassify transazioni da classificare',
      onTap: _noop,
    ),
    pill: HubPill(
      label: 'Il tuo saldo',
      value: const Money(-4730).format(sign: MoneySign.always),
      caption: 'Devi',
      onTap: _noop,
    ),
    facts: [
      const HubQuickFact(value: '$_toClassify', label: 'da classificare'),
      HubQuickFact(
        value: const Money(-4730).format(sign: MoneySign.always),
        label: 'Devi',
      ),
    ],
    onTap: _noop,
  ),
  _exampleSection(
    id: 'pantry',
    icon: Symbols.kitchen_rounded,
    name: 'Dispensa',
    feature: ('Prodotti in casa', '42'),
    cookie: ('3', 'in scadenza'),
    pill: ('Lista', '6', 'da comprare'),
  ),
  _exampleSection(
    id: 'documents',
    icon: Symbols.folder_rounded,
    name: 'Documenti',
    feature: ('Documenti salvati', '18'),
    cookie: ('1', 'in scadenza'),
    pill: ('Questo mese', '2', 'nuovi'),
  ),
  _exampleSection(
    id: 'pets',
    icon: Symbols.pets_rounded,
    name: 'Animali',
    feature: ('Prossima visita', '15 marzo'),
    cookie: ('2', 'cose da fare'),
    pill: ('Pappa', '5', 'giorni'),
  ),
];

HubSection _exampleSection({
  required String id,
  required IconData icon,
  required String name,
  required (String, String) feature,
  required (String, String) cookie,
  required (String, String, String) pill,
}) => HubSection(
  id: id,
  icon: icon,
  name: name,
  feature: HubFeature(
    label: feature.$1,
    value: feature.$2,
    semanticLabel: '$name, ${feature.$1}: ${feature.$2}',
  ),
  cookie: HubCookie(
    value: cookie.$1,
    label: cookie.$2,
    semanticLabel: '${cookie.$1} ${cookie.$2}',
    onTap: _noop,
  ),
  pill: HubPill(label: pill.$1, value: pill.$2, caption: pill.$3, onTap: _noop),
  facts: [
    HubQuickFact(value: cookie.$1, label: cookie.$2),
    HubQuickFact(value: pill.$2, label: pill.$3),
  ],
  onTap: _noop,
);

/// The layouts for 1, 2, 3 and 4 sections, in the text limit of the hub.
Widget _hubSections(BuildContext context) => AppTextScale.clamp(
  maxScaleFactor: AppTextScale.hubMax,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    spacing: AppSpacing.sectionGap,
    children: [
      for (var count = 1; count <= exampleHubSections.length; count++)
        HubSections(
          sections: exampleHubSections.take(count).toList(),
          rowHeight: HubSections.baseRowHeight(count, large: false),
        ),
    ],
  ),
);

Widget _hubHeader(BuildContext context) => AppTextScale.clamp(
  maxScaleFactor: AppTextScale.hubMax,
  child: _Variants([
    for (final status in [null, 'Offline · dati delle 9:40', 'Non aggiornato'])
      HubHeader(
        date: 'Sab 21 nov',
        householdName: 'Casa Esempio',
        name: _members.first,
        status: status,
        onOpenSettings: _noop,
      ),
  ]),
);

/// The notices of the hub for [problems] of invented banks, on a device with
/// or without a screen lock.
List<HubNoticeData> exampleHubNotices(
  List<BankProblem> problems, {
  bool secure = true,
  AppRelease? release,
}) => hubNotices(
  bankProblems: problems,
  deviceSecure: secure,
  openAccounts: _noop,
  openSecuritySettings: _noop,
  release: release,
  openRelease: (_) {},
  dismissRelease: _noop,
);

final _release = AppRelease(
  build: 2,
  name: '1.1.0',
  url: Uri.https('example.com', '/app'),
);

const _syncFailed = BankProblem(
  kind: BankProblemKind.syncFailed,
  bankName: 'Banca Esempio',
);
const _otherSyncFailed = BankProblem(
  kind: BankProblemKind.syncFailed,
  bankName: 'Banca Prova',
);
const _consentExpired = BankProblem(
  kind: BankProblemKind.consentExpired,
  bankName: 'Banca Esempio',
);

BankProblem _consentExpiring(int daysLeft) => BankProblem(
  kind: BankProblemKind.consentExpiring,
  bankName: 'Banca Prova',
  daysLeft: daysLeft,
);

/// Each notice, with one bank and with two, then as in the sheet.
Widget _hubNotice(BuildContext context) => _Variants([
  AppTextScale.clamp(
    maxScaleFactor: AppTextScale.hubMax,
    child: Column(
      spacing: AppSpacing.sm,
      children: [
        for (final problems in [
          [_syncFailed],
          [_syncFailed, _otherSyncFailed],
          [_consentExpired],
          [_consentExpiring(0)],
          [_consentExpiring(1)],
          [_consentExpiring(5)],
        ])
          HubNotice(exampleHubNotices(problems).single),
        HubNotice(exampleHubNotices(const [], secure: false).single),
        HubNotice(exampleHubNotices(const [], release: _release).single),
      ],
    ),
  ),
  for (final notice in exampleHubNotices(
    [_syncFailed, _consentExpired, _consentExpiring(5)],
    secure: false,
    release: _release,
  ))
    HubNotice(notice, expanded: true),
]);

/// The zone of a phone with one notice, two and four, then the one of an
/// expanded window with three and four.
Widget _hubNotices(BuildContext context) {
  final all = exampleHubNotices([
    _syncFailed,
    _consentExpired,
    _consentExpiring(5),
  ], secure: false);
  return AppTextScale.clamp(
    maxScaleFactor: AppTextScale.hubMax,
    child: Column(
      spacing: AppSpacing.sectionGap,
      children: [
        for (final (count, maxVisible) in const [
          (1, 1),
          (2, 1),
          (4, 1),
          (3, 3),
          (4, 3),
        ])
          HubNotices(
            notices: all.take(count).toList(),
            maxVisible: maxVisible,
            onShowAll: _noop,
          ),
      ],
    ),
  );
}

// Side by side the tiles are as tall as the taller one, also when an amount
// shrinks to fit.
Widget _numberTile(BuildContext context) => IntrinsicHeight(
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.xs,
    children: [
      Expanded(
        child: NumberTile(
          label: 'Entrate',
          amount: const Money(245000).format(),
        ),
      ),
      Expanded(
        child: NumberTile(
          label: 'Uscite',
          amount: const Money(-131275).format(),
        ),
      ),
    ],
  ),
);

Widget _transactionRow(BuildContext context) => Card(
  clipBehavior: Clip.antiAlias,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      TransactionRow(
        icon: Symbols.north_east_rounded,
        classified: false,
        title: 'Mercato del Borgo',
        subtitle: 'Da classificare · Carta di prova',
        amount: const Money(-4520).format(),
        semanticLabel: 'Mercato del Borgo, 45,20 euro in uscita',
        onTap: _noop,
      ),
      TransactionRow(
        icon: Symbols.restaurant_rounded,
        title: 'Trattoria della Piazza',
        subtitle: 'Ristoranti · Contanti',
        secondLine: 'Condivisa con ${_members[1]}',
        amount: const Money(-3800).format(),
        share: 'tua quota ${const Money(1900).format()}',
        semanticLabel: 'Trattoria della Piazza, 38,00 euro in uscita',
        selected: true,
        onTap: _noop,
      ),
      TransactionRow(
        icon: Symbols.swap_horiz_rounded,
        title: 'Ricarica di prova',
        subtitle: 'Giroconto · Banca Uno → Carta di prova',
        amount: const Money(-5000).format(),
        tags: const [RowTag(Symbols.sync_rounded, 'Automatico')],
        semanticLabel: 'Ricarica di prova, 50,00 euro in uscita',
      ),
      TransactionRow(
        icon: Symbols.calendar_month_rounded,
        classified: false,
        title: 'Negozio di prova',
        subtitle: 'Piano in 3 rate · 1/3 pagate · Carta di prova',
        secondLine: 'Acquisto del 12 ott, prima dell’inizio',
        amount: '3 × ${const Money(3333).format()}',
        tone: TransactionRowTone.muted,
        semanticLabel: 'Negozio di prova, piano in 3 rate',
      ),
      TransactionRow(
        icon: Symbols.payments_rounded,
        title: 'Stipendio di prova',
        subtitle: 'Stipendio · Banca Uno',
        amount: const Money(245000).format(sign: MoneySign.always),
        tone: TransactionRowTone.income,
        semanticLabel: 'Stipendio di prova, 2.450,00 euro in entrata',
      ),
      TransactionRow(
        icon: Symbols.shopping_cart_rounded,
        title: 'Negozio di prova',
        subtitle: 'Alimentari · Banca Uno',
        amount: const Money(-6480).format(),
        tone: TransactionRowTone.offBudget,
        tags: const [
          RowTag(Symbols.block_rounded, 'Fuori dal bilancio', offBudget: true),
        ],
        semanticLabel:
            'Negozio di prova, 64,80 euro in uscita, fuori dal bilancio',
      ),
      TransactionRow(
        icon: Symbols.shopping_cart_rounded,
        title: 'Mercato del Borgo',
        subtitle: 'Alimentari · Banca Uno',
        amount: const Money(-2210).format(),
        tags: const [RowTag(Symbols.schedule_rounded, 'Da inviare')],
        semanticLabel: 'Mercato del Borgo, 22,10 euro in uscita, da inviare',
      ),
      TransactionRow(
        icon: Symbols.north_east_rounded,
        classified: false,
        title: 'Negozio di prova',
        subtitle: 'Da classificare · Banca Uno',
        amount: const Money(-1290).format(),
        tags: const [RowTag(Symbols.error_rounded, 'Non salvato', error: true)],
        semanticLabel: 'Negozio di prova, 12,90 euro in uscita, non salvato',
      ),
      TransactionRow(
        icon: Symbols.north_east_rounded,
        classified: false,
        title: 'Mercato del Borgo',
        subtitle: 'Da classificare · Banca Uno',
        amount: const Money(-4520).format(),
        check: RowCheck.on,
        semanticLabel: 'Mercato del Borgo, 45,20 euro in uscita, scelto',
        onTap: _noop,
      ),
      TransactionRow(
        icon: Symbols.south_west_rounded,
        classified: false,
        title: 'Bonifico di prova',
        subtitle: 'Da classificare · Banca Uno',
        amount: const Money(4500).format(sign: MoneySign.always),
        tone: TransactionRowTone.income,
        check: RowCheck.off,
        semanticLabel: 'Bonifico di prova, 45,00 euro in entrata',
        onTap: _noop,
      ),
      TransactionRow(
        icon: Symbols.calendar_month_rounded,
        classified: false,
        title: 'Negozio di prova',
        subtitle: 'Piano in 3 rate · 1/3 pagate · Carta di prova',
        amount: '3 × ${const Money(3333).format()}',
        tone: TransactionRowTone.muted,
        check: RowCheck.disabled,
        semanticLabel: 'Negozio di prova, piano in 3 rate',
      ),
    ],
  ),
);

Widget _selectionBar(BuildContext context) => const _Variants([
  SelectionBar(count: 3, onClose: _noop, onAll: _noop),
  SelectionActionBar(
    label: 'Classifica 3 movimenti',
    onPressed: _noop,
    note: 'Il piano a rate non si seleziona: si classifica dal suo dettaglio.',
  ),
  SelectionActionBar(
    label: 'Classifica 2 movimenti',
    onPressed: null,
    note: 'Seleziona solo uscite o solo entrate',
  ),
]);

Widget _totalRow(BuildContext context) => _Variants([
  TotalRow(
    label: 'Tua quota: ${const Money(81200).format()}',
    count: '24 movimenti',
  ),
  TotalRow(
    label: 'Totale: ${const Money(123456).format()}',
    count: '1 movimento',
  ),
  TotalRow(
    label:
        'Totale ${const Money(41200).format()} · '
        'Tua quota ${const Money(20600).format()}',
    count: '5 movimenti',
    stacked: true,
  ),
]);

/// Invented categories: name, cents, over the average.
const _categories = <(String, int, String?)>[
  ('Casa', 41200, null),
  ('Cibo', 38640, '60 €'),
  ('Trasporti', 14820, null),
  ('Animali', 9650, null),
  ('Tempo libero', 6400, null),
  ('Salute', 3800, null),
  ('Varie', 2190, null),
];

Widget _categoryChart(BuildContext context) {
  final total = _categories.fold(0, (sum, category) => sum + category.$2);
  String percent(int cents) => '${(cents * 100 / total).round()}%';
  List<CategoryChartEntry> entries({required bool donut}) => [
    for (final (name, cents, over) in _categories)
      CategoryChartEntry(
        name: name,
        value: cents,
        text: donut ? percent(cents) : Money(cents).format(),
        note: over == null ? null : '$over ${donut ? 'in più' : _overAverage}',
        semanticLabel: '$name, ${Money(cents).format()}, ${percent(cents)}',
        onTap: _noop,
      ),
  ];
  return _Variants([
    CategoryChart(
      entries: entries(donut: false),
      othersText: const Money(5990).format(),
    ),
    CategoryChart(
      entries: entries(donut: true),
      donut: true,
      othersText: percent(5990),
    ),
  ]);
}

const _overAverage = 'più della media';

Widget _monthColumns(BuildContext context) => _Variants([
  MonthColumns([
    for (final (label, cents) in const [
      ('luglio', 168430),
      ('agosto', 201270),
      ('settembre al 18', 120200),
    ])
      MonthColumn(
        value: cents,
        amount: Money(cents).formatRounded(),
        label: label,
      ),
  ]),
]);

Widget _miniMonthColumns(BuildContext context) => _Variants([
  MiniMonthColumns([
    for (final (label, cents) in const [
      ('lug', 60000),
      ('ago', 90000),
      ('set', 120000),
    ])
      MonthColumn(value: cents, amount: Money(cents).format(), label: label),
  ], semanticLabel: 'Accantonato a fine mese'),
]);

/// Invented days: a balance that goes down with two incomes, a value over
/// its cost and the steps of a piggy bank.
Widget _trendChart(BuildContext context) {
  final balance = [
    for (var day = 0; day < 60; day++)
      160000 - (day % 30) * 3100 + (day * 37 % 11) * 500 + day * 300,
  ];
  final value = [
    for (var day = 0; day < 60; day++)
      (day < 30 ? 150000 : 200000) + day * 90 + (day * 29 % 7) * 400,
  ];
  final cost = [...List.filled(30, 148000), ...List.filled(30, 198000)];
  final steps = [
    for (var day = 0; day < 60; day++) const [50000, 80000, 120000][day ~/ 20],
  ];
  Widget chart(
    List<int> values, {
    List<int>? second,
    int estimated = 0,
    bool highlighted = false,
  }) => TrendChart(
    values: values,
    secondValues: second,
    valueName: 'Valore',
    secondName: 'Costo',
    estimated: estimated,
    startLabel: '10 gen',
    endLabel: 'oggi',
    dayLabelOf: (index) => 'giorno ${index + 1}',
    semanticLabel: 'Andamento',
    highlighted: highlighted,
  );
  return _Variants([
    chart(balance, estimated: 20),
    chart(value, second: cost),
    chart(steps),
    HighlightCard(
      band: HighlightBand.end,
      child: OnHighlight(
        child: Column(
          children: [
            SwipePages(
              page: 0,
              onPage: (_) {},
              children: [
                chart(balance, highlighted: true),
                chart(value, second: cost, highlighted: true),
              ],
            ),
            PageDots(
              labels: const ['I tuoi conti', 'Investimenti'],
              page: 0,
              onPage: (_) {},
            ),
          ],
        ),
      ),
    ),
  ]);
}

Widget _avatarStack(BuildContext context) => _Variants([
  for (final names in const [
    ['Anna', 'Bruno'],
    ['Anna', 'Bruno', 'Carla', 'Dario', 'Elena'],
  ])
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: AvatarStack(
        names: names,
        semanticLabel: 'Condiviso',
        background: Theme.of(context).colorScheme.surface,
      ),
    ),
]);

Widget _highlightSegments(BuildContext context) => _Variants([
  for (final selected in const ['Importo intero', 'La mia parte'])
    HighlightCard(
      child: HighlightSegments(
        values: const ['Importo intero', 'La mia parte'],
        labelOf: (value) => value,
        selected: selected,
        onSelected: (_) {},
      ),
    ),
]);

Widget _dangerDialog(BuildContext context) => const _Variants([
  DangerDialog(
    title: 'Togliere la tua quota?',
    text: 'La spesa sparirà dai tuoi movimenti.',
    action: 'Togli la mia quota',
  ),
  DangerDialog(
    title: 'Cambiare la data?',
    text: 'Le quote restano come sono.',
    action: 'Cambia',
    checkboxLabel: 'Usa le quote predefinite',
  ),
  DangerDialog(
    title: 'Cambiare la data?',
    text: 'Le quote restano come sono.',
    action: 'Cambia',
    blockedReason: 'Carla non era ancora nella casa.',
  ),
  DangerDialog(
    title: 'Cambiare la data?',
    text: 'Alla nuova data le quote predefinite erano diverse.',
    action: 'Cambia data',
    checkboxLabel: 'Usa le quote predefinite del 3 gen (50/50)',
    initiallyChecked: true,
    destructive: false,
  ),
]);

Widget _shareList(BuildContext context) => Card(
  child: Padding(
    padding: const EdgeInsets.all(AppSpacing.cardPadding),
    child: ShareList(
      entries: [
        (
          name: 'Tu',
          avatar: _members[0],
          note: 'ha pagato',
          amount: const Money(3120).format(),
        ),
        (
          name: _members[1],
          avatar: _members[1],
          note: null,
          amount: const Money(3120).format(),
        ),
        (
          name: 'Ex membro',
          avatar: 'Ex membro',
          note: null,
          amount: const Money(1000).format(),
        ),
      ],
    ),
  ),
);

Widget _memberShareTile(BuildContext context) => Card(
  clipBehavior: Clip.antiAlias,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      MemberShareTile(
        name: 'Tu',
        avatar: _members[0],
        note: 'ha pagato',
        included: true,
        fixed: true,
        amount: const Money(4000).format(),
        percent: '64,1%',
        onToggle: (_) {},
        onTapAmount: _noop,
        onAutomatic: _noop,
      ),
      MemberShareTile(
        name: _members[1],
        included: true,
        amount: const Money(2240).format(),
        percent: '35,9%',
        onToggle: (_) {},
        onTapAmount: _noop,
      ),
      MemberShareTile(
        name: _members[2],
        note: 'Nella casa dal 17 nov',
        included: false,
        enabled: false,
        amount: '—',
      ),
    ],
  ),
);

Widget _balanceBar(BuildContext context) => _Variants([
  BalanceBar(
    value: 0.6,
    label: '${_members[0]} · Deve ricevere',
    amount: const Money(6200).format(sign: MoneySign.always),
  ),
  BalanceBar(
    value: -0.35,
    label: '${_members[1]} · Deve alla casa',
    amount: const Money(-3650).format(sign: MoneySign.always),
  ),
  BalanceBar(
    value: 0,
    label: '${_members[2]} · In pari',
    amount: const Money(0).format(sign: MoneySign.always),
  ),
]);

Widget _paymentRow(BuildContext context) {
  final amount = const Money(4730).format();
  final small = const Money(1200).format();
  return Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PaymentRow(
          name: _members[1],
          text: 'Devi $amount',
          amount: const Money(-4730).format(sign: MoneySign.always),
          tone: PaymentRowTone.debt,
          actionLabel: 'PayPal',
          onAction: _noop,
          onTap: _noop,
          semanticLabel: 'Devi $amount a ${_members[1]}',
        ),
        PaymentRow(
          name: _members[2],
          text: 'Devi $amount',
          amount: const Money(-4730).format(sign: MoneySign.always),
          tone: PaymentRowTone.debt,
          actionLabel: 'Segna come pagato',
          onAction: _noop,
          onTap: _noop,
          semanticLabel: 'Devi $amount a ${_members[2]}',
        ),
        PaymentRow(
          name: _members[1],
          text: '${_members[1]} ti deve $small',
          amount: const Money(1200).format(sign: MoneySign.always),
          tone: PaymentRowTone.credit,
          actionLabel: 'Ricevuto',
          actionStyle: PaymentActionStyle.text,
          onAction: _noop,
          onTap: _noop,
          semanticLabel: '${_members[1]} ti deve $small',
        ),
        PaymentRow(
          name: _members[1],
          text: 'Devi $amount',
          amount: const Money(-4730).format(sign: MoneySign.always),
          tone: PaymentRowTone.debt,
          actionLabel: 'PayPal',
          note: 'Serve la connessione',
          semanticLabel: 'Devi $amount a ${_members[1]}',
        ),
        PaymentRow(
          name: '${_members[2]} ${PaymentRow.arrow} ${_members[1]}',
          avatar: _members[2],
          text: '${_members[2]} deve $small a ${_members[1]}',
          amount: small,
          semanticLabel: '${_members[2]} deve $small a ${_members[1]}',
        ),
        PaymentRow(
          name: 'Tu ${PaymentRow.arrow} ${_members[1]}',
          avatar: _members[1],
          text: '18 nov',
          note: 'Segnato a mano',
          amount: const Money(2500).format(),
          onTap: _noop,
          semanticLabel: 'Hai pagato 25,00 € a ${_members[1]} il 18 nov',
        ),
        PaymentRow(
          name: '${_members[1]} ${PaymentRow.arrow} Tu',
          avatar: _members[1],
          text: '2 nov',
          note: 'Collegato al movimento',
          amount: const Money(6000).format(),
          noteIcon: Symbols.lock_rounded,
          onTap: _noop,
          semanticLabel: '${_members[1]} ti ha pagato 60,00 € il 2 nov',
        ),
      ],
    ),
  );
}

Widget _amountField(BuildContext context) => const _AmountFields();

class _AmountFields extends StatefulWidget {
  const new();

  @override
  State<_AmountFields> createState() => _AmountFieldsState();
}

class _AmountFieldsState extends State<_AmountFields> {
  final _empty = AmountController();
  final _expense = AmountController(1250);
  final _income = AmountController(245000);

  @override
  void dispose() {
    _empty.dispose();
    _expense.dispose();
    _income.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.sm,
    children: [
      AmountField(controller: _empty, label: 'Importo vuoto'),
      AmountField(controller: _expense, label: 'Importo'),
      AmountField(
        controller: _income,
        label: 'Entrata',
        sign: '+',
        color: context.appColors.credito,
        style: Theme.of(context).textTheme.displaySmall,
      ),
    ],
  );
}

// The catalog screen has the live one: pull the whole list down.
Widget _refresh(BuildContext context) => const _Variants([
  RefreshProgressIndicator(value: 0.7, semanticsLabel: 'Aggiornamento'),
  Text('Trascina il catalogo in basso per vederlo in azione.'),
]);

Widget _cookie(BuildContext context) => Wrap(
  spacing: AppSpacing.sm,
  runSpacing: AppSpacing.sm,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: [
    for (final member in _members) CookieAvatar(name: member),
    CookieAvatar(name: _members.first, size: AppSizes.hubAvatar),
    // A bank without a logo: its initial.
    const CookieLogo(name: 'Banca Alfa'),
    const CookieCounter(
      count: _toClassify,
      semanticLabel: '$_toClassify transazioni da classificare',
    ),
  ],
);

/// The house as wide as the column of a phone, with its labels; in an
/// expanded window, reduced where it does not fit; on a low card; and under
/// the height where nothing is drawn.
Widget _hubHouse(BuildContext context) => _Variants([
  for (final house in const [
    HubHouse(unclassified: _toClassify, onOpenFinance: _noop),
    HubHouse(
      unclassified: _toClassify,
      labels: HubHouseLabels.text,
      onOpenFinance: _noop,
    ),
    HubHouse(unclassified: 120, onOpenFinance: _noop),
  ])
    SizedBox(width: 358, height: 406, child: house),
  const FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.topStart,
    child: SizedBox(
      width: 664,
      height: 752,
      child: HubHouse(
        unclassified: _toClassify,
        largeLabel: true,
        onOpenFinance: _noop,
      ),
    ),
  ),
  for (final height in const [200.0, 170.0])
    SizedBox(
      width: 358,
      height: height,
      child: const HubHouse(unclassified: _toClassify, onOpenFinance: _noop),
    ),
  // As text without a badge.
  const SizedBox(
    width: 358,
    height: 300,
    child: HubHouse(labels: HubHouseLabels.text, onOpenFinance: _noop),
  ),
]);

/// The house under the sky of the real hour (section 9.4): dawn, day and
/// sunset; the night is in the house above.
Widget _hubHouseSky(BuildContext context) => _Variants([
  for (final time in const [CasaTime.dawn, CasaTime.day, CasaTime.sunset])
    SizedBox(
      width: 358,
      height: 406,
      child: HubHouse(
        unclassified: _toClassify,
        onOpenFinance: _noop,
        time: time,
      ),
    ),
]);

/// The house under each weather (section 9.4), still: on the hub the
/// weather moves, here its ticker is off.
Widget _hubHouseWeather(BuildContext context) => TickerMode(
  enabled: false,
  child: _Variants([
    for (final (time, weather) in const [
      (CasaTime.day, CasaWeather.cloudy),
      (CasaTime.day, CasaWeather.rain),
      (CasaTime.night, CasaWeather.fog),
      (CasaTime.dawn, CasaWeather.snow),
    ])
      SizedBox(
        width: 358,
        height: 406,
        child: HubHouse(
          unclassified: _toClassify,
          onOpenFinance: _noop,
          time: time,
          weather: weather,
        ),
      ),
  ]),
);

/// The yellow Labrador on the lawn (section 9.1), still: on the hub it
/// walks. By day, at sunset, a little warmer, under the clouds, a little
/// greyer, behind the kennel; at night, also in the snow, it sleeps in the
/// studio.
Widget _hubHouseDog(BuildContext context) => TickerMode(
  enabled: false,
  child: _Variants([
    for (final (time, weather, at) in const [
      (CasaTime.day, CasaWeather.clear, 0.35),
      (CasaTime.sunset, CasaWeather.clear, 0.55),
      (CasaTime.day, CasaWeather.cloudy, 0.72),
      (CasaTime.night, CasaWeather.clear, 0.35),
      (CasaTime.night, CasaWeather.snow, 0.5),
    ])
      SizedBox(
        width: 358,
        height: 406,
        child: HubHouse(
          unclassified: _toClassify,
          onOpenFinance: _noop,
          time: time,
          weather: weather,
          dog: PetSprite.labradorYellow,
          stillDog: at,
        ),
      ),
  ]),
);

/// The black and the chocolate Labrador, by day and asleep at night.
Widget _hubHouseDogCoats(BuildContext context) => TickerMode(
  enabled: false,
  child: _Variants([
    for (final dog in const [
      PetSprite.labradorBlack,
      PetSprite.labradorChocolate,
    ])
      for (final time in const [CasaTime.day, CasaTime.night])
        SizedBox(
          width: 358,
          height: 406,
          child: HubHouse(
            unclassified: _toClassify,
            onOpenFinance: _noop,
            time: time,
            dog: dog,
            stillDog: 0.35,
          ),
        ),
  ]),
);

/// The Labrador with its soft toy (`docs/spec/animali.md`, section 3), in
/// each coat, by day and at sunset: the toy is the same. At night the dog
/// sleeps without it.
Widget _hubHouseDogToy(BuildContext context) => TickerMode(
  enabled: false,
  child: _Variants([
    for (final dog in const [
      PetSprite.labradorYellowToy,
      PetSprite.labradorBlackToy,
      PetSprite.labradorChocolateToy,
    ])
      for (final time in const [CasaTime.day, CasaTime.sunset])
        SizedBox(
          width: 358,
          height: 406,
          child: HubHouse(
            unclassified: _toClassify,
            onOpenFinance: _noop,
            time: time,
            dog: dog,
            stillDog: 0.35,
          ),
        ),
  ]),
);

/// The scene of A11, as wide as the column of a phone.
Widget _locationScene(BuildContext context) =>
    LocationScene(colors: context.casaColors);

/// The QR of an invented link of an invite, of the size of A9.
Widget _qrCode(BuildContext context) => const Align(
  alignment: AlignmentDirectional.centerStart,
  child: QrCodeBox(
    data:
        'https://example.pages.dev/invite/'
        '#t=AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdE&c=K7QMX2PA',
    semanticLabel: "QR del link d'invito",
  ),
);

Widget _band(BuildContext context) => SizedBox(
  height: AppSizes.listRowMinHeight * 2,
  child: ClipRRect(
    borderRadius: BorderRadius.circular(AppRadii.card),
    child: ColoredBox(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: DiagonalBand(color: context.appColors.banda),
    ),
  ),
);
