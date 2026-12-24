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

/// A charge to PayPal classified by hand (`docs/spec/sincronizzazione.md`,
/// 7.5): the line to turn into a transfer, the PayPal account and, when
/// there is only one, the payment it funds. With the payment it looks like
/// a transfer, and the app suggests it.
@immutable
class TransferSuggestion {
  const new({
    required this.transactionId,
    required this.lineId,
    required this.lineVersion,
    required this.chargeDate,
    required this.chargeAmountCents,
    required this.currency,
    required this.paypalAccountId,
    this.fundedTransactionId,
    this.fundedCounterparty,
    this.fundedDate,
  });

  /// From an item of `paypal_charges`.
  factory fromJson(Map<String, Object?> json) => TransferSuggestion(
    transactionId: json['transaction_id']! as String,
    lineId: json['line_id']! as String,
    lineVersion: json['line_version']! as int,
    chargeDate: DateTime.parse(json['charge_date']! as String),
    chargeAmountCents: json['charge_amount_cents']! as int,
    currency: json['currency']! as String,
    paypalAccountId: json['paypal_account_id']! as String,
    fundedTransactionId: json['funded_transaction_id'] as String?,
    fundedCounterparty: json['funded_counterparty'] as String?,
    fundedDate: switch (json['funded_date']) {
      final String date => DateTime.parse(date),
      _ => null,
    },
  );

  final String transactionId;
  final String lineId;
  final int lineVersion;
  final DateTime chargeDate;

  /// Signed: an outflow. The payment has the same amount.
  final int chargeAmountCents;
  final String currency;
  final String paypalAccountId;

  /// The payment; null when none, or more than one, fits.
  final String? fundedTransactionId;
  final String? fundedCounterparty;
  final DateTime? fundedDate;

  bool get hasPayment => fundedTransactionId != null;

  /// An item of `convert_paypal_charges`.
  Map<String, Object?> toCharge() => {
    'line_id': lineId,
    'version': lineVersion,
    'paypal_account_id': paypalAccountId,
    'funded_transaction_id': fundedTransactionId,
  };
}

/// The suggestions and the dismissal on Supabase.
abstract interface class TransferSuggestionRepository {
  /// `paypal_charges(today)`, newest charge first.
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
          'paypal_charges',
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

/// The charges to PayPal of the signed-in member classified by hand, with
/// their payment or without; empty without an answer. Read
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

/// "1 addebito verso PayPal classificato come spesa": the notice of C1.
String suggestionsTitle(int count) => count == 1
    ? '1 addebito verso PayPal classificato come spesa'
    : '$count addebiti verso PayPal classificati come spese';

const suggestionsSubtitle = 'Con PayPal collegato conterebbero due volte';

/// "Negozio di prova · 8 mar · 32,00 €".
String suggestionPayment(TransferSuggestion suggestion, DateTime today) => [
  ?suggestion.fundedCounterparty,
  if (suggestion.fundedDate case final date?)
    formatItalianDayInYear(date, today),
  Money(
    suggestion.chargeAmountCents,
    currency: suggestion.currency,
  ).abs().format(),
].join(' · ');

const suggestionTitle = 'Sembra un giroconto verso PayPal';
const suggestionConfirm = 'Trasforma in giroconto';
const suggestionDismiss = 'No, è una spesa';
const suggestionConfirmText =
    'Il movimento diventa un giroconto verso PayPal, collegato al '
    'pagamento. Categoria, quote e tag passano al pagamento, se è ancora da '
    'classificare.';
const suggestionDone = 'Giroconto creato';
const suggestionDismissed = 'Ok, resta una spesa';
const suggestionFailed = 'Non è stato possibile creare il giroconto. Riprova.';

/// "Trasforma in giroconto": the confirmation, then
/// `convert_paypal_charges` with the PayPal account and the payment. The
/// text of the snackbar.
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
        .convertPaypalCharges([suggestion.toCharge()]);
    text = switch (result) {
      null => 'Serve la connessione',
      final r when r.converted > 0 => suggestionDone,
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
