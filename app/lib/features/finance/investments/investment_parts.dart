import 'dart:async';

import 'package:flutter/services.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts shared by the screens of the investments
/// (`docs/spec/investimenti.md`).
const investmentsTitle = 'Investimenti';
const updatePricesLabel = 'Aggiorna i prezzi';
const addInvestmentLabel = 'Aggiungi';
const investmentNeedsConnection = 'Serve la connessione';
const investmentNotSaved = 'Non salvato: riprova';
const investmentConflict =
    'È cambiato nel frattempo su un altro dispositivo: chiudi e riprova.';

const noDayText = 'Nessuno';
const clearDayTooltip = 'Togli la data';

/// A price older than this is marked (H1).
const stalePriceDays = 30;

/// Path of the investments under H1.
const investmentsPath = '/finance/accounts/investments';

/// Path of H8.
const newInvestmentPath = '$investmentsPath/new';

/// Path of H7 of [id].
String investmentPath(String id) => '$investmentsPath/$id';

/// "dell'11 feb", "del 12 feb".
String ofDay(DateTime date) =>
    "${const {8, 11}.contains(date.day) ? "dell'" : 'del '}${dayMonth(date)}";

/// "+70,00 €".
String signedAmount(int cents) => Money(cents).format(sign: MoneySign.always);

/// "+70,00 € (+1,98%)"; only the amount without a percentage.
String gainText(int cents, int? basisPoints) => [
  signedAmount(cents),
  if (basisPoints != null) '(${formatBasisPoints(basisPoints, sign: true)})',
].join(' ');

/// Whether the price of [date] is old on [today].
bool isStalePrice(DateTime date, DateTime today) {
  // In UTC every day has 24 hours, also when the clocks change.
  DateTime day(DateTime date) => DateTime.utc(date.year, date.month, date.day);
  return day(today).difference(day(date)).inDays > stalePriceDays;
}

/// What to say of an [outcome] that did not save.
String investmentRefusal(SaveOutcome outcome) => switch (outcome) {
  (saved: _, key: _, failure: SaveFailure.connection) =>
    investmentNeedsConnection,
  (saved: _, key: _, failure: SaveFailure.conflict) => investmentConflict,
  (saved: _, key: 'isin_not_valid', failure: _) =>
    "L'ISIN non è giusto: controlla lettere e numeri.",
  (saved: _, key: 'isin_taken', failure: _) => 'Hai già questo investimento.',
  (saved: _, key: 'not_enough_quantity', failure: _) =>
    'Le vendite superano le quote che avevi in quel giorno.',
  (saved: _, key: 'operation_before_opening', failure: _) =>
    'La data è prima della posizione iniziale.',
  (saved: _, key: 'operation_in_future' || 'price_in_future', failure: _) =>
    'La data è nel futuro.',
  (saved: _, key: 'operation_linked', failure: _) =>
    'Scollega prima il movimento.',
  (saved: _, key: 'line_not_linkable', failure: _) =>
    'Questo movimento non si può più collegare.',
  (saved: _, key: 'category_required', failure: _) =>
    'Classifica prima il movimento: la categoria Rendimenti non c’è più.',
  (saved: _, key: 'payment_not_open', failure: _) =>
    'Questo versamento è già fatto o saltato.',
  (saved: _, key: 'account_not_allowed', failure: _) =>
    'Questo conto non si può usare.',
  (saved: _, key: 'plan_exists', failure: _) =>
    'Questo investimento ha già un PAC.',
  (saved: _, key: 'investment_archived', failure: _) =>
    "Ripristina prima l'investimento.",
  (saved: _, key: 'plan_start_not_valid', failure: _) =>
    'Ci sono già versamenti fatti o saltati: scegli una data dopo.',
  (saved: _, key: 'price_unavailable', failure: _) =>
    'Il sito della società non risponde: riprova più tardi.',
  (saved: _, key: 'fund_not_found', failure: _) =>
    "Non trovo questo ISIN sul sito della società: controlla l'ISIN e il "
        'nome del fondo.',
  (saved: _, key: 'auto_price_not_allowed', failure: _) =>
    'Il prezzo automatico non è disponibile per il tuo account.',
  _ => investmentNotSaved,
};

