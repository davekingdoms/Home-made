import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart'
    show feesLabel;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the savings plans (`docs/spec/investimenti.md`, section 5).
const addPlanLabel = 'Aggiungi un PAC';
const planTitle = 'Versamento periodico';
const planAmountLabel = 'Importo';
const planPeriodLabel = 'Ogni';
const planDayLabel = 'Il giorno';
const planAccountLabel = 'Dal conto';
const planStartLabel = 'Primo versamento';
const planFromLabel = 'Con i nuovi dati dal';
const planEndLabel = 'Ultimo (facoltativo)';
const planAutoTitle = 'Collega gli addebiti da solo';
const planAutoNote = 'Diventano Risparmio. Puoi scollegarli uno per uno.';
const planEndBeforeStartText = "L'ultimo versamento è prima del primo.";
const planNote =
    "L'app riconosce i versamenti, non li esegue: il PAC resta quello della "
    'tua banca.';
const planChangeNote = 'I versamenti già fatti restano come sono.';
const savePlanLabel = 'Salva il PAC';
const suspendPlanLabel = 'Sospendi';
const resumePlanLabel = 'Riprendi';
const deletePlanLabel = 'Elimina il PAC';
const deletePlanQuestion = 'Eliminare il PAC?';
const deletePlanText =
    "Le operazioni già fatte restano. L'app non riconosce più i prossimi "
    'versamenti.';
const suspendedPlanText = 'Sospeso';
const endedPlanText = 'Finito';

/// "Mese", "2 mesi", "Anno".
String periodLabel(int months) => switch (months) {
  1 => 'Mese',
  12 => 'Anno',
  _ => '$months mesi',
};

/// "PAC · 50,00 € al mese".
String planText(InvestmentPlan plan) {
  final period = switch (plan.everyMonths) {
    1 => 'al mese',
    12 => "all'anno",
    final months => 'ogni $months mesi',
  };
  return 'PAC · ${Money(plan.amountCents).format()} $period';
}

/// "Prossimo il 10 lug", "Prossimo l'8 lug", "Sospeso" or "Finito".
String nextPaymentText(InvestmentPlan plan) {
  if (plan.suspended) return suspendedPlanText;
  final date = plan.nextDueDate;
  if (date == null) return endedPlanText;
  final article = const {8, 11}.contains(date.day) ? "l'" : 'il ';
  return 'Prossimo $article${dayMonth(date)}';
}

/// The day [day] of the month of [date], or its last day when shorter.
DateTime dayInMonth(DateTime date, int day) {
  final last = DateTime(date.year, date.month + 1, 0).day;
  return DateTime(date.year, date.month, day > last ? last : day);
}

/// "Versamento periodico": a new savings plan of [investment], or [plan] to
/// change, suspend or remove. It pops true when something was saved.
///
/// Once there are payments, a new amount, period, day or account holds from
/// a later day: the plan until then is closed, and its payments stay.
class PlanSheet extends ConsumerStatefulWidget {
  const new({required this.investment, this.plan, super.key});

  final Investment investment;

  /// Null for a new one.
  final InvestmentPlan? plan;

  @override
  ConsumerState<PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends ConsumerState<PlanSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late final InvestmentPlan? _plan = widget.plan;

  /// The same ids when the save goes again: never two plans.
  late final String _id = _plan?.id ?? const Uuid().v4();
  String _successorId = const Uuid().v4();

  late final _amount = TextEditingController(
    text: switch (_plan?.amountCents) {
      final cents? => typedCents(cents),
      null => '',
    },
  );
  late final _fees = TextEditingController(
    text: switch (_plan?.feesCents) {
      null || 0 => '',
      final cents => typedCents(cents),
    },
  );
  late int _months = _plan?.everyMonths ?? 1;
  late int _day = _plan?.dayOfMonth ?? _today.day;
  late String? _accountId = _plan?.accountId ?? _onlyBank();

  /// The first payment, or the first with the new data ([_past]).
  late DateTime _start = _past ? _defaultFrom() : _plan?.startDate ?? _today;
  late DateTime? _end = _plan?.endDate;
  late bool _autoLink = _plan?.autoLink ?? true;
  bool _saving = false;
  String? _error;

