import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// "‹ Finanze", at the top of the Finance tabs: back to the hub.
class FinanceBackButton extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => context.go(screenByCode('B1').location!),
    icon: const Icon(Symbols.chevron_left_rounded),
    label: const Text('Finanze'),
  );
}

/// Text of the chip of Movimenti when its data are not fresh: "Offline"
/// (`docs/spec/movimenti.md`, D1.11), or "Non aggiornato" after an error of
/// the server, as in the hub; null otherwise.
String? financeStatusText(FinanceFreshness freshness) => switch (freshness) {
  FinanceFreshness.offline => 'Offline',
  FinanceFreshness.notUpdated => 'Non aggiornato',
  _ => null,
};

/// The chip of [financeStatusText], at the end of the top bar.
class FinanceStatusChip extends StatelessWidget {
  const new(this.text, {this.padding = AppSpacing.md, super.key});

  final String text;

  /// Space on its right.
  final double padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(right: padding),
    child: Chip(
      label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}
