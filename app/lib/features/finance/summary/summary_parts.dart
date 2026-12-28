import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/highlight_card.dart';
import 'package:homemade/design/payment_row.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart'
    show needsConnectionText;
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/summary/payment_plan.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Paths of the Summary (`docs/spec/navigazione.md`).
const summaryPath = '/finance/summary';
const balancesPath = '$summaryPath/balances';
const initialBalancePath = '$summaryPath/initial-balance';

/// C3 of the member [id].
String personPath(String id) => '$balancesPath/people/$id';

/// C5 towards the member [id]: to pay, with [received] to mark a payment
/// from them, with [settlementId] to change a settlement of the history.
String paymentPath(String id, {bool received = false, String? settlementId}) {
  final query = {if (received) 'mode': 'received', 'settlement': ?settlementId};
  return Uri(
    path: '$summaryPath/pay/$id',
    queryParameters: query.isEmpty ? null : query,
  ).toString();
}

/// Texts of the Summary and the Balances (`docs/spec/riepilogo-saldi.md`).
const ownBalanceLabel = 'Il tuo saldo';
const balancesLabel = 'Saldi';
const noPaymentsText = 'Nessun pagamento da fare.';
const paypalLabel = 'PayPal';
const markPaidLabel = 'Segna come pagato';
const receivedLabel = 'Ricevuto';
const exMemberName = 'Ex membro';
const youName = 'Tu';
const manualSettlementText = 'Segnato a mano';
const linkedSettlementText = 'Collegato al movimento';

/// "Devi", "Ti devono", "In pari": the same texts as the hub.
String balanceCaption(int cents) => cents == 0
    ? 'In pari'
    : cents < 0
    ? 'Devi'
    : 'Ti devono';

/// The text of a bar or of C3: for the own member "ti devono", "devi", "in
/// pari"; for another one "deve ricevere", "deve", "in pari" (C5b-2).
String memberBalanceText(int cents, {required bool own}) => cents == 0
    ? 'in pari'
    : cents < 0
    ? (own ? 'devi' : 'deve')
    : (own ? 'ti devono' : 'deve ricevere');

/// "Per saldare: 2 pagamenti" in debt, "Da ricevere: 2 pagamenti" in
/// credit; null in debt with no payment, in credit with one at most.
String? paymentsText(int cents, int payments) {
  String count(int n) => n == 1 ? '1 pagamento' : '$n pagamenti';
  if (cents < 0 && payments > 0) return 'Per saldare: ${count(payments)}';
  if (cents > 0 && payments > 1) return 'Da ricevere: ${count(payments)}';
  return null;
}

/// The colour of a balance: `credito`, `debito`, or `onSurface` at zero.
Color balanceColor(BuildContext context, int cents) => cents == 0
    ? Theme.of(context).colorScheme.onSurface
    : cents < 0
    ? context.appColors.debito
    : context.appColors.credito;

/// The name of the member [id] in [data]: "Ex membro" without a profile.
String memberName(SummaryData data, String id) =>
    data.member(id)?.name ?? exMemberName;

/// The row of a payment of the plan, as [data] sees it: the own member
/// pays (with "PayPal" or "Segna come pagato"), receives ("Ricevuto"), or
/// it is between two other members (text only). [online] false turns the
/// actions off.
PaymentRow plannedPaymentRow(
  SummaryData data,
  PlannedPayment payment, {
  required bool online,
  required void Function(String path) open,
}) {
  final amount = Money(payment.cents).format();
  final me = data.memberId;
  final offlineNote = online ? null : needsConnectionText;
  if (payment.payerId == me) {
    final payee = memberName(data, payment.payeeId);
    final paypal = data.member(payment.payeeId)?.paypalMe != null;
    void pay() => open(paymentPath(payment.payeeId));
    return PaymentRow(
      name: payee,
      text: 'Devi $amount',
      amount: Money(-payment.cents).format(sign: MoneySign.always),
      tone: PaymentRowTone.debt,
      actionLabel: paypal ? paypalLabel : markPaidLabel,
      onAction: online ? pay : null,
      onTap: online ? pay : null,
      note: offlineNote,
      semanticLabel: 'Devi $amount a $payee',
    );
  }
  if (payment.payeeId == me) {
    final payer = memberName(data, payment.payerId);
    void received() => open(paymentPath(payment.payerId, received: true));
    return PaymentRow(
      name: payer,
      text: '$payer ti deve $amount',
      amount: Money(payment.cents).format(sign: MoneySign.always),
      tone: PaymentRowTone.credit,
      actionLabel: receivedLabel,
      actionStyle: PaymentActionStyle.text,
      onAction: online ? received : null,
      onTap: online ? received : null,
      note: offlineNote,
      semanticLabel: '$payer ti deve $amount',
    );
  }
  final payer = memberName(data, payment.payerId);
  final payee = memberName(data, payment.payeeId);
  return PaymentRow(
    name: '$payer ${PaymentRow.arrow} $payee',
    avatar: payer,
    text: '$payer deve $amount a $payee',
    amount: amount,
    semanticLabel: '$payer deve $amount a $payee',
  );
}

