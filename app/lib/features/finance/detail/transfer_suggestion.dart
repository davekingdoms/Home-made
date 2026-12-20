import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'transfer_suggestion.g.dart';

/// A charge to PayPal classified by hand that looks like a transfer
/// (`docs/spec/sincronizzazione.md`, 7.5): the line to turn into a
/// transfer, the PayPal account and the payment it funds.
@immutable
class TransferSuggestion {
  const new({
    required this.transactionId,
    required this.lineId,
    required this.paypalAccountId,
    required this.fundedTransactionId,
    required this.fundedDate,
    required this.fundedAmountCents,
    required this.currency,
    this.fundedCounterparty,
  });

  /// From an item of `paypal_transfer_suggestions`.
  factory fromJson(Map<String, Object?> json) => TransferSuggestion(
    transactionId: json['transaction_id']! as String,
    lineId: json['line_id']! as String,
    paypalAccountId: json['paypal_account_id']! as String,
    fundedTransactionId: json['funded_transaction_id']! as String,
    fundedCounterparty: json['funded_counterparty'] as String?,
    fundedDate: DateTime.parse(json['funded_date']! as String),
    fundedAmountCents: json['funded_amount_cents']! as int,
    currency: json['currency']! as String,
  );

  final String transactionId;
  final String lineId;
  final String paypalAccountId;
  final String fundedTransactionId;
  final String? fundedCounterparty;
  final DateTime fundedDate;

  /// Signed: an outflow.
  final int fundedAmountCents;
  final String currency;
}

/// The suggestions and the dismissal on Supabase.
abstract interface class TransferSuggestionRepository {
  /// `paypal_transfer_suggestions(today)`, newest charge first.
  Future<List<TransferSuggestion>> read(DateTime today);

  /// `dismiss_transfer_suggestion`: false when the movement is not found.
  Future<bool> dismiss(String transactionId);
}

/// Without Supabase (tests, previews): no suggestion.
class NoTransferSuggestions implements TransferSuggestionRepository {
  const new();

  @override
  Future<List<TransferSuggestion>> read(DateTime today) async => const [];

  @override
  Future<bool> dismiss(String transactionId) async => true;
}

/// [TransferSuggestionRepository] on the functions of
/// `docs/spec/sincronizzazione.md`, 7.5. Nothing is retried.
class SupabaseTransferSuggestionRepository
    implements TransferSuggestionRepository {
  const new(this._client);

  final SupabaseClient _client;

  @override
  Future<List<TransferSuggestion>> read(DateTime today) async {
    final rows = await _client
        .rpc<Object?>(
          'paypal_transfer_suggestions',
          params: {'today': isoDate(dateOnly(today))},
        )
        .retry(enabled: false);
    return [
      for (final row in (rows! as List<Object?>).cast<Map<String, Object?>>())
        TransferSuggestion.fromJson(row),
    ];
  }

  @override
  Future<bool> dismiss(String transactionId) async {
    final row = await _client
        .rpc<Object?>(
          'dismiss_transfer_suggestion',
          params: {'transaction_id': transactionId},
        )
        .retry(enabled: false);
    return (row! as Map<String, Object?>)['status'] == 'ok';
  }
}

/// `main` overrides it with Supabase; elsewhere nothing is suggested.
@Riverpod(keepAlive: true)
TransferSuggestionRepository transferSuggestionRepository(Ref ref) =>
    const NoTransferSuggestions();

/// The suggestions of the signed-in member; empty without an answer. Read
/// again after a confirmation or a dismissal (invalidated).
@riverpod
Future<List<TransferSuggestion>> transferSuggestions(Ref ref) async {
  try {
    return await ref
        .watch(transferSuggestionRepositoryProvider)
        .read(ref.read(wallClockProvider)());
  } on Object {
    return const [];
  }
}

/// "1 addebito sembra un giroconto verso PayPal".
String suggestionsTitle(int count) => count == 1
    ? '1 addebito sembra un giroconto verso PayPal'
    : '$count addebiti sembrano giroconti verso PayPal';

/// "Negozio di prova · 8 mar · 32,00 €".
String suggestionPayment(TransferSuggestion suggestion, DateTime today) => [
  ?suggestion.fundedCounterparty,
  formatItalianDayInYear(suggestion.fundedDate, today),
  Money(
    suggestion.fundedAmountCents,
    currency: suggestion.currency,
  ).abs().format(),
].join(' · ');

const suggestionTitle = 'Sembra un giroconto verso PayPal';
const suggestionConfirm = 'Trasforma in giroconto';
const suggestionDismiss = 'No, è una spesa';
const suggestionConfirmText =
    'Il movimento diventa un giroconto verso PayPal, collegato al '
    'pagamento. Categoria, tag e ripartizione si tolgono.';
const suggestionDone = 'Giroconto creato';
const suggestionDismissed = 'Ok, resta una spesa';
const suggestionFailed = 'Non è stato possibile creare il giroconto. Riprova.';

/// "Trasforma in giroconto": the confirmation, then `set_manual_transfer`
/// with the PayPal account and the payment. The text of the snackbar.
Future<String?> confirmSuggestion(
  BuildContext context,
  WidgetRef ref,
  TransferSuggestion suggestion,
) async {
  final confirmed =
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text(suggestionConfirm),
          content: const Text(suggestionConfirmText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text(suggestionConfirm),
            ),
          ],
        ),
      ) ??
      false;
  if (!confirmed) return null;
  String text;
  try {
    final result = await ref
        .read(financeControllerProvider.notifier)
        .setManualTransfer(
          lineId: suggestion.lineId,
          otherAccountId: suggestion.paypalAccountId,
          fundedTransactionId: suggestion.fundedTransactionId,
        );
    text = switch (result) {
      null => 'Serve la connessione',
      final r when r.saved => suggestionDone,
      final r => transferRefusalTexts[r.error] ?? suggestionFailed,
    };
  } on Object {
    text = suggestionFailed;
  }
  ref.invalidate(transferSuggestionsProvider);
  return text;
}

/// "No, è una spesa": `dismiss_transfer_suggestion`. The text of the
/// snackbar.
Future<String> dismissSuggestion(
  WidgetRef ref,
  TransferSuggestion suggestion,
) async {
  String text;
  try {
    await ref
        .read(transferSuggestionRepositoryProvider)
        .dismiss(suggestion.transactionId);
    text = suggestionDismissed;
  } on Object {
    text = 'Serve la connessione';
  }
  ref.invalidate(transferSuggestionsProvider);
  return text;
}

/// The banner at the top of E1 with the suggestion.
class TransferSuggestionBanner extends StatelessWidget {
  const new({
    required this.payment,
    required this.onConfirm,
    required this.onDismiss,
    super.key,
  });

  /// "Negozio di prova · 8 mar · 32,00 €".
  final String payment;
  final VoidCallback? onConfirm;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Material(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.xs,
            AppSpacing.xxs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xs,
                children: [
                  Icon(
                    Symbols.swap_horiz_rounded,
                    size: AppSizes.iconSmall,
                    color: scheme.onSecondaryContainer,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          suggestionTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                        Text(
                          payment,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: onDismiss,
                    child: const Text(suggestionDismiss),
                  ),
                  TextButton(
                    onPressed: onConfirm,
                    child: const Text(suggestionConfirm),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