  /// The payments already made, also of the plans before this one.
  late final List<InvestmentOperation> _paid = [
    for (final one
        in ref
                .read(investmentsControllerProvider)
                .data
                ?.operationsOf(widget.investment.id) ??
            const <InvestmentOperation>[])
      if (one.planDueDate != null) one,
  ];

  /// Whether this plan has payments made: they do not change. Without any
  /// the plan is only corrected.
  late final bool _past =
      _plan != null && _paid.any((one) => one.planId == _plan.id);

  /// The first payment was chosen: a day already gone is wanted.
  bool _startChosen = false;

  @override
  void dispose() {
    _amount.dispose();
    _fees.dispose();
    super.dispose();
  }

  FinanceSnapshot? get _finance => ref.read(financeControllerProvider).snapshot;

  /// The account proposed when there is no doubt.
  String? _onlyBank() {
    final banks = [
      for (final account
          in _finance?.accounts.values ?? const <CachedAccount>[])
        if (!account.archived && account.kind == 'bank') account.id,
    ];
    return banks.length == 1 ? banks.single : null;
  }

  /// The first payment that can have the new data: the next one, on the day
  /// chosen, after the ones already made.
  DateTime _defaultFrom() {
    final plan = _plan!;
    var month = plan.nextDueDate ?? plan.startDate;
    if (plan.nextDueDate == null) {
      // Suspended or ended: it goes on from its last payment.
      for (final one in _paid) {
        if (one.planId == plan.id && one.planDueDate!.isAfter(month)) {
          month = one.planDueDate!;
        }
      }
    }
    bool gone(DateTime date) =>
        date.isBefore(_today) ||
        _paid.any((one) => !one.planDueDate!.isBefore(date));
    var date = dayInMonth(month, _day);
    while (gone(date)) {
      month = DateTime(month.year, month.month + _months);
      date = dayInMonth(month, _day);
    }
    return date;
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _error = null;
    // Other data are another plan, if this one has to be closed.
    _successorId = const Uuid().v4();
  });

  void _chooseDay(int day) => _change(() {
    _day = day;
    if (_past) {
      _start = _defaultFrom();
      return;
    }
    _start = dayInMonth(_start, day);
    // A new plan starts from the first of these days still to come.
    if (_plan == null && !_startChosen && _start.isBefore(_today)) {
      _start = dayInMonth(DateTime(_start.year, _start.month + 1), day);
    }
  });

  void _chooseStart(DateTime date) => _change(() {
    _start = date;
    _startChosen = true;
    // The last day of a short month keeps a later day.
    if (!isSameDay(dayInMonth(date, _day), date)) _day = date.day;
  });

  /// The plan with what is on screen; null while something is missing.
  InvestmentPlan? get _typed {
    final cents = tryParseCents(_amount.text);
    final fees = _fees.text.isEmpty ? 0 : tryParseCents(_fees.text);
    final accountId = _accountId;
    if (cents == null || fees == null || accountId == null) return null;
    if (fees >= cents) return null;
    InvestmentPlan from(DateTime start) => InvestmentPlan(
      id: _id,
      investmentId: widget.investment.id,
      accountId: accountId,
      amountCents: cents,
      feesCents: fees,
      everyMonths: _months,
      dayOfMonth: _day,
      startDate: start,
      endDate: _end,
      autoLink: _autoLink,
      suspended: _plan?.suspended ?? false,
      version: _plan?.version ?? 1,
    );
    final typed = from(_start);
    return _past && _plan!.sameSchedule(typed) ? from(_plan.startDate) : typed;
  }

  static bool _datesFit(InvestmentPlan plan) =>
      !(plan.endDate?.isBefore(plan.startDate) ?? false);

  Future<void> _send(Future<SaveOutcome> Function() change) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await change();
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

  InvestmentsController get _controller =>
      ref.read(investmentsControllerProvider.notifier);

  Future<void> _save(InvestmentPlan plan) => _send(
    () => _controller.savePlan(
      plan,
      isNew: _plan == null,
      successorId: _plan == null ? null : _successorId,
    ),
  );

  Future<void> _suspend(InvestmentPlan plan) => _send(
    () => _controller.savePlan(
      plan.withSuspended(suspended: !plan.suspended),
      isNew: false,
    ),
  );

  Future<void> _delete(InvestmentPlan plan) async {
    final sure = await confirmDanger(
      context,
      title: deletePlanQuestion,
      text: deletePlanText,
      action: deletePlanLabel,
    );
    if (!sure || !mounted) return;
    await _send(
      () => _controller.save(
        (repository) =>
            repository.deletePlan(id: plan.id, version: plan.version),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    final finance = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final accounts = [
      for (final account in finance?.accounts.values ?? const <CachedAccount>[])
        if (account.id == _plan?.accountId ||
            !account.archived && account.kind != 'paypal')
          account,
    ];
    final plan = _plan;
    final typed = _typed;
    final changed =
        plan != null && _past && typed != null && !plan.sameSchedule(typed);
    return InvestmentSheet(
      children: [
        SheetTitle(planTitle, subtitle: widget.investment.name),
        FieldPair(
          NumberField(
            controller: _amount,
            label: planAmountLabel,
            decimals: 2,
            euros: true,
            onChanged: (_) => _change(() {}),
          ),
          NumberField(
            controller: _fees,
            label: feesLabel,
            decimals: 2,
            euros: true,
            onChanged: (_) => _change(() {}),
          ),
        ),
        FieldPair(
          DropdownButtonFormField<int>(
            initialValue: _months,
            isExpanded: true,
            style: style,
            decoration: const InputDecoration(labelText: planPeriodLabel),
            items: [
              for (final months in InvestmentPlan.periods)
                DropdownMenuItem(
                  value: months,
                  child: Text(periodLabel(months)),
                ),
            ],
            onChanged: (value) => _change(() => _months = value!),
          ),
          DropdownButtonFormField<int>(
            // Again when the first payment changes the day.
            key: ValueKey(_day),
            initialValue: _day,
            isExpanded: true,
            style: style,
            decoration: const InputDecoration(labelText: planDayLabel),
            items: [
              for (var day = 1; day <= 31; day++)
                DropdownMenuItem(value: day, child: Text('$day')),
            ],
            onChanged: (value) => _chooseDay(value!),
          ),
        ),
        DropdownButtonFormField<String>(
          initialValue: accounts.any((account) => account.id == _accountId)
              ? _accountId
              : null,
          isExpanded: true,
          style: style,
          decoration: const InputDecoration(labelText: planAccountLabel),
          items: [
            for (final account in accounts)
              DropdownMenuItem(
                value: account.id,
                child: Text(
                  accountName(finance!.accounts, account.id)!,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) => _change(() => _accountId = value),
        ),
        if (!_past || changed)
          DayField(
            label: _past ? planFromLabel : planStartLabel,
            date: _start,
            today: _today,
            last: DateTime(_today.year + 2, _today.month, _today.day),
            onChanged: _saving ? null : _chooseStart,
          ),
        if (changed) const InvestmentNote(planChangeNote),
        DayField(
          label: planEndLabel,
          date: _end,
          today: _today,
          first: _past ? null : _start,
          last: DateTime(_today.year + 50),
          onChanged: _saving ? null : (date) => _change(() => _end = date),
          onCleared: _saving ? null : () => _change(() => _end = null),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.inner),
          child: DetailSwitch(
            icon: Symbols.link_rounded,
            title: planAutoTitle,
            note: planAutoNote,
            value: _autoLink,
            onChanged: _saving
                ? null
                : (value) => _change(() => _autoLink = value),
          ),
        ),
        const InvestmentNote(planNote),
        if (typed != null && !_datesFit(typed))
          const SheetError(planEndBeforeStartText)
        else if (_error case final error?)
          SheetError(error),
        FilledButton(
          onPressed: typed != null && _datesFit(typed) && !_saving
              ? () => unawaited(_save(typed))
              : null,
          child: const Text(savePlanLabel),
        ),
        if (plan != null) ...[
          FilledButton.tonal(
            style: context.buttonStyles.tonal,
            onPressed: _saving ? null : () => unawaited(_suspend(plan)),
            child: Text(plan.suspended ? resumePlanLabel : suspendPlanLabel),
          ),
          TextButton(
            onPressed: _saving ? null : () => unawaited(_delete(plan)),
            child: const Text(deletePlanLabel),
          ),
        ],
      ],
    );
  }
}
