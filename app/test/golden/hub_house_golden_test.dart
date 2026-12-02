@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/design_harness.dart';

/// Cards, in dp: on a phone, on an expanded window, and a low one.
const _phone = Size(358, 406);
const _expanded = Size(664, 752);
const _small = Size(358, 200);

void _noop() {}

/// The house of the hub (`docs/spec/hub.md`), as tall and as wide as its
/// card, one pixel per dp.
///
/// The reference pictures are drawn on Linux, by the CI: to regenerate them,
/// add the `update-goldens` label to the pull request or run the "Update
/// goldens" workflow on the branch (see CLAUDE.md, section CI).
void main() {
  setUpAll(loadAppFonts);

  void golden(
    String name, {
    Size card = _phone,
    AppPalette palette = AppPalette.teal,
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    int unclassified = 8,
    HubHouseLabels labels = HubHouseLabels.icons,
    bool largeLabel = false,
  }) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.binding.setSurfaceSize(card);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(palette, brightness),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: app!,
          ),
          home: RepaintBoundary(
            key: goldenKey,
            child: Scaffold(
              body: HubHouse(
                unclassified: unclassified,
                labels: labels,
                largeLabel: largeLabel,
                onOpenFinance: _noop,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(
        find.byKey(goldenKey),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }

  golden('hub_house_icons_teal');
  golden('hub_house_text_teal', labels: HubHouseLabels.text);
  golden('hub_house_icons_99plus_teal', unclassified: 120);
  golden('hub_house_icons_dollari', palette: AppPalette.dollari);
  golden('hub_house_icons_mauriziani', palette: AppPalette.mauriziani);
  golden('hub_house_icons_teal_light', brightness: Brightness.light);
  golden('hub_house_expanded_teal', card: _expanded, largeLabel: true);
  golden('hub_house_small_teal', card: _small);
  golden('hub_house_text_200_teal', labels: HubHouseLabels.text, textScale: 2);
}
