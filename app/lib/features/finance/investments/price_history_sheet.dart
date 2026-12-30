import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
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
const openPriceHistoryLabel = 'Vedi';
const samePriceText = 'invariato';
const morePricesLabel = 'Mostra altri prezzi';
const noPriceChangesText =
    'Non riesco a leggere variazioni e correzioni: qui ci sono solo i prezzi '
    'in uso.';

/// "a mano" or "automatico": where a price comes from.
String _origin({required bool byHand}) => byHand ? 'a mano' : 'automatico';

/// "Corretto il 12 feb 2031: era 8,3000 €, a mano".
String priceChangeText(PriceChange change) {
  final day =
      '${switch (change.at.day) {
        8 || 11 => "l'",
        _ => 'il ',
      }}${dayMonthYear(change.at)}';
  final before = change.before;
  final after = change.after;
  if (before == null) return 'Reinserito $day: ${after?.asPrice}';
  final origin = _origin(byHand: change.beforeByHand);
  if (before == after) return 'Confermato a mano $day: era $origin';
  final verb = after == null ? 'Eliminato' : 'Corretto';
  return '$verb $day: era ${before.asPrice}, $origin';
}

/// "Storico dei prezzi" of H7: every price of an investment, the most
/// recent first, with the difference from the one before and what was
/// corrected or deleted. A tap writes it again, the bin deletes it at once,
/// with "Annulla". Without network, only the prices the device has.
class PriceHistorySheet extends ConsumerStatefulWidget {
  const new({required this.investmentId, super.key});

  final String investmentId;

  @override
  ConsumerState<PriceHistorySheet> createState() => _PriceHistorySheetState();
}

class _PriceHistorySheetState extends ConsumerState<PriceHistorySheet> {
  /// Days shown at first, and added by [morePricesLabel].
  static const _page = 50;

  int _shown = _page;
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
    final history = ref.watch(priceHistoryProvider(widget.investmentId));
    final days =
        (history.hasError ? null : history.value) ??
        [
          for (final price
              in data?.pricesOf(widget.investmentId) ??
                  const <InvestmentPrice>[])
            PriceDay.of(price),
        ];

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
        if (history.hasError) const InvestmentNote(noPriceChangesText),
        if (days.isEmpty)
          Text(noPricesText, style: theme.textTheme.bodyMedium)
        else
          EntryGroup(
            children: [
              for (final day in days.take(_shown))
                _DayTile(
                  day,
                  onTap: enabled ? edit : null,
                  onDelete: enabled
                      ? (price) => unawaited(_write(price, delete: true))
                      : null,
                  investmentId: widget.investmentId,
                ),
            ],
          ),
        if (days.length > _shown)
          TextButton(
            onPressed: () => setState(() => _shown += _page),
            child: const Text(morePricesLabel),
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

/// A day of the history: its price, or the deleted one crossed out, and
/// under it what it was before.
class _DayTile extends StatelessWidget {
  const new(
    this.day, {
    required this.investmentId,
    required this.onTap,
    required this.onDelete,
  });

  final PriceDay day;
  final String investmentId;
  final ValueChanged<InvestmentPrice>? onTap;
  final ValueChanged<InvestmentPrice>? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.amount.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final current = switch (day.price) {
      final price? => InvestmentPrice(
        investmentId: investmentId,
        date: day.date,
        price: price,
        byHand: day.byHand,
      ),
      null => null,
    };
    final shown = day.price ?? day.changes.lastOrNull?.before;
    final state = current == null ? 'eliminato' : _origin(byHand: day.byHand);
    // The first one is the price as it was written: only what came after.
    final later = day.changes.skip(
      day.changes.firstOrNull?.before == null ? 1 : 0,
    );
    final change = day.change;

    VoidCallback? on(ValueChanged<InvestmentPrice>? action) =>
        action == null || current == null ? null : () => action(current);

    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: ListTile(
        onTap: on(onTap),
        title: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            if (shown != null)
              Text(
                shown.asPrice,
                style: theme.textTheme.bodyLarge?.listAmount.copyWith(
                  decoration: current == null
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            if (change != null)
              Text(
                change.micros == 0
                    ? samePriceText
                    : [
                        change.asPriceChange,
                        if (day.changeBp case final bp?)
                          '(${formatBasisPoints(bp, sign: true)})',
                      ].join(' '),
                style: small,
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${dayMonthYear(day.date)} · $state', style: small),
            for (final change in later.toList().reversed)
              Text(priceChangeText(change), style: small),
          ],
        ),
        trailing: current == null
            ? null
            : IconButton(
                tooltip: deletePriceTooltip,
                icon: const Icon(Symbols.delete_rounded),
                onPressed: on(onDelete),
              ),
      ),
    );
  }
}
