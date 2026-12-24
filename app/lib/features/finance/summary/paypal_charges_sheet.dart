import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/transfer_suggestion.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

const chargesTitle = 'Trasforma in giroconti';
const chargesText =
    'Questi addebiti sono classificati come spese, ma ora arrivano anche i '
    'pagamenti PayPal che finanziano. Trasformandoli in giroconti, '
    'categoria, quote e tag passano al pagamento PayPal, così non contano '
    'due volte.';
const chargesEmpty = 'Nessun addebito da trasformare.';
const chargeWithoutPayment = 'Pagamento PayPal non trovato';

/// "Trasforma 3 addebiti".
String convertLabel(int count) =>
    count == 1 ? 'Trasforma 1 addebito' : 'Trasforma $count addebiti';

/// The confirmation; [alone] are the chosen charges without a payment.
String convertConfirmText(int alone) {
  const text =
      'Categoria, quote e tag passano ai pagamenti ancora da classificare. '
      'Ogni giroconto si annulla dal suo dettaglio.';
  return switch (alone) {
    0 => text,
    1 =>
      '$text\n\nPer 1 addebito non c’è il pagamento PayPal: la sua spesa '
          'esce dal bilancio.',
    _ =>
      '$text\n\nPer $alone addebiti non c’è il pagamento PayPal: la loro '
          'spesa esce dal bilancio.',
  };
}

/// The snackbar after the conversion; null without an answer.
String conversionText(PaypalConversion? result) => switch (result) {
  null => 'Serve la connessione',
  PaypalConversion(converted: 0, :final error) =>
    transferRefusalTexts[error] ?? suggestionFailed,
  PaypalConversion(:final converted, :final failed) => [
    if (converted == 1)
      '1 addebito trasformato in giroconto'
    else
      '$converted addebiti trasformati in giroconti',
    if (failed > 0) '$failed non ${failed == 1 ? 'riuscito' : 'riusciti'}',
  ].join(' · '),
};

/// "Trasforma in giroconti" (C1.2, `docs/spec/riepilogo-saldi.md`): the
/// charges to PayPal classified as expenses, to turn into transfers.
Future<void> showPaypalChargesSheet(BuildContext context) =>
    showDetailSheet<void>(
      context,
      (context) => const PaypalChargesSheet(),
      fullHeight: true,
    );

/// The list with the choice; the charges with a payment found start ticked.
class PaypalChargesSheet extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PaypalChargesSheet> createState() => _PaypalChargesSheetState();
}

class _PaypalChargesSheetState extends ConsumerState<PaypalChargesSheet> {
  /// The choices that differ from the ones the sheet starts with, by line.
  final _changed = <String>{};
  bool _saving = false;

  bool _chosen(TransferSuggestion charge) =>
      charge.hasPayment != _changed.contains(charge.lineId);

  Future<void> _convert(List<TransferSuggestion> chosen) async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(chargesTitle),
            content: Text(
              convertConfirmText(
                chosen.where((charge) => !charge.hasPayment).length,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(convertLabel(chosen.length)),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    String text;
    var close = false;
    try {
      final result = await ref
          .read(financeControllerProvider.notifier)
          .convertPaypalCharges([
            for (final charge in chosen) charge.toCharge(),
          ]);
      text = conversionText(result);
      close = result != null;
    } on Object {
      text = suggestionFailed;
    }
    if (!mounted) return;
    ref.invalidate(transferSuggestionsProvider);
    setState(() => _saving = false);
    if (close) Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _openCharge(TransferSuggestion charge) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(detailPath(charge.transactionId));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final charges =
        ref.watch(transferSuggestionsProvider).value ??
        const <TransferSuggestion>[];
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final chosen = [
      for (final charge in charges)
        if (_chosen(charge)) charge,
    ];
    final today = ref.read(wallClockProvider)();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              const SheetTitle(chargesTitle, subtitle: chargesText),
              const SizedBox(height: AppSpacing.md),
              if (charges.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                  child: Text(chargesEmpty),
                )
              else
                EntryGroup(
                  children: [
                    for (final charge in charges)
                      _ChargeRow(
                        charge: charge,
                        today: today,
                        chosen: _chosen(charge),
                        onChanged: _saving
                            ? null
                            : () => setState(() {
                                if (!_changed.remove(charge.lineId)) {
                                  _changed.add(charge.lineId);
                                }
                              }),
                        onOpen: () => _openCharge(charge),
                      ),
                  ],
                ),
              if (charges.any((charge) => charge.hasPayment))
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  child: Text(
                    'Se un addebito con il pagamento è davvero una spesa, '
                    'aprilo e tocca “$suggestionDismiss”: non torna più qui.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: chosen.isEmpty || _saving || !reachable
                ? null
                : () => unawaited(_convert(chosen)),
            child: Text(
              !reachable
                  ? 'Serve la connessione'
                  : chosen.isEmpty
                  ? 'Trasforma'
                  : convertLabel(chosen.length),
            ),
          ),
        ),
      ],
    );
  }
}

/// A charge: the merchant of its payment, or "PayPal", the dates, the
/// amount and the button that opens E1.
class _ChargeRow extends StatelessWidget {
  const new({
    required this.charge,
    required this.today,
    required this.chosen,
    required this.onChanged,
    required this.onOpen,
  });

  final TransferSuggestion charge;
  final DateTime today;
  final bool chosen;
  final VoidCallback? onChanged;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final date = formatItalianDayInYear(charge.chargeDate, today);
    final paid = charge.fundedDate;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: Row(
        children: [
          Expanded(
            child: CheckboxListTile(
              value: chosen,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.only(left: AppSpacing.xs),
              title: Text(charge.fundedCounterparty ?? 'PayPal'),
              subtitle: Text(
                [
                  'Addebito $date',
                  if (paid == null)
                    chargeWithoutPayment
                  else
                    'pagamento ${formatItalianDayInYear(paid, today)}',
                ].join(' · '),
              ),
              secondary: Text(
                Money(
                  charge.chargeAmountCents,
                  currency: charge.currency,
                ).format(),
                style: theme.textTheme.bodyLarge?.amount,
              ),
              onChanged: onChanged == null ? null : (_) => onChanged!(),
            ),
          ),
          IconButton(
            tooltip: 'Apri il movimento',
            onPressed: onOpen,
            icon: const Icon(Symbols.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}
