import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/cache/finance_remote.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show capitalized;
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/refund_step.dart';
import 'package:homemade/features/finance/detail/repayment_step.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// What the sheet of the kind (E5) gives back.
sealed class KindChoice {
  const new();
}

/// A kind of `classify_lines`: `expense`, `income`, `saving`, or `refund`
/// without an advance.
class KindPicked extends KindChoice {
  const new(this.kind);

  final String kind;
}

/// A refund of "Rimborso" that counts in the budget: [kind] is `expense`
/// ("Reso di un negozio") or `income` ("Mi hanno rimborsato").
class BudgetRefundPicked extends KindChoice {
  const new(this.kind, {this.categoryId});

  final String kind;

  /// Rimborsi, for an income; null when the household has no such category
  /// any more: E2 asks for one.
  final String? categoryId;
}

/// A transfer by hand was made: the line is a transfer now.
class TransferMade extends KindChoice {
  const new();
}

/// A settlement by hand was made or linked: the line is a settlement now.
class SettlementMade extends KindChoice {
  const new();
}

/// "Anticipo": E4 asks for the person and the amount.
class AdvanceAsked extends KindChoice {
  const new();
}

/// The line, or a part of it, is the refund of an advance now.
class RefundLinked extends KindChoice {
  const new();
}

/// The line, or a part of it, gives back what a person outside the household
/// had paid.
class RepaymentLinked extends KindChoice {
  const new();
}

/// The line paid the difference of a settlement with a person.
class PersonSettled extends KindChoice {
  const new();
}

/// Why a kind cannot be chosen.
const _notYet = 'Non ancora disponibile';
const payerOnlyText = 'Solo chi ha pagato';
const _needsNetwork = 'Serve la connessione';
const euroOnlyText = 'Solo in euro per ora';
const _wholeOnly = 'Solo per un movimento con una sola riga, non una rata';
const _paidByPerson = 'L’ha pagata una persona esterna';
const _ownAccountOnly = 'Solo per un movimento di un tuo conto';

/// The refusals of `set_manual_settlement` (E5.3).
const Map<String, String> settlementRefusalTexts = {
  'settlement_side_not_valid': 'Il conguaglio scelto non è più collegabile',
  'currency_not_supported': euroOnlyText,
};

/// The kinds of E5 (`docs/spec/dettaglio.md`, E5.1).
enum _Kind {
  expense('Spesa', Symbols.shopping_cart_rounded),
  income('Entrata', Symbols.south_west_rounded),
  refund('Rimborso', Symbols.undo_rounded),
  saving('Risparmio', Symbols.savings_rounded),
  transfer('Giroconto', Symbols.sync_alt_rounded),
  settlement('Conguaglio', Symbols.handshake_rounded),
  repayment('Restituzione', Symbols.redo_rounded),
  advance('Anticipo', Symbols.person_add_rounded);

  new(this.label, this.icon);

  final String label;
  final IconData icon;

  String description({required bool outgoing}) => switch (this) {
    expense => 'Conta nelle spese, con categoria e ripartizione',
    income => 'Stipendio, vendite, regali ricevuti',
    refund => 'Reso di un negozio, soldi restituiti, anticipi',
    saving =>
      outgoing
          ? 'Soldi messi da parte, sempre tuoi'
          : 'Prelievo da soldi messi da parte',
    transfer => outgoing ? 'Verso un altro tuo conto' : 'Da un altro tuo conto',
    settlement =>
      outgoing
          ? 'Pagamento a un membro per pareggiare'
          : 'Da un membro per pareggiare',
    repayment => 'Ridai i soldi a chi aveva pagato per te',
    advance => 'Pagato per una persona esterna, che ti rimborserà',
  };
}

/// Opens E5 for [line] of [detail], whose choices are [state] now; the
/// choice, or null when the sheet closes without one.
Future<KindChoice?> showKindSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required TransactionDetail detail,
  required DetailLine line,
  required LineState state,
}) => showDetailSheet<KindChoice>(
  context,
  (context) =>
      _KindSheet(snapshot: snapshot, detail: detail, line: line, state: state),
);

