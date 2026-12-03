import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/hub_house.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Hub settings (I10, `docs/spec/hub.md`): how the rooms of the house are
/// labelled.
class HubSettingsScreen extends ConsumerWidget {
  const new({super.key});

  static const String note =
      'Le sezioni da mostrare in basso si sceglieranno qui quando ce ne sarà '
      'più di una. Ogni stanza si accende quando arriva la sua sezione.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(hubLabelsProvider);
    return SettingsPage(
      title: screenByCode('I10').title,
      children: [
        _Preview(labels: labels),
        const SettingsGroupTitle('Etichette nella casa'),
        SettingsSegments(
          values: HubHouseLabels.values,
          labelOf: (value) => switch (value) {
            HubHouseLabels.icons => 'Icone',
            HubHouseLabels.text => 'Testo',
          },
          selected: labels,
          onSelected: ref.read(hubLabelsProvider.notifier).choose,
        ),
        const SettingsNote(note),
      ],
    );
  }
}

/// The hub in small: the house, a bar for the notice, the sections.
class _Preview extends StatelessWidget {
  const new({required this.labels});

  final HubHouseLabels labels;

  static const double _height = 230;
  static const double _gap = 6;
  static const double _barHeight = 20;
  static const double _tilesHeight = 66;
  static const double _cardRadius = 14;
  static const Size _houseSize = Size(358, 300);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget block(Color color, ShapeBorder shape, {Widget? child}) =>
        DecoratedBox(
          decoration: ShapeDecoration(color: color, shape: shape),
          child: child ?? const SizedBox.expand(),
        );
    return SettingsPreview(
      height: _height,
      padding: AppSpacing.sm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          // Drawn at its size and reduced: under 180 dp it would not draw.
          Expanded(
            child: FittedBox(
              child: SizedBox.fromSize(
                size: _houseSize,
                child: HubHouse(unclassified: 8, labels: labels),
              ),
            ),
          ),
          SizedBox(
            height: _barHeight,
            child: block(scheme.surfaceContainerHigh, const StadiumBorder()),
          ),
          SizedBox(
            height: _tilesHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                Expanded(
                  flex: 2,
                  child: block(
                    scheme.primaryContainer,
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(_cardRadius),
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 10),
                        child: Text(
                          'Finanze',
                          style: withWeight(
                            theme.textTheme.labelMedium!,
                            FontWeight.w600,
                          ).copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    spacing: _gap,
                    children: [
                      // The cookie and the pill.
                      Expanded(
                        child: block(
                          scheme.tertiary,
                          const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(
                              Radius.circular(AppRadii.textField),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: block(
                          scheme.surfaceContainerHigh,
                          const StadiumBorder(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
