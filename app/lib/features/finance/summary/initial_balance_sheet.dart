import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/accounts/account_detail_screen.dart'
    show needsConnectionText;
import 'package:homemade/features/finance/accounts/amount_sheet.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/summary/payment_sheet.dart'
    show changedByOtherText;
import 'package:homemade/features/finance/summary/summary_controller.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/finance/summary/typed_amount.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of C6 (`docs/spec/riepilogo-saldi.md`, C6).
const initialBalanceTitle = 'Saldo iniziale tra i membri';
const noBalanceLabel = 'Nessun saldo da riportare';
const creditLabel = 'credito';
const debitLabel = 'debito';
const initialSavedSnack = 'Saldo iniziale salvato';
const zeroSumNote =
    'Deve fare 0,00 € per salvare. Compaiono solo i membri con la data di '
    'inizio della casa.';

/// "Quanto vi dovevate al 1° marzo, la data di inizio della casa? Per
/// esempio il saldo di Tricount."
String initialQuestion(DateTime start) =>
    'Quanto vi dovevate al ${start.day == 1 ? '1°' : '${start.day}'} '
    '${italianMonth(start)}, la data di inizio della casa? Per esempio il '
    'saldo di Tricount.';

/// "Bruno doveva a me" / "Io dovevo a Bruno".
String owedMeLabel(String name) => '$name doveva a me';
String iOwedLabel(String name) => 'Io dovevo a $name';

/// "Il tuo saldo iniziale: −15,20 € · quello di Bruno: +15,20 €".
String initialEffectText(int own, String name) =>
    'Il tuo saldo iniziale: ${Money(own).format(sign: MoneySign.always)} · '
    'quello di $name: ${Money(-own).format(sign: MoneySign.always)}';

/// The text of a refusal of `set_initial_balances`.
String initialRefusalText(String? key) => switch (key) {
  'initial_balance_not_zero_sum' => 'La somma deve fare 0,00 €',
  'member_not_eligible' =>
    'Un membro non può avere un saldo iniziale: aggiorna e riprova',
  _ => 'Non è stato possibile salvare. Riprova.',
};

/// The members who can have an opening balance: active, with the start
/// date of the household.
List<SummaryMember> initialMembers(SummaryData data) => [
  for (final member in data.activeMembers)
    if ((member.id == data.memberId
            ? data.memberStartDate
            : member.startDate ?? data.householdStartDate) ==
        data.householdStartDate)
      member,
];

/// C6 Saldo iniziale tra i membri: a sheet with a route
/// (`/finance/summary/initial-balance`). With the own member and one more,
/// "Bruno doveva a me" / "Io dovevo a Bruno" and one amount; otherwise an
/// amount with "credito" / "debito" for each member who can have one, and
/// "Salva" only when the sum is zero. Only with the network.
class InitialBalanceSheet extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<InitialBalanceSheet> createState() =>
      _InitialBalanceSheetState();
}

class _InitialBalanceSheetState extends ConsumerState<InitialBalanceSheet> {
  /// The balances as read when the sheet opened: their versions say
  /// whether another member changed them since.
  Map<String, InitialBalance>? _saved;

