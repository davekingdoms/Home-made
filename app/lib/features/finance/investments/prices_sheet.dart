import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/amount_field.dart';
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
/// grey with the last price until it is written; only the ones written are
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

  /// What is typed, by investment.
  late final Map<String, TextEditingController> _typed = {
    for (final investment in widget.investments)
      investment.id: TextEditingController(),
  };
  bool _saving = false;
  String? _error;

  Map<String, MicroNumber> get _prices => {
    for (final MapEntry(:key, :value) in _typed.entries)
      key: ?MicroNumber.tryParse(value.text),
  };

  @override
  void dispose() {
    for (final controller in _typed.values) {
      controller.dispose();
    }
    super.dispose();
  }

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
            controller: _typed[investment.id]!,
            decimals: _decimals,
            // With one price the keyboard opens at once.
            autofocus: widget.investments.length == 1,
            enabled: !_saving,
            onChanged: () => setState(() => _error = null),
          ),
        if (widget.investments.length > 1)
          Text(
            untouchedPriceNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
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

/// A price to type: the name with the last price on the left, the field on
/// the right, in grey with the last price until something is typed; the one
/// that is written has the border.
class _PriceField extends StatefulWidget {
  const new({
    required this.investment,
    required this.current,
    required this.controller,
    required this.decimals,
    required this.autofocus,
    required this.enabled,
    required this.onChanged,
  });

  final Investment investment;
  final InvestmentPrice? current;
  final TextEditingController controller;
  final int decimals;
  final bool autofocus;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  State<_PriceField> createState() => _PriceFieldState();
}

class _PriceFieldState extends State<_PriceField> {
  final _node = FocusNode();

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final investment = widget.investment;
    final current = widget.current;
    final price = current?.price ?? investment.price;
    final date = current?.date ?? investment.priceDate;
    final last = price == null || date == null
        ? missingPriceText
        : '${current == null ? 'Ultimo' : 'Salvato'} ${price.asPrice} '
              '${ofDay(date)}';
    final hint = price?.format(MicroNumber.priceDecimals) ?? noBalance;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final style = theme.textTheme.titleLarge?.amount;
    final grey = style?.copyWith(color: variant);
    final value = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: IntrinsicWidth(
            child: Semantics(
              label: investment.name,
              child: TextField(
                controller: widget.controller,
                focusNode: _node,
                autofocus: widget.autofocus,
                enabled: widget.enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: <TextInputFormatter>[
                  DecimalInput(widget.decimals, whole: 7),
                ],
                textAlign: TextAlign.end,
                style: style?.copyWith(color: scheme.onSurface),
                decoration: bareInput(hintText: hint, hintStyle: grey),
                onChanged: (_) => widget.onChanged(),
              ),
            ),
          ),
        ),
        ExcludeSemantics(
          child: Text(
            ' €',
            style: widget.controller.text.isEmpty
                ? grey
                : style?.copyWith(color: scheme.onSurface),
          ),
        ),
      ],
    );
    return ListenableBuilder(
      listenable: _node,
      builder: (context, child) => Material(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner),
          side: _node.hasFocus
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
      child: InkWell(
        excludeFromSemantics: true,
        canRequestFocus: false,
        onTap: widget.enabled ? () => openKeyboard(_node) : null,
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
    );
  }
}