/// An arrow and a gain, "↑ +100,00 €": the direction never by colour only.
class GainLabel extends StatelessWidget {
  const new(this.cents, {super.key});

  final int cents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xxs,
      children: [
        if (cents != 0)
          Icon(
            cents > 0
                ? Symbols.arrow_upward_rounded
                : Symbols.arrow_downward_rounded,
            size: 14,
            color: color,
          ),
        Text(
          signedAmount(cents),
          style: theme.textTheme.bodySmall?.amount.copyWith(color: color),
        ),
      ],
    );
  }
}

/// A note with the info icon, in a box as in the sheets of the board.
class InvestmentNote extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Icon(
              Symbols.info_rounded,
              size: AppSizes.iconSmall,
              color: variant,
            ),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(color: variant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A field for shares, a price or an amount, with the numeric keyboard of
/// the system.
class NumberField extends StatelessWidget {
  const new({
    required this.controller,
    required this.label,
    required this.decimals,
    this.euros = false,
    this.suffix,
    this.onChanged,
    this.enabled = true,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final int decimals;

  /// Whether the unit is the euro.
  final bool euros;

  /// A word on the right in place of the unit: "calcolate".
  final String? suffix;
  final ValueChanged<String>? onChanged;

  /// Off for the amount of a linked operation.
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: <TextInputFormatter>[DecimalInput(decimals)],
    style: Theme.of(context).textTheme.bodyLarge?.amount,
    decoration: InputDecoration(
      labelText: label,
      suffixText: suffix ?? (euros ? '€' : null),
    ),
    onChanged: onChanged,
  );
}

/// A field with a day, that opens the calendar. With [onCleared] the day
/// can be missing.
class DayField extends StatelessWidget {
  const new({
    required this.label,
    required this.date,
    required this.today,
    required this.onChanged,
    this.first,
    this.last,
    this.onCleared,
    super.key,
  });

  final String label;
  final DateTime? date;
  final DateTime today;

  /// The first and the last day to choose; [today] is the last without one.
  final DateTime? first;
  final DateTime? last;

  /// Null while saving.
  final ValueChanged<DateTime>? onChanged;
  final VoidCallback? onCleared;

  Future<void> _pick(BuildContext context) async {
    final firstDate = first ?? DateTime(1990);
    final lastDate = last ?? today;
    var initial = date ?? today;
    if (initial.isAfter(lastDate)) initial = lastDate;
    if (initial.isBefore(firstDate)) initial = firstDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null) {
      onChanged?.call(DateTime(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onChanged == null ? null : () => unawaited(_pick(context)),
      borderRadius: BorderRadius.circular(AppRadii.textField),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: onCleared == null || date == null
              ? const Icon(Symbols.calendar_today_rounded)
              : IconButton(
                  tooltip: clearDayTooltip,
                  onPressed: onCleared,
                  icon: const Icon(Symbols.close_rounded),
                ),
        ),
        child: Text(switch (date) {
          final date? => dayMonthYear(date),
          null => noDayText,
        }, style: Theme.of(context).textTheme.bodyLarge?.amount),
      ),
    ),
  );
}

/// Two fields side by side, one above the other with large text.
class FieldPair extends StatelessWidget {
  const new(this.first, this.second, {super.key});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [first, second],
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        );
}

/// A label and its value on one line: "Quote dopo", "261,667".
class ValueLine extends StatelessWidget {
  const new(this.label, this.value, {this.strong = false, super.key});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = strong
        ? theme.textTheme.titleSmall
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Row(
        spacing: AppSpacing.md,
        children: [
          Expanded(child: Text(label, style: style)),
          Text(
            value,
            style: style?.amount.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// The padding and the column of every sheet of the investments, above the
/// keyboard.
class InvestmentSheet extends StatelessWidget {
  const new({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: children,
      ),
    ),
  );
}

/// The icon of a row in a circle of 40.
class RoundIcon extends StatelessWidget {
  const new(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(
        dimension: AppSizes.listAvatar,
        child: Icon(
          icon,
          size: AppSizes.iconSmall,
          color: scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}