  /// Signed cents by member.
  final _values = <String, int>{};
  TypedAmount _amount = const TypedAmount();
  bool _otherOwedMe = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(summaryControllerProvider).data == null) {
        unawaited(ref.read(summaryControllerProvider.notifier).refresh());
      }
      unawaited(_load());
    });
  }

  Future<void> _load({String? notice}) async {
    try {
      final saved = await ref
          .read(summaryRepositoryProvider)
          .readInitialBalances();
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _values
          ..clear()
          ..addAll({
            for (final MapEntry(:key, :value) in saved.entries)
              key: value.cents,
          });
        _syncPair();
        _notice = notice;
      });
    } on Object catch (error) {
      developer.log(
        'read initial failed: ${remoteErrorCode(error)}',
        name: 'summary',
      );
      if (mounted) setState(() => _error = _failureText(error));
    }
  }

  static String _failureText(Object error) =>
      RemoteFailure.of(error) == RemoteFailure.connection
      ? needsConnectionText
      : initialRefusalText(null);

  /// The other member of the pair, when the sheet has one.
  SummaryMember? _other(SummaryData data) {
    final members = initialMembers(data);
    if (members.length != 2) return null;
    if (!members.any((member) => member.id == data.memberId)) return null;
    return members.firstWhere((member) => member.id != data.memberId);
  }

  /// The pair takes the own saved balance.
  void _syncPair() {
    final data = ref.read(summaryControllerProvider).data;
    if (data == null) return;
    final own = _values[data.memberId] ?? 0;
    _amount = TypedAmount.cents(own);
    _otherOwedMe = own >= 0;
  }

  Map<String, int> _balances(SummaryData data) {
    final other = _other(data);
    if (other != null) {
      final own = _otherOwedMe ? _amount.value : -_amount.value;
      return {data.memberId: own, other.id: -own};
    }
    return {
      for (final member in initialMembers(data))
        member.id: _values[member.id] ?? 0,
    };
  }

  Future<void> _save(Map<String, int> balances) async {
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(summaryRepositoryProvider);
    try {
      // The rule of the conflicts: a version that moved since the sheet
      // opened shows the new values, and nothing is saved.
      final now = await repository.readInitialBalances();
      final before = _saved ?? const <String, InitialBalance>{};
      final changed =
          now.length != before.length ||
          now.entries.any(
            (entry) => before[entry.key]?.version != entry.value.version,
          );
      if (changed) {
        if (!mounted) return;
        setState(() => _saving = false);
        await _load(notice: changedByOtherText);
        return;
      }
      final result = await repository.setInitialBalances(balances);
      if (!mounted) return;
      if (result.saved) {
        unawaited(ref.read(summaryControllerProvider.notifier).refresh());
        context.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(initialSavedSnack),
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }
      setState(() {
        _saving = false;
        _error = initialRefusalText(result.error);
      });
    } on Object catch (error) {
      developer.log(
        'save initial failed: ${remoteErrorCode(error)}',
        name: 'summary',
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _failureText(error);
        });
      }
    }
  }

  Future<void> _typeAmount(SummaryMember member, String name) async {
    final current = _values[member.id] ?? 0;
    final chosen = await showDetailSheet<AmountChoice>(
      context,
      (context) => AmountSheet(title: name, initialCents: current.abs()),
    );
    if (chosen == null || chosen.skipped || !mounted) return;
    setState(
      () => _values[member.id] = current < 0 ? -chosen.cents : chosen.cents,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(summaryControllerProvider);
    final data = state.data;
    if (data == null || _saved == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Center(
            child: _error != null
                ? Text(_error!)
                : const CircularProgressIndicator(),
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final variant = scheme.onSurfaceVariant;
    final online = state.online;
    final other = _other(data);
    final balances = _balances(data);
    final sum = balances.values.fold(0, (sum, cents) => sum + cents);
    final ready = online && !_saving && sum == 0;

    Widget message(String text, {bool error = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Icon(
          error ? Symbols.error_rounded : Symbols.info_rounded,
          size: AppSizes.iconSmall,
          color: error ? scheme.error : variant,
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: error ? scheme.error : variant,
            ),
          ),
        ),
      ],
    );

    final List<Widget> body;
    if (other != null) {
      final name = memberName(data, other.id);
      final amount = _amount;
      body = [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text(owedMeLabel(name))),
            ButtonSegment(value: false, label: Text(iOwedLabel(name))),
          ],
          selected: {_otherOwedMe},
          showSelectedIcon: false,
          onSelectionChanged: _saving
              ? null
              : (chosen) => setState(() => _otherOwedMe = chosen.single),
        ),
        Center(
          child: Semantics(
            liveRegion: true,
            child: Text(
              Money(amount.value).format(),
              style: theme.textTheme.headlineMedium?.amount,
            ),
          ),
        ),
        Text(
          initialEffectText(balances[data.memberId] ?? 0, name),
          style: theme.textTheme.bodyMedium?.copyWith(color: variant),
          textAlign: TextAlign.center,
        ),
        Center(
          child: SizedBox(
            width: 280,
            child: NumericKeypad(
              onDigit: (digit) => setState(() => _amount = amount.digit(digit)),
              onDecimalSeparator: amount.hasSeparator
                  ? null
                  : () => setState(() => _amount = amount.separator()),
              onBackspace: amount.text.isEmpty
                  ? null
                  : () => setState(() => _amount = amount.backspace()),
            ),
          ),
        ),
      ];
    } else {
      body = [
        EntryGroup(
          children: [
            for (final member in initialMembers(data))
              _BalanceRow(
                name: member.id == data.memberId
                    ? youName
                    : memberName(data, member.id),
                cents: _values[member.id] ?? 0,
                enabled: !_saving,
                onAmount: () =>
                    unawaited(_typeAmount(member, memberName(data, member.id))),
                onSign: (credit) => setState(() {
                  final cents = (_values[member.id] ?? 0).abs();
                  _values[member.id] = credit ? cents : -cents;
                }),
              ),
          ],
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            'Somma: ${Money(sum).format(sign: MoneySign.always)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: sum == 0 ? scheme.onSurface : scheme.error,
            ),
          ),
        ),
        message(zeroSumNote),
      ];
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            const SheetTitle(initialBalanceTitle),
            Text(
              initialQuestion(data.householdStartDate),
              style: theme.textTheme.bodyMedium,
            ),
            ...body,
            if (_notice case final notice?) message(notice),
            if (_error case final error?) message(error, error: true),
            if (!online) message(needsConnectionText),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
              ),
              onPressed: ready ? () => unawaited(_save(balances)) : null,
              child: const Text(saveLabel),
            ),
            TextButton(
              onPressed: online && !_saving
                  ? () => unawaited(
                      _save({for (final id in balances.keys) id: 0}),
                    )
                  : null,
              child: const Text(noBalanceLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// A member of C6 with three or more: the name, the amount (a tap types
/// it) and "credito" / "debito".
class _BalanceRow extends StatelessWidget {
  const new({
    required this.name,
    required this.cents,
    required this.enabled,
    required this.onAmount,
    required this.onSign,
  });

  final String name;
  final int cents;
  final bool enabled;
  final VoidCallback onAmount;
  final ValueChanged<bool> onSign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Row(
              children: [
                Expanded(child: Text(name, style: theme.textTheme.bodyLarge)),
                TextButton(
                  onPressed: enabled ? onAmount : null,
                  child: Text(
                    Money(cents).format(sign: MoneySign.always),
                    style: theme.textTheme.titleMedium?.amount.copyWith(
                      color: balanceColor(context, cents),
                    ),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text(creditLabel)),
                  ButtonSegment(value: false, label: Text(debitLabel)),
                ],
                selected: {cents >= 0},
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                onSelectionChanged: enabled
                    ? (chosen) => onSign(chosen.single)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
