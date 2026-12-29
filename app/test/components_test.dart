import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/money/amount_input.dart';
import 'package:homemade/design/amount_field.dart';
import 'package:homemade/design/balance_bar.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/hub_section_card.dart';
import 'package:homemade/design/notice_card.dart';
import 'package:homemade/design/number_tile.dart';
import 'package:homemade/design/palette_radio_tile.dart';
import 'package:homemade/design/pressable.dart';
import 'package:homemade/design/quick_tiles.dart';
import 'package:homemade/design/transaction_row.dart';
import 'package:homemade/features/dev/component_catalog.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/design_harness.dart';
import 'helpers/spec.dart';

const (AppPalette, Brightness) _tealDark = (AppPalette.teal, Brightness.dark);
const (AppPalette, Brightness) _tealLight = (AppPalette.teal, Brightness.light);

/// Matches a size with both sides of at least 48: the minimum touch target.
final Matcher _isTouchTarget = predicate<Size>(
  (size) =>
      size.width >= AppSizes.minTouchTarget &&
      size.height >= AppSizes.minTouchTarget,
  'at least 48 × 48',
);

void main() {
  setUpAll(loadAppFonts);

  group('catalog', () {
    test('has every component of section 8, once', () {
      final ids = componentCatalog.map((entry) => entry.id).toSet();
      final titles = componentCatalog.map((entry) => entry.title).toSet();
      expect(ids, hasLength(componentCatalog.length));
      expect(titles, hasLength(componentCatalog.length));
      expect(componentCatalog, hasLength(48));
    });

    for (final entry in componentCatalog) {
      for (final combination in combinations) {
        testWidgets(
          '${entry.id} builds in ${describeCombination(combination)}',
          (tester) async {
            await pumpInTheme(
              tester,
              combination,
              Builder(builder: entry.builder),
            );
            expect(tester.takeException(), isNull);
          },
        );
      }

      if (entry.hasText) {
        testWidgets('${entry.id} fits with the text at 200%', (tester) async {
          await pumpInTheme(
            tester,
            _tealDark,
            Builder(builder: entry.builder),
            textScale: 2,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the side bar shows its tabs whole, also at 200%', (
      tester,
    ) async {
      final rail = componentCatalog.singleWhere(
        (entry) => entry.id == 'navigation_rail',
      );
      for (final textScale in [1.0, 2.0]) {
        await pumpInTheme(
          tester,
          _tealDark,
          Builder(builder: rail.builder),
          textScale: textScale,
        );
        final tabs = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byType(Scrollable),
          ),
        );
        expect(tabs.position.maxScrollExtent, 0, reason: '$textScale');
      }
    });
  });

  group('cookie', () {
    test('the border has twelve lobes', () {
      const size = 100.0;
      final path = const CookieBorder().getOuterPath(
        Offset.zero & const Size.square(size),
      );
      const center = Offset(size / 2, size / 2);
      // Between the bottom of a hollow and the tip of a lobe.
      const radius = size / 2 * (1 - CookieBorder.depth / 2);
      Offset at(double turns) {
        final angle = 2 * math.pi * turns;
        return center + Offset(math.sin(angle), -math.cos(angle)) * radius;
      }

      expect(CookieBorder.lobes, 12);
      expect(path.contains(center), isTrue);
      for (var lobe = 0; lobe < CookieBorder.lobes; lobe++) {
        expect(path.contains(at(lobe / 12)), isTrue, reason: 'lobe $lobe');
        expect(
          path.contains(at((lobe + 0.5) / 12)),
          isFalse,
          reason: 'hollow after lobe $lobe',
        );
      }
    });

    testWidgets('the avatar shows the initial and reads the name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpInTheme(
        tester,
        _tealDark,
        const CookieAvatar(name: 'anna', size: AppSizes.hubAvatar),
      );

      expect(find.text('A'), findsOneWidget);
      expect(find.bySemanticsLabel('anna'), findsOneWidget);
      expect(
        tester.getSize(find.byType(CookieAvatar)),
        const Size.square(AppSizes.hubAvatar),
      );
      // Subdued accent as a fill, with its own text colour (section 2.2).
      final text = tester.widget<Text>(find.text('A'));
      expect(text.style?.color, tealDark.onTertiary);
      semantics.dispose();
    });

    testWidgets('the counter reads what it counts', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpInTheme(
        tester,
        _tealLight,
        const CookieCounter(
          count: 8,
          semanticLabel: '8 transazioni da classificare',
        ),
      );

      expect(find.text('8'), findsOneWidget);
      expect(
        find.bySemanticsLabel('8 transazioni da classificare'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('highlighted card', () {
    testWidgets('is primaryContainer with white text and can be tapped', (
      tester,
    ) async {
      var taps = 0;
      await pumpInTheme(
        tester,
        _tealLight,
        HighlightCard(
          onTap: () => taps++,
          child: Builder(
            builder: (context) => Text(
              'Saldo della casa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
      );

      final material = tester.widget<Material>(
        find.descendant(
          of: find.byType(HighlightCard),
          matching: find.byType(Material),
        ),
      );
      expect(material.color, tealLight.primaryContainer);
      final text = tester.widget<Text>(find.text('Saldo della casa'));
      expect(text.style?.color, tealLight.onPrimaryContainer);
      expect(tester.getSize(find.byType(HighlightCard)), _isTouchTarget);

      await tester.tap(find.byType(HighlightCard));
      expect(taps, 1);
    });
  });

  group('notice', () {
    for (final kind in NoticeKind.values) {
      testWidgets('${kind.name} has its icon, its name and its colour', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        var actions = 0;
        await pumpInTheme(
          tester,
          _tealLight,
          NoticeCard(
            kind: kind,
            title: 'Titolo di prova',
            subtitle: 'Sottotitolo di prova',
            actionLabel: 'Apri',
            onAction: () => actions++,
          ),
        );

        final icon = tester.widget<Icon>(find.byIcon(kind.icon));
        final colors = Theme.of(tester.element(find.byType(NoticeCard)))
            .extension<AppColors>()!;
        expect(icon.color, switch (kind) {
          NoticeKind.error => tealLight.error,
          NoticeKind.warning => colors.avviso,
          NoticeKind.info => tealLight.primary,
        });
        // The kind is said in words too, not by the colour alone.
        expect(
          find.bySemanticsLabel(RegExp('^${kind.label}\\s+Titolo di prova')),
          findsOneWidget,
        );
        expect(
          tester.widget<Card>(find.byType(Card)).color,
          tealLight.surfaceContainerHigh,
        );

        expect(tester.getSize(find.byType(FilledButton)), _isTouchTarget);
        await tester.tap(find.text('Apri'));
        expect(actions, 1);
        semantics.dispose();
      });
    }

    testWidgets('without an action it has no button', (tester) async {
      await pumpInTheme(
        tester,
        _tealDark,
        const NoticeCard(kind: NoticeKind.info, title: 'Titolo di prova'),
      );
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('hub section card', () {
    testWidgets('an active section shows state and facts and opens', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await pumpInTheme(
        tester,
        _tealDark,
        HubSectionCard(
          icon: Symbols.account_balance_wallet_rounded,
          name: 'Finanze',
          status: 'Tutto in ordine',
          facts: const [
            HubQuickFact(value: '12', label: 'Movimenti'),
            HubQuickFact(value: '3', label: 'Conti'),
            HubQuickFact(value: '9', label: 'Di troppo'),
          ],
          onTap: () => taps++,
        ),
      );

      expect(find.text('Tutto in ordine'), findsOneWidget);
      expect(find.text('Movimenti'), findsOneWidget);
      expect(find.text('Conti'), findsOneWidget);
      // Two quick facts at most.
      expect(find.text('Di troppo'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Finanze')), findsOneWidget);
      expect(tester.getSize(find.byType(HubSectionCard)), _isTouchTarget);

      await tester.tap(find.text('Finanze'));
      expect(taps, 1);
      semantics.dispose();
    });

    testWidgets('a section that is not built yet is "In arrivo"', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpInTheme(
        tester,
        _tealDark,
        const HubSectionCard(
          icon: Symbols.kitchen_rounded,
          name: 'Dispensa',
          status: 'Ignorato',
          facts: [HubQuickFact(value: '1', label: 'Ignorato anche questo')],
        ),
      );

      expect(find.text(HubSectionCard.comingSoonLabel), findsOneWidget);
      expect(find.text('Ignorato'), findsNothing);
      expect(find.text('Ignorato anche questo'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'Dispensa\s+In arrivo')),
        findsOneWidget,
      );
      final colors = Theme.of(tester.element(find.byType(HubSectionCard)))
          .extension<AppColors>()!;
      final status = tester.widget<Text>(
        find.text(HubSectionCard.comingSoonLabel),
      );
      expect(status.style?.color, colors.testoTerziario);
      semantics.dispose();
    });
  });

  group('quick tiles', () {
    const cell = Size(111, 111);

    testWidgets('the cookie tile reads its whole sentence', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await pumpInTheme(
        tester,
        _tealDark,
        SizedBox.fromSize(
          size: cell,
          child: CookieTile(
            value: '8',
            label: 'da classificare',
            semanticLabel: '8 transazioni da classificare',
            onTap: () => taps++,
          ),
        ),
      );

      expect(find.text('8'), findsOneWidget);
      expect(find.text('da classificare'), findsOneWidget);
      expect(
        find.bySemanticsLabel('8 transazioni da classificare'),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(CookieTile)), cell);

      await tester.tap(find.byType(CookieTile));
      expect(taps, 1);
      semantics.dispose();
    });

    testWidgets('the cookie is the largest square of the cell, with the text '
        'from 96', (tester) async {
      for (final (width, height, text) in const [
        (111.0, 111.0, true),
        (111.0, 96.0, true),
        (111.0, 95.0, false),
        (60.0, 111.0, false),
      ]) {
        await pumpInTheme(
          tester,
          _tealDark,
          SizedBox(
            width: width,
            height: height,
            child: const CookieTile(
              value: '8',
              label: 'da classificare',
              semanticLabel: '8 transazioni da classificare',
            ),
          ),
        );
        expect(
          tester.getSize(
            find.descendant(
              of: find.byType(CookieTile),
              matching: find.byType(Pressable),
            ),
          ),
          Size.square(math.min(width, height)),
        );
        expect(
          find.textContaining('classificare'),
          text ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('the cookie never breaks a word', (tester) async {
      for (final textScale in [1.0, 1.3, 2.0]) {
        for (final size in [96.0, 101.0, 111.0]) {
          await pumpInTheme(
            tester,
            _tealDark,
            SizedBox.square(
              dimension: size,
              child: const CookieTile(
                value: '8',
                label: 'da classificare',
                semanticLabel: '8 transazioni da classificare',
              ),
            ),
            textScale: textScale,
          );
          final whole = find.text('da classificare').evaluate().isNotEmpty;
          if (!whole) {
            expect(find.text('da'), findsOneWidget);
            expect(find.text('classificare'), findsOneWidget);
          }
          for (final text in tester.widgetList<Text>(find.byType(Text))) {
            expect(text.maxLines, 1);
          }
          // Nor is a word cut with dots.
          for (final line in tester.renderObjectList<RenderParagraph>(
            find.byType(RichText),
          )) {
            expect(line.didExceedMaxLines, isFalse, reason: '$size $textScale');
          }
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('the pill tile reads label, value and caption', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await pumpInTheme(
        tester,
        _tealDark,
        SizedBox.fromSize(
          size: cell,
          child: PillTile(
            label: 'Il tuo saldo',
            value: '−47,30 €',
            caption: 'Devi',
            valueColor: tealDark.debito,
            onTap: () => taps++,
          ),
        ),
      );

      expect(
        find.bySemanticsLabel('Il tuo saldo: −47,30 €, Devi'),
        findsOneWidget,
      );
      final value = tester.widget<Text>(find.text('−47,30 €'));
      expect(value.style?.color, tealDark.debito);
      expect(value.style?.fontFeatures, const [FontFeature.tabularFigures()]);
      expect(tester.getSize(find.byType(PillTile)), cell);

      await tester.tap(find.byType(PillTile));
      expect(taps, 1);
      semantics.dispose();
    });
  });

  testWidgets('number tile: caption and amount, read together', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpInTheme(
      tester,
      _tealDark,
      const NumberTile(label: 'Entrate', amount: '2.450,00'),
    );

    expect(find.text('Entrate'), findsOneWidget);
    expect(find.text('2.450,00'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Entrate\s+2\.450,00')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('transaction row: a list row with a tabular amount', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await pumpInTheme(
      tester,
      _tealDark,
      Material(
        child: TransactionRow(
          icon: Symbols.shopping_cart_rounded,
          title: 'Mercato del Borgo',
          subtitle: 'Alimentari · Banca Uno',
          secondLine: 'Condivisa con Bruno',
          amount: '−45,20 €',
          share: 'tua quota 22,60 €',
          tags: const [RowTag(Symbols.receipt_rounded, '730')],
          semanticLabel: 'Mercato del Borgo, 45,20 euro in uscita',
          onTap: () => taps++,
        ),
      ),
    );

    for (final text in [
      'Mercato del Borgo',
      'Alimentari · Banca Uno',
      'Condivisa con Bruno',
      'tua quota 22,60 €',
      '730',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    final amount = tester.widget<Text>(find.text('−45,20 €'));
    expect(amount.style?.fontFeatures, const [FontFeature.tabularFigures()]);
    expect(amount.style?.fontWeight, FontWeight.w600);
    // An expense is never in the colour of a debt.
    final scheme = Theme.of(tester.element(find.text('−45,20 €'))).colorScheme;
    expect(amount.style?.color, scheme.onSurface);
    expect(
      tester.getSize(find.byType(TransactionRow)).height,
      greaterThanOrEqualTo(AppSizes.listRowMinHeight),
    );
    // One label for the whole row.
    expect(
      find.bySemanticsLabel('Mercato del Borgo, 45,20 euro in uscita'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Condivisa')), findsNothing);

    await tester.tap(find.byType(TransactionRow));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('transaction row: the arrow of a transfer is an icon', (
    tester,
  ) async {
    await pumpInTheme(
      tester,
      _tealDark,
      const Material(
        child: TransactionRow(
          icon: Symbols.swap_horiz_rounded,
          title: 'PayPal',
          subtitle: 'Giroconto · Banca Uno → PayPal',
          amount: '−45,00 €',
          semanticLabel: 'PayPal',
        ),
      ),
    );

    expect(find.byIcon(Symbols.arrow_forward_rounded), findsOneWidget);
    expect(
      find.text('Giroconto · Banca Uno → PayPal', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('transaction row: income in the credit colour', (tester) async {
    await pumpInTheme(
      tester,
      _tealDark,
      const Material(
        child: TransactionRow(
          icon: Symbols.south_west_rounded,
          classified: false,
          title: 'Bonifico di prova',
          subtitle: 'Da classificare · Banca Uno',
          amount: '+45,00 €',
          tone: TransactionRowTone.income,
          semanticLabel: 'Bonifico di prova',
        ),
      ),
    );

    final context = tester.element(find.text('+45,00 €'));
    expect(
      tester.widget<Text>(find.text('+45,00 €')).style?.color,
      context.appColors.credito,
    );
  });

  for (final (palette, brightness) in combinations) {
    testWidgets('transaction row: out of the budget in its own colour, '
        '${palette.name} ${brightness.name}', (tester) async {
      await pumpInTheme(
        tester,
        (palette, brightness),
        const Material(
          child: TransactionRow(
            icon: Symbols.shopping_cart_rounded,
            title: 'Negozio di prova',
            subtitle: 'Alimentari · Banca Uno',
            amount: '−64,80 €',
            tone: TransactionRowTone.offBudget,
            tags: [
              RowTag(
                Symbols.block_rounded,
                'Fuori dal bilancio',
                offBudget: true,
              ),
              RowTag(Symbols.receipt_rounded, '730'),
            ],
            semanticLabel: 'Negozio di prova',
          ),
        ),
      );

      final tokens = tokensOf(palette, brightness);
      Color? colorOf(String text) =>
          tester.widget<Text>(find.text(text)).style?.color;
      for (final text in [
        'Negozio di prova',
        '−64,80 €',
        'Fuori dal bilancio',
      ]) {
        expect(colorOf(text), tokens.fuoriBilancio, reason: text);
      }
      expect(colorOf('730'), tokens.onSurfaceVariant);
    });
  }

  group('with the text at 200%', () {
    testWidgets('the transaction row puts the amount under the texts', (
      tester,
    ) async {
      await pumpInTheme(
        tester,
        _tealDark,
        const Material(
          child: TransactionRow(
            icon: Symbols.shopping_cart_rounded,
            title: 'Mercato del Borgo',
            subtitle: 'Spesa',
            amount: '−45,20 €',
            semanticLabel: 'Mercato del Borgo',
          ),
        ),
        textScale: 2,
      );

      final counterparty = tester.getRect(find.text('Mercato del Borgo'));
      final amount = tester.getRect(find.text('−45,20 €'));
      expect(amount.top, greaterThanOrEqualTo(counterparty.bottom));
      expect(amount.left, counterparty.left);
      // The counterparty keeps the width of the row, minus the icon.
      final row = tester.getRect(find.byType(TransactionRow));
      expect(counterparty.width, greaterThan(row.width / 2));
    });

    testWidgets('the number tile keeps the amount on one line', (tester) async {
      const amount = '−1.312,75 €';
      await pumpInTheme(
        tester,
        _tealDark,
        const Row(
          children: [
            Expanded(
              child: NumberTile(label: 'Entrate', amount: '0,00 €'),
            ),
            Expanded(
              child: NumberTile(label: 'Uscite', amount: amount),
            ),
          ],
        ),
        textScale: 2,
      );

      final style = tester.widget<Text>(find.text(amount)).style!;
      final oneLine = 2 * style.fontSize! * style.height!;
      expect(tester.getSize(find.text(amount)).height, oneLine);
      expect(
        tester.getRect(find.text(amount)).right,
        lessThanOrEqualTo(tester.getRect(find.byType(NumberTile).last).right),
      );
    });

    testWidgets('the hub section card stops at 130%', (tester) async {
      await pumpInTheme(
        tester,
        _tealDark,
        HubSectionCard(
          icon: Symbols.account_balance_wallet_rounded,
          name: 'Finanze',
          onTap: () {},
        ),
        textScale: 2,
      );

      final scaler = MediaQuery.textScalerOf(
        tester.element(find.text('Finanze')),
      );
      expect(scaler.scale(10), closeTo(13, 1e-9));
    });

    testWidgets('the error of a text field wraps instead of being cut', (
      tester,
    ) async {
      const message = 'Scrivi un importo maggiore di zero';
      await pumpInTheme(
        tester,
        _tealDark,
        const Material(
          child: TextField(
            decoration: InputDecoration(
              labelText: 'Importo',
              errorText: message,
            ),
          ),
        ),
        textScale: 2,
      );

      final style = Theme.of(tester.element(find.text(message))).textTheme;
      final oneLine = 2 * style.bodySmall!.fontSize! * style.bodySmall!.height!;
      expect(tester.getSize(find.text(message)).height, greaterThan(oneLine));
    });
  });

  group('balance bar', () {
    for (final (value, label, amount) in const [
      (0.6, 'Deve ricevere', '+62,00'),
      (-0.35, 'Deve alla casa', '−36,50'),
    ]) {
      testWidgets('$label: sign and words, not the colour alone', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpInTheme(
          tester,
          _tealLight,
          BalanceBar(value: value, label: label, amount: amount),
        );

        expect(find.text(label), findsOneWidget);
        expect(find.bySemanticsLabel('$label, $amount'), findsOneWidget);
        final colors = Theme.of(tester.element(find.byType(BalanceBar)))
            .extension<AppColors>()!;
        expect(
          tester.widget<Text>(find.text(amount)).style?.color,
          value < 0 ? colors.debito : colors.credito,
        );
        semantics.dispose();
      });
    }

    testWidgets('an even balance has the neutral colour', (tester) async {
      await pumpInTheme(
        tester,
        _tealLight,
        const BalanceBar(value: 0, label: 'In pari', amount: '0,00'),
      );
      expect(
        tester.widget<Text>(find.text('0,00')).style?.color,
        tealLight.onSurface,
      );
    });
  });

  group('amount field', () {
    Future<AmountController> pump(WidgetTester tester, {int? max}) async {
      final controller = AmountController(1250);
      addTearDown(controller.dispose);
      await pumpInTheme(
        tester,
        _tealDark,
        AmountField(controller: controller, label: 'Importo', max: max),
      );
      return controller;
    }

    testWidgets('writes with the numeric keyboard of the system, in place of '
        'the first amount', (tester) async {
      final semantics = tester.ensureSemantics();
      final controller = await pump(tester);
      expect(controller.text, '12,50');
      expect(find.bySemanticsLabel('Importo'), findsOneWidget);
      expect(tester.getSize(find.byType(AmountField)), _isTouchTarget);

      // The whole box takes the tap, not only the digits.
      await tester.tapAt(
        tester.getTopLeft(find.byType(AmountField)) + const Offset(24, 24),
      );
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(controller.selection.textInside(controller.text), '12,50');
      expect(
        tester.testTextInput.setClientArgs?['inputType'],
        containsPair('decimal', true),
      );
      await tester.enterText(find.byType(TextField), '7.5');
      expect(controller.text, '7,5');
      expect(controller.cents, 750);
      semantics.dispose();
    });

    testWidgets('a tap opens the keyboard again after the back of Android '
        'closed it', (tester) async {
      final controller = await pump(tester);
      final edge =
          tester.getTopLeft(find.byType(AmountField)) + const Offset(24, 24);
      await tester.tapAt(edge);
      await tester.pump();
      await tester.enterText(find.byType(TextField), '6');
      // The keyboard goes, the focus stays.
      tester.testTextInput.hide();
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.tapAt(edge);
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      // Writing goes on from where it was.
      expect(controller.text, '6');
      expect(controller.selection.isCollapsed, isTrue);
    });

    testWidgets('a tap on the digits selects them all, the next one moves '
        'the cursor', (tester) async {
      final controller = await pump(tester);
      controller.selection = const TextSelection.collapsed(offset: 0);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(controller.selection.textInside(controller.text), '12,50');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(controller.selection.isCollapsed, isTrue);
    });

    testWidgets('never goes beyond the most it can be', (tester) async {
      final controller = await pump(tester, max: 3000);
      await tester.enterText(find.byType(TextField), '31');
      expect(controller.text, '30');
      expect(controller.cents, 3000);
    });
  });

  testWidgets('palette row: three dots, the name and a radio', (tester) async {
    final semantics = tester.ensureSemantics();
    AppPalette? chosen = AppPalette.teal;
    await pumpInTheme(
      tester,
      _tealDark,
      StatefulBuilder(
        builder: (context, setState) => RadioGroup<AppPalette>(
          groupValue: chosen,
          onChanged: (palette) => setState(() => chosen = palette),
          child: Column(
            children: [
              for (final palette in AppPalette.values)
                PaletteRadioTile(palette: palette),
            ],
          ),
        ),
      ),
    );

    for (final palette in AppPalette.values) {
      expect(find.text(palette.label), findsOneWidget);
      expect(
        tester.getSize(find.byType(PaletteRadioTile).at(palette.index)),
        _isTouchTarget,
      );
    }
    await tester.tap(find.text(AppPalette.dollari.label));
    await tester.pumpAndSettle();
    expect(chosen, AppPalette.dollari);
    semantics.dispose();
  });

  group('list rows paint their title in onSurface', () {
    // The style a Text paints with: its own, merged with the inherited one.
    Color? paintedColor(WidgetTester tester, String text) => tester
        .widget<RichText>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        )
        .text
        .style
        ?.color;

    for (final combination in combinations) {
      testWidgets(describeCombination(combination), (tester) async {
        await pumpInTheme(
          tester,
          combination,
          RadioGroup<AppPalette>(
            groupValue: AppPalette.teal,
            onChanged: (_) {},
            child: Column(
              children: [
                const PaletteRadioTile(palette: AppPalette.dollari),
                SwitchListTile(
                  title: const Text('Notifiche'),
                  value: true,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        );

        final onSurface = tokensOf(combination.$1, combination.$2).onSurface;
        expect(paintedColor(tester, AppPalette.dollari.label), onSurface);
        expect(paintedColor(tester, 'Notifiche'), onSurface);
      });
    }
  });
}
