import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/amount_input.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/amount_field.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/classification/refusal_texts.dart';
import 'package:homemade/features/finance/detail/advance_sheet.dart'
    show NewPersonDialog, PersonChoice;
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/debt_model.dart'
    show contactName;
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show MovementDateDialog, dayOf;
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart';
import 'package:homemade/features/finance/detail/refused_notices.dart'
    show appMessengerProvider;
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/detail/tag_sheet.dart';
import 'package:homemade/features/finance/manual_entry/entry_sheets.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/manual_entry/queued_movements.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show transactionsPath;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// The path of F2 for [kind]; with [edit] the new movement still in the
/// queue that it changes.
String newMovementPath(MovementKind kind, {String? edit}) =>
    '/finance/new/${kind.key}${edit == null ? '' : '?edit=$edit'}';

/// The order of the accounts in the sheets: the cash, the manual accounts,
/// then the others, each by name.
int _accountOrder(CachedAccount account) => switch (account.kind) {
  'cash' => 0,
  'manual' => 1,
  _ => 2,
};

/// Nuovo movimento (F2, `docs/spec/inserimento.md`): the kind, the amount
/// with the keyboard, the fields of the kind, "Salva e nuovo" and "Salva".
/// The movement goes through the queue of the device: it saves also
/// offline. With [editId] it changes a new movement still in the queue (E1
/// "Modifica", "Correggi"), without "Salva e nuovo".
class NewMovementScreen extends ConsumerStatefulWidget {
  const new({required this.kind, this.editId, super.key});

  final MovementKind kind;
  final String? editId;

  @override
  ConsumerState<NewMovementScreen> createState() => _NewMovementScreenState();
}

class _NewMovementScreenState extends ConsumerState<NewMovementScreen> {
  late MovementKind _kind = widget.kind;
  late String _id = widget.editId ?? _newId();
  late String _pairId = _newId();

  final _amount = AmountController();
  final _amountFocus = FocusNode();
  String? _categoryId;
  String? _description;
  ShareChoice _shares = const PayerOnlyShares();

  /// Who paid, when another member did.
  String? _payer;

  /// The person outside the household who paid for the own member
  /// (`docs/spec/debiti.md`).
  String? _creditor;
  String? _accountId;
  String? _toAccountId;
  late DateTime _date = dateOnly(ref.read(wallClockProvider)());
  String? _time;
  List<String> _tags = const [];

  /// A message under the date: it went back to today.
  String? _dateNote;
  bool _saving = false;

  static String _newId() => const Uuid().v4();

  FinanceController get _controller =>
      ref.read(financeControllerProvider.notifier);

  bool get _editing => widget.editId != null;

  @override
  void initState() {
    super.initState();
    final editId = widget.editId;
    if (editId == null) {
      _leaveIfNotStarted();
      return;
    }
    final op = movementOps(ref.read(financeControllerProvider).ops)
        .where((op) => op.lineId == editId)
        .firstOrNull;
    if (op == null) return;
    final movement = ManualMovement.decode(op.state);
    _kind = movement.kind;
    _amount.cents = movement.cents;
    _categoryId = movement.categoryId;
    _description = movement.counterparty;
    _shares = movement.shares ?? const PayerOnlyShares();
    _payer = movement.paidBy;
    _creditor = movement.creditorId;
    _accountId = movement.accountId;
    _toAccountId = movement.toAccountId;
    _pairId = movement.pairId ?? _pairId;
    _date = DateTime.parse(movement.date);
    _time = movement.time;
    _tags = movement.tagIds;
  }