class _KindSheet extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.detail,
    required this.line,
    required this.state,
  });

  final FinanceSnapshot snapshot;
  final TransactionDetail detail;
  final DetailLine line;
  final LineState state;

  @override
  ConsumerState<_KindSheet> createState() => _KindSheetState();
}

class _KindSheetState extends ConsumerState<_KindSheet> {
  bool _transfer = false;
  bool _settlement = false;
  bool _refund = false;
  bool _repayment = false;

  @override
  Widget build(BuildContext context) {
    if (_transfer) {
      return _TransferStep(
        snapshot: widget.snapshot,
        detail: widget.detail,
        line: widget.line,
        onBack: () => setState(() => _transfer = false),
      );
    }
    if (_settlement) {
      return _SettlementStep(
        snapshot: widget.snapshot,
        line: widget.line,
        onBack: () => setState(() => _settlement = false),
      );
    }
    if (_refund) {
      return RefundStep(
        snapshot: widget.snapshot,
        detail: widget.detail,
        line: widget.line,
        state: widget.state,
        onBack: () => setState(() => _refund = false),
      );
    }
    if (_repayment) {
      return RepaymentStep(
        snapshot: widget.snapshot,
        line: widget.line,
        onBack: () => setState(() => _repayment = false),
      );
    }
    final line = widget.line.line;
    final outgoing = line.amountCents < 0;
    final owner = widget.detail.owner;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final many = manyMembers(widget.snapshot);
    final account =
        widget.snapshot.accounts[widget.detail.transaction?.accountId];
    final kinds = outgoing
        ? const [
            _Kind.expense,
            _Kind.saving,
            _Kind.transfer,
            _Kind.settlement,
            _Kind.repayment,
            _Kind.advance,
          ]
        : const [
            _Kind.income,
            _Kind.refund,
            _Kind.transfer,
            _Kind.settlement,
            _Kind.saving,
          ];
    final euro =
        (widget.detail.transaction?.currency ?? Money.euro) == Money.euro;
    // An expense that somebody else paid for the own member stays one.
    final isDebt = widget.snapshot.debts.containsKey(
      widget.detail.transactionId,
    );
    String? reason(_Kind kind) => switch (kind) {
      _Kind.saving ||
      _Kind.settlement ||
      _Kind.transfer when isDebt => _paidByPerson,
      _Kind.repayment when !owner => payerOnlyText,
      _Kind.repayment when isDebt => _paidByPerson,
      _Kind.repayment when !euro => euroOnlyText,
      _Kind.repayment when account == null => _ownAccountOnly,
      _Kind.repayment when line.installmentPlanId != null => 'Non per una rata',
      _Kind.repayment when !reachable => _needsNetwork,
      _Kind.repayment when openDebts(widget.snapshot).isEmpty =>
        'Nessuno ha pagato qualcosa per te',
      _Kind.advance
          when (widget.detail.transaction?.currency ?? Money.euro) !=
              Money.euro =>
        euroOnlyText,
      _Kind.advance when !reachable => _needsNetwork,
      _Kind.settlement when !owner => payerOnlyText,
      _Kind.settlement
          when (widget.detail.transaction?.currency ?? Money.euro) !=
              Money.euro =>
        euroOnlyText,
      _Kind.settlement
          when widget.detail.lines.length > 1 ||
              line.installmentPlanId != null ||
              widget.detail.transaction?.installmentPlanId != null =>
        _wholeOnly,
      _Kind.settlement when account == null => _ownAccountOnly,
      _Kind.settlement when !reachable => _needsNetwork,
      _Kind.saving || _Kind.transfer when !owner => payerOnlyText,
      _Kind.transfer
          when account == null ||
              !const {'bank', 'card', 'paypal'}.contains(account.kind) =>
        _notYet,
      _Kind.transfer when !reachable => _needsNetwork,
      _ => null,
    };
    final selected = switch (widget.state.kind) {
      // "Reso di un negozio".
      'expense' when !outgoing => _Kind.refund,
      'expense' => _Kind.expense,
      'income' => _Kind.income,
      'saving' => _Kind.saving,
      'transfer' => _Kind.transfer,
      'settlement' => _Kind.settlement,
      'refund' => _Kind.refund,
      'repayment' => _Kind.repayment,
      _ => null,
    };
    final amount = Money(line.amountCents).format(sign: MoneySign.always);
    final subtitle = owner
        ? '${outgoing ? 'Uscita' : 'Entrata'} · $amount'
        : 'La tua riga · $amount';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          SheetTitle('Tipo di movimento', subtitle: subtitle),
          EntryGroup(
            children: [
              for (final kind in kinds)
                if (kind != _Kind.settlement || many)
                  ChoiceRow(
                    icon: kind.icon,
                    title: kind.label,
                    description:
                        reason(kind) ?? kind.description(outgoing: outgoing),
                    selected: kind == selected,
                    enabled: reason(kind) == null,
                    onTap: () => _choose(kind),
                  ),
            ],
          ),
        ],
      ),
    );
  }

  void _choose(_Kind kind) {
    switch (kind) {
      case _Kind.transfer:
        setState(() => _transfer = true);
      case _Kind.expense:
        Navigator.of(context).pop(const KindPicked('expense'));
      case _Kind.income:
        Navigator.of(context).pop(const KindPicked('income'));
      case _Kind.saving:
        Navigator.of(context).pop(const KindPicked('saving'));
      case _Kind.settlement:
        setState(() => _settlement = true);
      case _Kind.refund:
        setState(() => _refund = true);
      case _Kind.repayment:
        setState(() => _repayment = true);
      case _Kind.advance:
        Navigator.of(context).pop(const AdvanceAsked());
    }
  }
}