/// The row of [settlement] of the history, as [data] sees it: date, with
/// whom, the amount, the [expense] it refers to ("per Negozio di prova")
/// and "Segnato a mano" or "Collegato al movimento"; a tap changes it (C5).
PaymentRow settlementRow(
  SummaryData data,
  SummarySettlement settlement, {
  required bool online,
  required void Function(String path) open,
  String? expense,
}) {
  final me = data.memberId;
  final paid = settlement.payerId == me;
  final other = settlement.otherThan(me);
  final name = memberName(data, other);
  final amount = Money(settlement.cents).format();
  final date = dayMonth(settlement.settledOn);
  final label = settlement.linked ? linkedSettlementText : manualSettlementText;
  final who = paid
      ? '$youName ${PaymentRow.arrow} $name'
      : '$name ${PaymentRow.arrow} $youName';
  final spoken = paid
      ? 'Hai pagato $amount a $name'
      : '$name ti ha pagato $amount';
  void edit() => open(paymentPath(other, settlementId: settlement.id));
  return PaymentRow(
    name: who,
    avatar: name,
    text: [date, ?expense, if (!online) needsConnectionText].join(' · '),
    amount: amount,
    note: label,
    noteIcon: settlement.linked ? Symbols.lock_rounded : null,
    onTap: online ? edit : null,
    semanticLabel: '$spoken il $date, $label',
  );
}

/// The highlighted card of the settlement (C1.4), the same in C1 and C2: the
/// own balance, how many payments, one row for each payment of the plan of the
/// own member; [onBalances] adds the link "Saldi" (C1 only).
class SettlementCard extends StatelessWidget {
  const new({
    required this.data,
    required this.online,
    required this.open,
    this.onBalances,
    super.key,
  });

  final SummaryData data;
  final bool online;
  final void Function(String path) open;
  final VoidCallback? onBalances;

  @override
  Widget build(BuildContext context) => HighlightCard(
    band: HighlightBand.end,
    padding: EdgeInsets.zero,
    child: OnHighlight(
      // The rows reach the edges: what a tap draws stays in the card.
      child: Material(
        type: MaterialType.transparency,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.card)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.cardPadding),
          child: Builder(builder: _content),
        ),
      ),
    ),
  );

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: faint);
    final own = data.ownBalance;
    final payments = data.ownPayments;
    final count = paymentsText(own, payments.length);
    final amount = Money(own).format(sign: MoneySign.always);
    final caption = balanceCaption(own);
    final link = onBalances;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.cardPadding,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  label: '$ownBalanceLabel: $amount, $caption',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ownBalanceLabel, style: small),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          amount,
                          style: theme.textTheme.displaySmall?.amount,
                        ),
                      ),
                      Text(
                        caption,
                        style: withWeight(
                          theme.textTheme.bodyMedium!,
                          FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (link != null)
                TextButton(onPressed: link, child: const Text(balancesLabel)),
            ],
          ),
        ),
        if (payments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.cardPadding,
            ),
            child: Text(noPaymentsText, style: small),
          )
        else ...[
          if (count != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.cardPadding,
              ),
              child: Text(count, style: small),
            ),
          for (final payment in payments)
            plannedPaymentRow(data, payment, online: online, open: open),
        ],
      ],
    );
  }
}
