import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show InvestmentSheet;
import 'package:homemade/features/finance/investments/investments_controller.dart'
    show SaveOutcome;
import 'package:homemade/features/finance/manual_entry/entry_sheets.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/features/finance/summary/typed_amount.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of "Accantona" and "Preleva" (`docs/spec/riepilogo-saldi.md`, C4).
const putAsideLabel = 'Accantona';
const takeOutLabel = 'Preleva';
const entryAccountLabel = 'Conto';
const entryDayLabel = 'Data';
const chooseAccountText = 'Da scegliere';
const putAsideNote = 'Restano sul tuo conto: il saldo mostrato non cambia.';
const takeOutNote = 'Il saldo mostrato del conto non cambia.';
const saveEntryLabel = 'Salva';
const deleteEntryLabel = 'Elimina';
const deleteEntryQuestion = 'Eliminare questa voce?';
const deleteEntryText = 'Il totale del salvadanaio si ricalcola.';

/// "Hai messo 700,00 €: non puoi togliere di più."
String tooMuchText(int cents) =>
    'Hai messo ${Money(cents).format()}: non puoi togliere di più.';

/// "Accantona" or, with [takeOut], "Preleva" for [bank]: amount, own
/// account and day; or the own [entry] to change or delete. It pops true
/// when saved.
class PutAsideSheet extends ConsumerStatefulWidget {
  const new({required this.bank, this.takeOut = false, this.entry, super.key});

  final PiggyBank bank;
  final bool takeOut;

  /// Null for a new one.
  final PiggyBankEntry? entry;

  @override
  ConsumerState<PutAsideSheet> createState() => _PutAsideSheetState();
}

class _PutAsideSheetState extends ConsumerState<PutAsideSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late final bool _takeOut = switch (widget.entry) {
    final entry? => entry.cents < 0,
    null => widget.takeOut,
  };

  /// The same id when the save goes again: never two entries.
  late final String _id = widget.entry?.id ?? const Uuid().v4();
  late TypedAmount _amount = TypedAmount.cents(widget.entry?.cents ?? 0);
  late DateTime _date = widget.entry?.date ?? _today;
  late String? _accountId = widget.entry?.accountId ?? _usualAccount();
  bool _saving = false;
  String? _error;

  /// The own accounts, and the one of the entry also when it is archived.
  List<CachedAccount> get _accounts => [
    for (final account
        in ref.read(financeControllerProvider).snapshot?.accounts.values ??
            const <CachedAccount>[])
      if (account.id == widget.entry?.accountId || !account.archived) account,
  ];

  /// The account used last here, or the first one of a bank.
  String? _usualAccount() {
    final accounts = _accounts;
    bool usable(String? id) => accounts.any((account) => account.id == id);
    return widget.bank.entries
            .map((entry) => entry.accountId)
            .where(usable)
            .firstOrNull ??
        accounts.where((account) => account.kind == 'bank').firstOrNull?.id ??
        accounts.firstOrNull?.id;
  }

  /// What the own member put in, without the entry to change.
  int get _saved {
    final memberId = ref.read(financeControllerProvider).snapshot?.memberId;
    return memberId == null
        ? 0
        : widget.bank.centsOf(memberId) - (widget.entry?.cents ?? 0);
  }

  void _type(TypedAmount amount) => setState(() {
    _amount = amount;
    _error = null;
  });

  Future<void> _chooseAccount() async {
    final accounts = _accounts;
    final id = await showChoiceSheet(
      context,
      title: entryAccountLabel,
      selected: _accountId,
      options: [
        for (final account in accounts)
          SheetOption(id: account.id, name: accountLabel(accounts, account)),
      ],
    );
    if (id != null && mounted) setState(() => _accountId = id);
  }

  Future<void> _chooseDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _date.isAfter(_today) ? _date : _today,
    );
    if (picked != null && mounted) setState(() => _date = dateOnly(picked));
  }

  Future<void> _send(Future<SaveOutcome> Function() change) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await change();
    if (!mounted) return;
    if (outcome.saved) return Navigator.of(context).pop(true);
    setState(() {
      _saving = false;
      _error = piggyBankRefusal(outcome);
    });
  }

  PiggyBanksController get _controller =>
      ref.read(piggyBanksControllerProvider.notifier);

  Future<void> _save(String accountId) => _send(
    () => _controller.save(
      (repository) => repository.saveEntry(
        PiggyBankEntryDraft(
          id: _id,
          bankId: widget.bank.id,
          accountId: accountId,
          cents: _takeOut ? -_amount.value : _amount.value,
          date: _date,
          version: widget.entry?.version,
        ),
      ),
    ),
  );

  Future<void> _delete(PiggyBankEntry entry) async {
    final sure = await confirmDanger(
      context,
      title: deleteEntryQuestion,
      text: deleteEntryText,
      action: deleteEntryLabel,
    );
    if (!sure || !mounted) return;
    await _send(
      () => _controller.save(
        (repository) =>
            repository.deleteEntry(id: entry.id, version: entry.version),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final accountId = _accountId;
    final entry = widget.entry;
    final label = _takeOut ? takeOutLabel : putAsideLabel;
    final tooMuch = _takeOut && _amount.value > _saved;
    final day = isSameDay(_date, _today)
        ? 'Oggi, ${dayMonth(_date)}'
        : _date.year == _today.year
        ? dayMonth(_date)
        : dayMonthYear(_date);
    return InvestmentSheet(
      children: [
        SheetTitle(label, subtitle: widget.bank.name),
        Semantics(
          liveRegion: true,
          child: Text(
            Money(_amount.value).format(),
            style: theme.textTheme.displaySmall?.amount,
          ),
        ),
        EntryGroup(
          children: [
            _Choice(
              title: entryAccountLabel,
              value: snapshot == null
                  ? chooseAccountText
                  : accountName(snapshot.accounts, accountId) ??
                        chooseAccountText,
              icon: Symbols.arrow_drop_down_rounded,
              onTap: _saving ? null : () => unawaited(_chooseAccount()),
            ),
            _Choice(
              title: entryDayLabel,
              value: day,
              icon: Symbols.calendar_today_rounded,
              onTap: _saving ? null : () => unawaited(_chooseDay()),
            ),
          ],
        ),
        Text(_takeOut ? takeOutNote : putAsideNote, style: small),
        Center(
          child: SizedBox(
            width: 280,
            child: NumericKeypad(
              onDigit: (digit) => _type(_amount.digit(digit)),
              onDecimalSeparator: _amount.hasSeparator
                  ? null
                  : () => _type(_amount.separator()),
              onBackspace: _amount.text.isEmpty
                  ? null
                  : () => _type(_amount.backspace()),
            ),
          ),
        ),
        if (tooMuch)
          SheetError(tooMuchText(_saved))
        else if (_error case final error?)
          SheetError(error),
        FilledButton(
          onPressed:
              _saving || accountId == null || _amount.value == 0 || tooMuch
              ? null
              : () => unawaited(_save(accountId)),
          child: Text(entry == null ? label : saveEntryLabel),
        ),
        if (entry != null)
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: _saving ? null : () => unawaited(_delete(entry)),
            child: const Text(deleteEntryLabel),
          ),
      ],
    );
  }
}

/// A choice of the sheet: what it is over what is chosen.
class _Choice extends StatelessWidget {
  const new({
    required this.title,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: DetailEntry.minHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 6,
                ),
                child: Row(
                  spacing: AppSpacing.sm,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: variant,
                            ),
                          ),
                          Text(value, style: theme.textTheme.bodyLarge),
                        ],
                      ),
                    ),
                    Icon(icon, color: variant),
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