  @override
  void dispose() {
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  /// Before the start of the household F2 does not open
  /// (`docs/spec/inserimento.md`, F1): the "+" checks it itself, a shortcut
  /// of the icon arrives here, also before the cache is read.
  void _leaveIfNotStarted() {
    ProviderSubscription<FinanceSnapshot?>? listening;
    var checked = false;
    void check(FinanceSnapshot? snapshot) {
      if (checked || snapshot == null || !mounted) return;
      checked = true;
      listening?.close();
      final start = DateTime.parse(snapshot.householdStartDate);
      if (!_today.isBefore(start)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(appMessengerProvider).currentState
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(notStartedSnack(dayMonth(start))),
              behavior: SnackBarBehavior.floating,
            ),
          );
        _close();
      });
    }

    listening = ref.listenManual(
      financeControllerProvider.select((finance) => finance.snapshot),
      (_, snapshot) => check(snapshot),
      fireImmediately: true,
    );
    if (checked) listening.close();
  }

  int get _cents => _amount.cents;

  DateTime get _today => dateOnly(ref.read(wallClockProvider)());

  String get _day => dayOf(_date);

  String _payerOf(FinanceSnapshot snapshot) => _payer ?? snapshot.memberId;

  bool _otherPayer(FinanceSnapshot snapshot) =>
      _kind == MovementKind.expense &&
      _payer != null &&
      _payer != snapshot.memberId;

  /// Whether the expense goes on no own account: another member, or a person
  /// outside the household, paid it.
  bool _withoutAccount(FinanceSnapshot snapshot) =>
      _creditor != null || _otherPayer(snapshot);

  /// The start date of who pays: the days before it are off.
  DateTime _firstDay(FinanceSnapshot snapshot) => DateTime.parse(
    snapshot.members[_payerOf(snapshot)]?.startDate ?? snapshot.memberStartDate,
  );

  String? _cashId(FinanceSnapshot snapshot) => snapshot.accounts.values
      .where((account) => account.kind == 'cash' && !account.archived)
      .firstOrNull
      ?.id;

  String? _account(FinanceSnapshot snapshot) =>
      _withoutAccount(snapshot) ? null : _accountId ?? _cashId(snapshot);

  /// The members with a share: who pays alone for "Mia".
  Set<String> _holders(FinanceSnapshot snapshot) => targetWeights(
    _shares,
    SplitTarget(total: _cents, payer: _payerOf(snapshot), dates: [_day]),
    snapshot,
  ).keys.toSet();

  /// Whether other members than the own one have a share: then the
  /// category and the tags must be shared.
  bool _shared(FinanceSnapshot snapshot) =>
      _holders(snapshot).any((member) => member != snapshot.memberId);

  /// What blocks "Salva", in `error` under the fields.
  String? _problem(FinanceSnapshot snapshot) {
    if (_date.isBefore(_firstDay(snapshot))) {
      return movementRefusalSnack('movement_before_start_date');
    }
    if (_kind == MovementKind.transfer) return null;
    if (_shares case CustomShares(:final weights)) {
      for (final id in weights.keys) {
        final member = snapshot.members[id];
        if (member == null) continue;
        final name = memberName(snapshot, id);
        if (!member.active) {
          return movementRefusalSnack(memberNotEligible, memberName: name);
        }
        if (member.startDate.compareTo(_day) > 0) {
          return '$name entra nella casa il '
              '${dayMonth(DateTime.parse(member.startDate))}: togli la sua '
              "quota o scegli un'altra data";
        }
      }
    }
    if (!_shared(snapshot)) return null;
    final category = snapshot.categories[_categoryId];
    if (category?.systemKey == 'cash_difference') {
      return movementRefusalSnack('shared_line_cash_difference');
    }
    if (category?.scope == 'personal') {
      return movementRefusalSnack('shared_line_personal_category');
    }
    if (_tags.any((id) => snapshot.tags[id]?.scope == 'personal')) {
      return movementRefusalSnack('shared_line_personal_tag');
    }
    return null;
  }

  bool _complete(FinanceSnapshot snapshot) {
    if (_cents <= 0 || _problem(snapshot) != null) return false;
    if (_kind == MovementKind.transfer) {
      final from = snapshot.accounts[_accountId];
      final to = snapshot.accounts[_toAccountId];
      return from != null &&
          to != null &&
          from.id != to.id &&
          (isManualAccount(from) || isManualAccount(to));
    }
    return _categoryId != null &&
        (_withoutAccount(snapshot) || _account(snapshot) != null);
  }

  ManualMovement _movement(FinanceSnapshot snapshot) {
    final transfer = _kind == MovementKind.transfer;
    return ManualMovement(
      id: _id,
      kind: _kind,
      cents: _cents,
      date: _day,
      time: _time,
      accountId: transfer ? _accountId : _account(snapshot),
      toAccountId: transfer ? _toAccountId : null,
      pairId: transfer ? _pairId : null,
      paidBy: _otherPayer(snapshot) ? _payer : null,
      creditorId: _kind == MovementKind.expense ? _creditor : null,
      categoryId: transfer ? null : _categoryId,
      shares: transfer ? null : _shares,
      tagIds: transfer ? const [] : _tags,
      counterparty: transfer ? null : _description,
    );
  }

  /// "Spesa · 24,00 € · 6 dic": the line under the titles of the sheets.
  String _subtitle() =>
      '${_kind.label} · ${Money(_cents).format()} · ${dayMonth(_date)}';

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(transactionsPath);
    }
  }

  /// Another kind keeps the amount and the date; the fields it does not
  /// have empty.
  void _changeKind(MovementKind kind) => setState(() {
    if (kind == _kind) return;
    final wasTransfer = _kind == MovementKind.transfer;
    _kind = kind;
    _categoryId = null;
    if (kind == MovementKind.transfer) {
      _description = null;
      _shares = const PayerOnlyShares();
      _payer = null;
      _creditor = null;
      _tags = const [];
      _accountId = null;
      _toAccountId = null;
    } else {
      if (kind == MovementKind.income) {
        _payer = null;
        _creditor = null;
      }
      if (wasTransfer) {
        _accountId = null;
        _toAccountId = null;
      }
    }
  });

  Future<void> _chooseCategory(FinanceSnapshot snapshot) async {
    _amountFocus.unfocus();
    final chosen = await showCategorySheet(
      context,
      snapshot: snapshot,
      kind: _kind.key,
      shared: _shared(snapshot),
      subtitle: _subtitle(),
      selected: _categoryId,
    );
    if (chosen != null && mounted) setState(() => _categoryId = chosen);
  }

  Future<void> _chooseDescription() async {
    _amountFocus.unfocus();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => _DescriptionDialog(initial: _description ?? ''),
    );
    if (text == null || !mounted) return;
    setState(() => _description = text.trim().isEmpty ? null : text.trim());
  }

  Future<void> _chooseShares(FinanceSnapshot snapshot) async {
    _amountFocus.unfocus();
    final chosen = await showGroupSplitSheet(
      context,
      snapshot: snapshot,
      target: SplitTarget(
        total: _cents,
        payer: _payerOf(snapshot),
        dates: [_day],
        payerNote: switch (_creditor) {
          final id? => paidByNote(contactName(snapshot, id)),
          null => paidNote,
        },
      ),
      current: _shares,
      subtitle: _subtitle(),
    );
    if (chosen != null && mounted) setState(() => _shares = chosen);
  }

  Future<void> _choosePayer(FinanceSnapshot snapshot) async {
    _amountFocus.unfocus();
    var chosen = await showPayerSheet(
      context,
      snapshot: snapshot,
      selected: _creditor ?? _payerOf(snapshot),
      date: _day,
      subtitle: _subtitle(),
      online: ref.read(financeControllerProvider).reachable,
    );
    if (chosen == newPersonId && mounted) {
      final person = await showDialog<PersonChoice>(
        context: context,
        builder: (context) => const NewPersonDialog(),
      );
      chosen = person?.id;
    }
    if (chosen == null || !mounted) return;
    if (!snapshot.members.containsKey(chosen)) {
      // Who owes the money is the own member: their dates.
      setState(() {
        _creditor = chosen;
        _payer = null;
        _dateNote = null;
      });
      return;
    }
    final member = chosen;
    setState(() {
      _creditor = null;
      _payer = member == snapshot.memberId ? null : chosen;
      _dateNote = null;
      // The limits of the date are now those of who pays.
      final first = _firstDay(snapshot);
      if (_date.isBefore(first)) {
        _date = _today;
        _dateNote =
            'La data torna a oggi: ${memberName(snapshot, member)} è nella '
            'casa dal ${dayMonth(first)}.';
      }
    });
  }

  Future<void> _chooseAccount(FinanceSnapshot snapshot) async {
    _amountFocus.unfocus();
    final accounts = [
      for (final account in snapshot.accounts.values)
        if (isManualAccount(account) && !account.archived) account,
    ]..sort(_compare(snapshot));
    final chosen = await showChoiceSheet(
      context,
      title: 'Conto',
      subtitle: _subtitle(),
      selected: _account(snapshot),
      options: [
        for (final account in accounts)
          SheetOption(
            id: account.id,
            name: accountLabel(snapshot.accounts.values, account),
          ),
      ],
    );
    if (chosen != null && mounted) setState(() => _accountId = chosen);
  }

  int Function(CachedAccount, CachedAccount) _compare(
    FinanceSnapshot snapshot,
  ) => (a, b) {
    final order = _accountOrder(a).compareTo(_accountOrder(b));
    if (order != 0) return order;
    return accountLabel(
      snapshot.accounts.values,
      a,
    ).compareTo(accountLabel(snapshot.accounts.values, b));
  };

  /// Da or A of a transfer: the own accounts not archived; with a linked
  /// account on the other side, the other linked ones are off.
  Future<void> _chooseSide(
    FinanceSnapshot snapshot, {
    required bool from,
  }) async {
    _amountFocus.unfocus();
    final other = snapshot.accounts[from ? _toAccountId : _accountId];
    final otherLinked = other != null && !isManualAccount(other);
    final accounts = [
      for (final account in snapshot.accounts.values)
        if (!account.archived) account,
    ]..sort(_compare(snapshot));
    final chosen = await showChoiceSheet(
      context,
      title: from ? 'Da' : 'A',
      subtitle: _subtitle(),
      selected: from ? _accountId : _toAccountId,
      options: [
        for (final account in accounts)
          SheetOption(
            id: account.id,
            name: accountLabel(snapshot.accounts.values, account),
            note: otherLinked && !isManualAccount(account)
                ? linkedAccountNote
                : null,
          ),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (from) {
        _accountId = chosen;
        if (_toAccountId == chosen) _toAccountId = null;
      } else {
        _toAccountId = chosen;
        if (_accountId == chosen) _accountId = null;
      }
    });
  }

  Future<void> _chooseDate(FinanceSnapshot snapshot) async {
    _amountFocus.unfocus();
    final first = _firstDay(snapshot);
    final today = _today;
    if (today.isBefore(first)) return;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) =>
          MovementDateDialog(initial: _date, first: first, last: today),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = dateOnly(picked);
      _dateNote = null;
    });
  }

  Future<void> _chooseTime() async {
    _amountFocus.unfocus();
    final text = await askTime(context, _time);
    if (text == null || !mounted) return;
    setState(() => _time = text.isEmpty ? null : text);
  }

  Future<void> _chooseTags(FinanceSnapshot snapshot) async {
    _amountFocus.unfocus();
    final chosen = await showTagSheet(
      context,
      snapshot: snapshot,
      shared: _shared(snapshot),
      selected: _tags,
      subtitle: _subtitle(),
    );
    if (chosen != null && mounted) setState(() => _tags = chosen);
  }

  Future<void> _save(FinanceSnapshot snapshot, {required bool again}) async {
    if (_saving || !_complete(snapshot)) return;
    setState(() => _saving = true);
    final outcome = await _controller.saveMovement(_movement(snapshot));
    if (!mounted) return;
    setState(() => _saving = false);
    switch (outcome.status) {
      case MovementSaved.refused:
        // F2 stays open with its data.
        _snack(movementRefusalSnack(outcome.error));
      case MovementSaved.saved || MovementSaved.queued:
        final text = outcome.status == MovementSaved.saved
            ? savedSnack
            : queuedSnack;
        if (again && !_editing) {
          // Kind, date, account and "Pagato da" stay.
          setState(() {
            _id = _newId();
            _pairId = _newId();
            _amount.clear();
            _categoryId = null;
            _description = null;
            _time = null;
            _shares = const PayerOnlyShares();
            _tags = const [];
          });
          openKeyboard(_amountFocus);
          _snack(text);
        } else {
          _snack(text);
          _close();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(financeControllerProvider).snapshot;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Chiudi',
          icon: const Icon(Symbols.close_rounded),
          onPressed: _close,
        ),
        title: Text(_editing ? editMovementTitle : newMovementTitle),
      ),
      body: snapshot == null
          ? const Center(child: CircularProgressIndicator())
          : _body(context, snapshot),
    );
  }

  Widget _body(BuildContext context, FinanceSnapshot snapshot) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final income = _kind == MovementKind.income;
    final problem = _problem(snapshot);
    final complete = _complete(snapshot);
    final notes = <String>[..._notes(snapshot)];

    Widget note(String text, {bool error = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Icon(
          error ? Symbols.error_rounded : Symbols.info_rounded,
          size: 16,
          color: error ? scheme.error : variant,
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: error ? scheme.error : variant,
            ),
          ),
        ),
      ],
    );

    return SafeArea(
      top: false,
      child: ContentColumn(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screenMargin,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.sm,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: SegmentedButton<MovementKind>(
                          showSelectedIcon: false,
                          segments: [
                            for (final kind in MovementKind.values)
                              ButtonSegment(
                                value: kind,
                                label: Text(kind.label),
                              ),
                          ],
                          selected: {_kind},
                          onSelectionChanged: _editing
                              ? null
                              : (selected) => _changeKind(selected.single),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.xs,
                        ),
                        child: AmountField(
                          controller: _amount,
                          focusNode: _amountFocus,
                          label: amountLabel,
                          autofocus: !_editing,
                          sign: income ? '+' : '',
                          color: income ? context.appColors.credito : null,
                          style: theme.textTheme.displaySmall,
                          onChanged: () => setState(() {}),
                        ),
                      ),
                      EntryGroup(children: _fields(snapshot)),
                      if (_dateNote case final text?) note(text),
                      for (final text in notes) note(text),
                      if (problem != null) note(problem, error: true),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  spacing: AppSpacing.sm,
                  children: [
                    if (!_editing)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: complete && !_saving
                              ? () => unawaited(_save(snapshot, again: true))
                              : null,
                          child: const Text(saveAndNewLabel),
                        ),
                      ),
                    Expanded(
                      child: FilledButton(
                        onPressed: complete && !_saving
                            ? () => unawaited(_save(snapshot, again: false))
                            : null,
                        child: const Text(saveLabel),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The notes under the fields: who else sees an expense paid by another
  /// member, the bank side of a transfer.
  List<String> _notes(FinanceSnapshot snapshot) {
    if (_creditor case final id?) {
      return [creditorNote(contactName(snapshot, id), Money(_cents).format())];
    }
    if (_otherPayer(snapshot)) {
      return [otherPayerNote(memberName(snapshot, _payer!))];
    }
    if (_kind != MovementKind.transfer) return const [];
    final from = snapshot.accounts[_accountId];
    final to = snapshot.accounts[_toAccountId];
    if (from == null || to == null) return const [];
    String name(CachedAccount account) =>
        accountLabel(snapshot.accounts.values, account);
    if (isManualAccount(from) && !isManualAccount(to)) {
      return [depositNote(name(to))];
    }
    if (!isManualAccount(from) && isManualAccount(to)) {
      return [withdrawalNote(name(from))];
    }
    return const [];
  }

  List<Widget> _fields(FinanceSnapshot snapshot) {
    final many = manyMembers(snapshot);
    final accounts = snapshot.accounts;
    final dateText = isSameDay(_date, _today)
        ? 'Oggi, ${dayMonth(_date)}'
        : dayMonth(_date);
    final date = DetailEntry(
      icon: Symbols.calendar_today_rounded,
      title: 'Data',
      value: dateText,
      strongValue: true,
      onTap: () => unawaited(_chooseDate(snapshot)),
    );
    final time = DetailEntry(
      icon: Symbols.schedule_rounded,
      title: timeTitle,
      value: _time ?? optionalValue,
      strongValue: _time != null,
      onTap: () => unawaited(_chooseTime()),
    );
    if (_kind == MovementKind.transfer) {
      return [
        DetailEntry(
          icon: Symbols.logout_rounded,
          title: 'Da',
          value: accountName(accounts, _accountId) ?? chooseValue,
          strongValue: _accountId != null,
          onTap: () => unawaited(_chooseSide(snapshot, from: true)),
        ),
        DetailEntry(
          icon: Symbols.login_rounded,
          title: 'A',
          value: accountName(accounts, _toAccountId) ?? chooseValue,
          strongValue: _toAccountId != null,
          onTap: () => unawaited(_chooseSide(snapshot, from: false)),
        ),
        date,
        time,
      ];
    }
    final category = categoryLabel(snapshot, _categoryId);
    final other = _withoutAccount(snapshot);
    return [
      DetailEntry(
        icon: Symbols.category_rounded,
        title: 'Categoria',
        value: category ?? chooseValue,
        strongValue: category != null,
        onTap: () => unawaited(_chooseCategory(snapshot)),
      ),
      DetailEntry(
        icon: Symbols.notes_rounded,
        title: descriptionTitle,
        value: _description ?? optionalValue,
        strongValue: _description != null,
        onTap: () => unawaited(_chooseDescription()),
      ),
      if (many)
        DetailEntry(
          icon: Symbols.group_rounded,
          title: 'Ripartizione',
          value: sharingLabel(snapshot, _payerOf(snapshot), _holders(snapshot)),
          strongValue: true,
          onTap: () => unawaited(_chooseShares(snapshot)),
        ),
      if (_kind == MovementKind.expense)
        DetailEntry(
          icon: Symbols.person_rounded,
          title: payerTitle,
          value: switch (_creditor) {
            final id? => contactName(snapshot, id),
            null => memberName(snapshot, _payerOf(snapshot)),
          },
          strongValue: true,
          onTap: () => unawaited(_choosePayer(snapshot)),
        ),
      DetailEntry(
        icon: Symbols.account_balance_wallet_rounded,
        title: 'Conto',
        value: other
            ? noAccountValue
            : accountName(accounts, _account(snapshot)) ?? chooseValue,
        strongValue: !other,
        onTap: other ? null : () => unawaited(_chooseAccount(snapshot)),
      ),
      date,
      time,
      DetailEntry(
        icon: Symbols.sell_rounded,
        title: 'Tag',
        value: _tags.isEmpty ? optionalTagsValue : tagsLabel(snapshot, _tags),
        strongValue: _tags.isNotEmpty,
        onTap: () => unawaited(_chooseTags(snapshot)),
      ),
    ];
  }
}

/// The description of a new movement, at most 200 characters.
class _DescriptionDialog extends StatefulWidget {
  const new({required this.initial});

  final String initial;

  @override
  State<_DescriptionDialog> createState() => _DescriptionDialogState();
}

class _DescriptionDialogState extends State<_DescriptionDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text(descriptionTitle),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 200,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(hintText: optionalValue),
      onSubmitted: (text) => Navigator.of(context).pop(text),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text('OK'),
      ),
    ],
  );
}