/// A choice of a sheet: icon, title, description and the tick when chosen
/// (`secondaryContainer`).
class ChoiceRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    super.key,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: selected,
      enabled: enabled,
      button: true,
      child: Opacity(
        opacity: enabled ? 1 : AppOpacities.disabledContent,
        child: Material(
          color: selected
              ? scheme.secondaryContainer
              : scheme.surfaceContainerHigh,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  spacing: AppSpacing.md,
                  children: [
                    Icon(
                      icon,
                      size: AppSizes.icon,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.bodyLarge),
                          Text(
                            description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected)
                      Icon(
                        Symbols.check_rounded,
                        size: 22,
                        color: scheme.primary,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The transfer by hand (E5.3): the other account, then optionally the
/// movement to link and, from an expense towards PayPal, the payment it
/// funded; "Crea giroconto" saves it with `set_manual_transfer`.
class _TransferStep extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.detail,
    required this.line,
    required this.onBack,
  });

  final FinanceSnapshot snapshot;
  final TransactionDetail detail;
  final DetailLine line;
  final VoidCallback onBack;

  @override
  ConsumerState<_TransferStep> createState() => _TransferStepState();
}

class _TransferStepState extends ConsumerState<_TransferStep> {
  String? _account;
  String? _other;
  String? _funded;
  bool _saving = false;
  String? _error;

  static const _allowed = {'bank', 'card', 'paypal'};
  static const _days = 7;

  CachedLine get _line => widget.line.line;

  bool get _outgoing => _line.amountCents < 0;

  String get _currency => widget.detail.transaction?.currency ?? Money.euro;

  /// The transactions of [accountId] within ±7 days of the line.
  Iterable<CachedTransaction> _near(String accountId) {
    final date = DateTime.parse(_line.movementDate);
    return widget.snapshot.transactions.values.where(
      (transaction) =>
          transaction.accountId == accountId &&
          transaction.id != widget.detail.transactionId &&
          DateTime.parse(transaction.movementDate)
                  .difference(date)
                  .inDays
                  .abs() <=
              _days,
    );
  }

  bool _linked(String transactionId) =>
      widget.snapshot.lines.any(
        (line) =>
            line.transactionId == transactionId &&
            (line.transferId != null || line.settlementId != null),
      ) ||
      widget.snapshot.transfers.values.any(
        (transfer) => transfer.fundedTransactionId == transactionId,
      );

  /// "Collega il movimento": the opposite amount, without a transfer or a
  /// settlement.
  List<CachedTransaction> _movements(String accountId) => [
    for (final transaction in _near(accountId))
      if (transaction.currency == _currency &&
          transaction.amountCents == -_line.amountCents &&
          !widget.snapshot.lines.any(
            (line) =>
                line.transactionId == transaction.id &&
                (line.transferId != null || line.settlementId != null),
          ))
        transaction,
  ];

  /// "Collega il pagamento finanziato": a PayPal payment of the bank with
  /// the same amount, or for a charge in euro one in another currency,
  /// which takes its euro (`docs/spec/sincronizzazione.md`, 7.1), in no
  /// transfer.
  List<CachedTransaction> _payments(String accountId) => [
    for (final transaction in _near(accountId))
      if (transaction.source == 'bank' &&
          (transaction.currency == _currency
              ? transaction.amountCents == _line.amountCents
              : _currency == Money.euro && _convertible(transaction)) &&
          transaction.id != _other &&
          !_linked(transaction.id))
        transaction,
  ];

  /// A payment in another currency with one line, without a plan or a
  /// reimbursement: the server checks it again.
  bool _convertible(CachedTransaction transaction) {
    final lines = [
      for (final line in widget.snapshot.lines)
        if (line.transactionId == transaction.id) line,
    ];
    return transaction.amountCents < 0 &&
        transaction.originalCurrency == null &&
        lines.length == 1 &&
        lines.single.installmentPlanId == null &&
        !widget.snapshot.advances.containsKey(lines.single.id) &&
        !widget.snapshot.repayments.any((one) => one.lineId == lines.single.id);
  }

  Future<void> _create() async {
    final account = _account;
    if (account == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller = ref.read(financeControllerProvider.notifier);
    _TransferOutcome? outcome;
    try {
      final result = await controller.setManualTransfer(
        lineId: _line.id,
        otherAccountId: account,
        otherTransactionId: _other,
        fundedTransactionId: _funded,
      );
      outcome = result == null
          ? const _TransferOutcome.offline()
          : _TransferOutcome(result.status, result.error);
    } on Object {
      outcome = const _TransferOutcome('error', null);
    }
    if (!mounted) return;
    if (outcome.saved) {
      Navigator.of(context).pop(const TransferMade());
      return;
    }
    setState(() {
      _saving = false;
      _error = outcome!.offline
          ? _needsNetwork
          : transferRefusalTexts[outcome.error] ??
                (outcome.error == 'line_linked'
                    ? 'Il movimento è collegato a un giroconto o a un '
                          'conguaglio'
                    : 'Non è stato possibile creare il giroconto. Riprova.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final own = widget.detail.transaction?.accountId;
    final accounts =
        [
          for (final account in widget.snapshot.accounts.values)
            if (account.id != own && !account.archived) account,
        ]..sort((a, b) {
          final byKind = (_allowed.contains(a.kind) ? 0 : 1).compareTo(
            _allowed.contains(b.kind) ? 0 : 1,
          );
          return byKind != 0
              ? byKind
              : accountLabel(
                  widget.snapshot.accounts.values,
                  a,
                ).compareTo(accountLabel(widget.snapshot.accounts.values, b));
        });
    final chosen = widget.snapshot.accounts[_account];
    final movements = chosen == null
        ? const <CachedTransaction>[]
        : _movements(chosen.id);
    final payments = chosen != null && _outgoing && chosen.kind == 'paypal'
        ? _payments(chosen.id)
        : const <CachedTransaction>[];
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    String describe(CachedTransaction transaction) => [
      formatShortDate(DateTime.parse(transaction.movementDate)),
      ?transaction.shownName,
      Money(
        transaction.amountCents,
        currency: transaction.currency,
      ).format(sign: MoneySign.always),
    ].join(' · ');

    Widget pick(
      String title,
      List<CachedTransaction> candidates,
      String? value,
      ValueChanged<String?> onChanged,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        EntryGroup(
          children: [
            RadioRow(
              title: 'Nessuno',
              selected: value == null,
              onTap: () => onChanged(null),
            ),
            for (final candidate in candidates)
              RadioRow(
                title: describe(candidate),
                selected: value == candidate.id,
                onTap: () => onChanged(candidate.id),
              ),
          ],
        ),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Indietro',
                onPressed: _saving ? null : widget.onBack,
                icon: const Icon(Symbols.arrow_back_rounded),
              ),
              Expanded(
                child: SheetTitle(
                  'Giroconto',
                  subtitle: _outgoing
                      ? 'Verso un altro tuo conto'
                      : 'Da un altro tuo conto',
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              _outgoing ? 'Verso' : 'Da',
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          EntryGroup(
            children: [
              for (final account in accounts)
                RadioRow(
                  title: accountLabel(widget.snapshot.accounts.values, account),
                  subtitle: _allowed.contains(account.kind) ? null : _notYet,
                  selected: _account == account.id,
                  enabled: _allowed.contains(account.kind) && !_saving,
                  onTap: () => setState(() {
                    _account = account.id;
                    _other = null;
                    _funded = null;
                  }),
                ),
            ],
          ),
          if (chosen != null) ...[
            pick(
              'Collega il movimento',
              movements,
              _other,
              (id) => setState(() {
                _other = id;
                if (_funded == id) _funded = null;
              }),
            ),
            if (_outgoing && chosen.kind == 'paypal')
              pick(
                'Collega il pagamento finanziato',
                payments,
                _funded,
                (id) => setState(() => _funded = id),
              ),
          ],
          if (_error case final error?)
            Row(
              spacing: AppSpacing.xs,
              children: [
                Icon(
                  Symbols.error_rounded,
                  size: AppSizes.iconSmall,
                  color: scheme.error,
                ),
                Expanded(
                  child: Text(
                    error,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          if (!reachable)
            Text(
              _needsNetwork,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.fab),
            ),
            onPressed: chosen == null || _saving || !reachable
                ? null
                : () => unawaited(_create()),
            child: const Text('Crea giroconto'),
          ),
        ],
      ),
    );
  }
}

/// "Conguaglio" of E5 (E5.3): with whom (the active members, the own
/// excluded), then "Collega a un conguaglio segnato a mano" (the settlements
/// with that member in the direction of the sign, of the same amount, with
/// the own side free) or "Crea un conguaglio" with the date of the
/// movement. Only with the network.
class _SettlementStep extends ConsumerStatefulWidget {
  const new({required this.snapshot, required this.line, required this.onBack});

  final FinanceSnapshot snapshot;
  final DetailLine line;
  final VoidCallback onBack;

  @override
  ConsumerState<_SettlementStep> createState() => _SettlementStepState();
}

class _SettlementStepState extends ConsumerState<_SettlementStep> {
  String? _member;

  /// The settlements of [_member] to link; null while they are read.
  List<OpenSettlement>? _open;

  /// The settlement to link; null for a new one.
  String? _linked;
  bool _saving = false;
  String? _error;

  CachedLine get _line => widget.line.line;

  bool get _outgoing => _line.amountCents < 0;

  Future<void> _choose(String member) async {
    setState(() {
      _member = member;
      _open = null;
      _linked = null;
      _error = null;
    });
    List<OpenSettlement>? open;
    try {
      open = await ref
          .read(financeControllerProvider.notifier)
          .openSettlements(
            otherMemberId: member,
            outgoing: _outgoing,
            cents: _line.amountCents.abs(),
          );
    } on Object {
      open = null;
    }
    if (!mounted || _member != member) return;
    setState(() {
      _open = open ?? const [];
      // A settlement marked by hand is the payment of this movement, most
      // of the times: it comes chosen.
      _linked = open?.firstOrNull?.id;
      if (open == null) _error = _needsNetwork;
    });
  }

  Future<void> _save() async {
    final member = _member;
    if (member == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      final result = await ref
          .read(financeControllerProvider.notifier)
          .setManualSettlement(
            lineId: _line.id,
            otherMemberId: member,
            settlementId: _linked,
          );
      if (result == null) {
        error = _needsNetwork;
      } else if (!result.saved) {
        error =
            settlementRefusalTexts[result.error] ??
            capitalized(
              refusalText(
                result.error,
                memberName: memberName(widget.snapshot, member),
              ),
            );
      }
    } on Object {
      error = 'Non è stato possibile salvare il conguaglio. Riprova.';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(const SettlementMade());
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final members = [
      for (final member in widget.snapshot.members.values)
        if (member.active && member.id != widget.snapshot.memberId) member,
    ]..sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    final open = _open;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final amount = Money(_line.amountCents.abs()).format();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Indietro',
                onPressed: _saving ? null : widget.onBack,
                icon: const Icon(Symbols.arrow_back_rounded),
              ),
              Expanded(
                child: SheetTitle(
                  'Conguaglio',
                  subtitle: _outgoing
                      ? 'Pagamento a un membro per pareggiare'
                      : 'Da un membro per pareggiare',
                ),
              ),
            ],
          ),
          label(_outgoing ? 'Pagato a' : 'Ricevuto da'),
          EntryGroup(
            children: [
              for (final member in members)
                RadioRow(
                  title: memberName(widget.snapshot, member.id),
                  selected: _member == member.id,
                  enabled: !_saving,
                  onTap: () => unawaited(_choose(member.id)),
                ),
            ],
          ),
          if (_member != null && open == null)
            const Center(child: CircularProgressIndicator()),
          if (_member != null && open != null) ...[
            if (open.isNotEmpty) ...[
              label('Collega a un conguaglio segnato a mano'),
              EntryGroup(
                children: [
                  for (final settlement in open)
                    RadioRow(
                      title: [
                        formatShortDate(DateTime.parse(settlement.settledOn)),
                        amount,
                      ].join(' · '),
                      subtitle: 'Segnato a mano',
                      selected: _linked == settlement.id,
                      enabled: !_saving,
                      onTap: () => setState(() => _linked = settlement.id),
                    ),
                ],
              ),
            ],
            EntryGroup(
              children: [
                RadioRow(
                  title: 'Crea un conguaglio',
                  subtitle: 'Con la data del movimento',
                  selected: _linked == null,
                  enabled: !_saving,
                  onTap: () => setState(() => _linked = null),
                ),
              ],
            ),
          ],
          if (_error case final error?)
            Row(
              spacing: AppSpacing.xs,
              children: [
                Icon(
                  Symbols.error_rounded,
                  size: AppSizes.iconSmall,
                  color: scheme.error,
                ),
                Expanded(
                  child: Text(
                    error,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          if (!reachable)
            Text(
              _needsNetwork,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.fab),
            ),
            onPressed: _member == null || open == null || _saving || !reachable
                ? null
                : () => unawaited(_save()),
            child: Text(
              _linked == null ? 'Crea conguaglio' : 'Collega al conguaglio',
            ),
          ),
        ],
      ),
    );
  }
}

/// The outcome of a transfer by hand, with the case without an answer.
class _TransferOutcome {
  const new(this.status, this.error) : offline = false;
  const new offline() : status = 'offline', error = null, offline = true;

  final String status;
  final String? error;
  final bool offline;

  bool get saved => status == 'ok' || status == 'unchanged';
}

/// "18 nov": a day with the short month.
String formatShortDate(DateTime date) {
  const months = [
    'gen',
    'feb',
    'mar',
    'apr',
    'mag',
    'giu',
    'lug',
    'ago',
    'set',
    'ott',
    'nov',
    'dic',
  ];
  return '${date.day} ${months[date.month - 1]}';
}

/// A row with a radio on the left: an account, a movement to link. With
/// [multiple] a box, for more than one choice.
class RadioRow extends StatelessWidget {
  const new({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.enabled = true,
    this.multiple = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final bool enabled;
  final bool multiple;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Opacity(
      opacity: enabled ? 1 : AppOpacities.disabledContent,
      child: Material(
        color: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHigh,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DetailEntry.minHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                spacing: AppSpacing.md,
                children: [
                  Icon(
                    switch ((multiple, selected)) {
                      (true, true) => Symbols.check_box_rounded,
                      (true, false) => Symbols.check_box_outline_blank_rounded,
                      (false, true) => Symbols.radio_button_checked_rounded,
                      (false, false) => Symbols.radio_button_unchecked_rounded,
                    },
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.bodyLarge),
                        if (subtitle case final subtitle?)
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
