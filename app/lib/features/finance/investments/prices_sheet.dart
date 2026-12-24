import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

const pricesOfLabel = 'Prezzi del';
const untouchedPriceNote = 'Un prezzo lasciato in grigio non cambia.';
const missingPriceText = 'Nessun prezzo';

/// "Salva 1 prezzo", "Salva 2 prezzi".
String savePricesLabel(int count) => switch (count) {
  0 => 'Salva',
  1 => 'Salva 1 prezzo',
  _ => 'Salva $count prezzi',
};

/// "Aggiorna i prezzi": a day and a field for each of [investments], in
/// grey with the last price until it is touched; only the ones touched are
/// saved. From H7 it has one investment, and [date] for the price of 31
/// December. It pops true when saved.
class PricesSheet extends ConsumerStatefulWidget {
  const new({required this.investments, this.date, this.current, super.key});

  final List<Investment> investments;

  /// The day at first; null for today.
  final DateTime? date;

  /// The saved price to write again, from the history; null for the last one.
  final InvestmentPrice? current;

  @override
  ConsumerState<PricesSheet> createState() => _PricesSheetState();
}

class _PricesSheetState extends ConsumerState<PricesSheet> {
  /// Decimals of a price, as the database keeps them.
  static const _decimals = 6;

  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late DateTime _date = widget.current?.date ?? widget.date ?? _today;
  late String _selected = widget.investments.first.id;

  /// What was typed, by investment.
  final _typed = <String, String>{};
  bool _saving = false;
  String? _error;

  Map<String, MicroNumber> get _prices => {
    for (final MapEntry(:key, :value) in _typed.entries)
      key: ?MicroNumber.tryParse(value),
  };

  void _type(String Function(String text) change) => setState(() {
    final text = change(_typed[_selected] ?? '');
    if (text.isEmpty) {
      _typed.remove(_selected);
    } else {
      _typed[_selected] = text;
    }
    _error = null;
  });

  void _digit(int digit) => _type((text) {
    final parts = text.split(',');
    if (parts.length == 2 && parts[1].length == _decimals) return text;
    if (parts.length == 1 && parts[0].length >= 7) return text;
    return text == '0' ? '$digit' : '$text$digit';
  });

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await ref
        .read(investmentsControllerProvider.notifier)
        .save(
          (repository) => repository.savePrices([
            for (final MapEntry(:key, :value) in _prices.entries)
              (investmentId: key, date: _date, price: value),
          ]),
        );
    if (!mounted) return;
    if (outcome.saved) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = investmentRefusal(outcome);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final typed = _typed[_selected] ?? '';
    final count = _prices.length;
    return InvestmentSheet(
      children: [
        const SheetTitle(updatePricesLabel),
        DayField(
          label: pricesOfLabel,
          date: _date,
          today: _today,
          onChanged: _saving ? null : (date) => setState(() => _date = date),
        ),
        for (final investment in widget.investments)
          _PriceField(
            investment: investment,
            current: widget.current,
            typed: _typed[investment.id],
            selected: investment.id == _selected,
            onTap: () => setState(() => _selected = investment.id),
          ),
        if (widget.investments.length > 1)
          Text(
            untouchedPriceNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: NumericKeypad(
              onDigit: _digit,
              onDecimalSeparator: typed.contains(',')
                  ? null
                  : () => _type((text) => text.isEmpty ? '0,' : '$text,'),
              onBackspace: typed.isEmpty
                  ? null
                  : () => _type((text) => text.substring(0, text.length - 1)),
            ),
          ),
        ),
        if (_error case final error?) SheetError(error),
        FilledButton(
          onPressed: count == 0 || _saving ? null : () => unawaited(_save()),
          child: Text(savePricesLabel(count)),
        ),
      ],
    );
  }
}

/// A price to type: the name with the last price on the left, what is
/// typed on the right; the one the keypad writes in has the border.
class _PriceField extends StatelessWidget {
  const new({
    required this.investment,
    required this.current,
    required this.typed,
    required this.selected,
    required this.onTap,
  });

  final Investment investment;
  final InvestmentPrice? current;
  final String? typed;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final price = current?.price ?? investment.price;
    final date = current?.date ?? investment.priceDate;
    final last = price == null || date == null
        ? missingPriceText
        : '${current == null ? 'Ultimo' : 'Salvato'} ${price.asPrice} '
              '${ofDay(date)}';
    final shown =
        typed ?? price?.format(MicroNumber.priceDecimals) ?? noBalance;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final value = Text(
      '$shown €',
      style: theme.textTheme.titleLarge?.amount.copyWith(
        color: typed == null ? variant : scheme.onSurface,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner),
          side: selected
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(investment.name, style: theme.textTheme.bodyLarge),
                      Text(
                        last,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: variant,
                        ),
                      ),
                      if (large) value,
                    ],
                  ),
                ),
                if (!large) value,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
