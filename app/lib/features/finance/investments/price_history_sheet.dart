import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/prices_sheet.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

const priceHistoryTitle = 'Storico dei prezzi';
const noPricesText = 'Nessun prezzo salvato.';
const deletePriceTooltip = 'Elimina il prezzo';
const newPriceLabel = 'Aggiungi un prezzo';
const deletedPriceSnack = 'Prezzo eliminato';

/// "Storico dei prezzi" of H7: every price of an investment, the most
/// recent first. A tap writes it again, the bin deletes it at once, with
/// "Annulla".
class PriceHistorySheet extends ConsumerStatefulWidget {
  const new({required this.investmentId, super.key});

  final String investmentId;

  @override
  ConsumerState<PriceHistorySheet> createState() => _PriceHistorySheetState();
}

class _PriceHistorySheetState extends ConsumerState<PriceHistorySheet> {
  bool _saving = false;
  String? _error;

  /// The price deleted last, for "Annulla".
  InvestmentPrice? _deleted;

  Future<void> _write(InvestmentPrice price, {required bool delete}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await ref
        .read(investmentsControllerProvider.notifier)
        .save(
          (repository) => repository.savePrices([
            (
              investmentId: price.investmentId,
              date: price.date,
              price: delete ? null : price.price,
            ),
          ]),
        );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (outcome.saved) {
        _deleted = delete ? price : null;
      } else {
        _error = investmentRefusal(outcome);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(investmentsControllerProvider);
    final data = state.data;
    final enabled = !_saving && !state.offline;
    final investment = data?.investment(widget.investmentId);
    final prices = data?.pricesOf(widget.investmentId) ?? const [];
    final variant = theme.colorScheme.onSurfaceVariant;

    void edit([InvestmentPrice? price]) {
      if (investment == null) return;
      unawaited(
        showDetailSheet<bool>(
          context,
          (_) => PricesSheet(investments: [investment], current: price),
        ),
      );
    }

    return InvestmentSheet(
      children: [
        SheetTitle(priceHistoryTitle, subtitle: investment?.name),
        if (prices.isEmpty)
          Text(noPricesText, style: theme.textTheme.bodyMedium)
        else
          EntryGroup(
            children: [
              for (final price in prices)
                Material(
                  color: theme.colorScheme.surfaceContainerHigh,
                  child: ListTile(
                    onTap: enabled ? () => edit(price) : null,
                    title: Text(
                      price.price.asPrice,
                      style: theme.textTheme.bodyLarge?.listAmount,
                    ),
                    subtitle: Text(
                      '${dayMonthYear(price.date)} · '
                      '${price.byHand ? 'a mano' : 'automatico'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: variant,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: deletePriceTooltip,
                      icon: const Icon(Symbols.delete_rounded),
                      onPressed: enabled
                          ? () => unawaited(_write(price, delete: true))
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        if (_deleted case final deleted?)
          Row(
            children: [
              const Expanded(child: Text(deletedPriceSnack)),
              TextButton(
                onPressed: enabled
                    ? () => unawaited(_write(deleted, delete: false))
                    : null,
                child: const Text('Annulla'),
              ),
            ],
          ),
        if (_error case final error?) SheetError(error),
        TextButton(
          onPressed: enabled ? edit : null,
          child: const Text(newPriceLabel),
        ),
        const SizedBox(height: AppSpacing.xxs),
      ],
    );
  }
}
