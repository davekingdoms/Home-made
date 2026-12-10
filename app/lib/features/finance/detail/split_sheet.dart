import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/core/money/split_cents.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/design/share_list.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The shares of E3 while they are chosen (`docs/spec/dettaglio.md`, E3):
/// the members ticked, the shares written by hand and the weights the rest
/// is split by. Every amount is in cents, without the sign of the line.
@immutable
class SplitDraft {
  const new({
    required this.total,
    required this.payer,
    required this.included,
    required this.fixed,
    required this.weights,
    required this.joinedAt,
  });

  /// The amount of the line.
  final int total;
  final String payer;
  final Set<String> included;

  /// The shares written by hand, fixed.
  final Map<String, int> fixed;

  /// Weights of the members, as proportions: the rest is split by them.
  final Map<String, String> weights;

  /// When each member joined, for the ties of the cents.
  final Map<String, DateTime> joinedAt;

  SplitDraft copyWith({
    Set<String>? included,
    Map<String, int>? fixed,
    Map<String, String>? weights,
  }) => SplitDraft(
    total: total,
    payer: payer,
    included: included ?? this.included,
    fixed: fixed ?? this.fixed,
    weights: weights ?? this.weights,
    joinedAt: joinedAt,
  );

  /// The ticked members whose share is not written by hand.
  List<String> get free => [
    for (final member in included)
      if (!fixed.containsKey(member)) member,
  ];

  /// What is left for the members not fixed.
  int get rest =>
      total -
      fixed.entries
          .where((entry) => included.contains(entry.key))
          .fold(0, (sum, entry) => sum + entry.value);

  /// The share of each ticked member.
  Map<String, int> get shares {
    final result = <String, int>{
      for (final MapEntry(:key, :value) in fixed.entries)
        if (included.contains(key)) key: value,
    };
    final free = this.free;
    if (free.isNotEmpty && rest > 0) {
      result.addAll(
        splitCents(rest, {
          for (final member in free)
            member: (
              weight: weights[member] ?? '1',
              joinedAt: joinedAt[member] ?? DateTime.utc(9999),
            ),
        }, payer: payer),
      );
    }
    return result;
  }

  /// "Mancano 3,20 €", "Troppo 3,20 €"; null when the shares add up.
  String? get warning {
    if (included.isEmpty) return null;
    final rest = this.rest;
    if (free.isEmpty) {
      if (rest > 0) return 'Mancano ${Money(rest).format()}';
      if (rest < 0) return 'Troppo ${Money(-rest).format()}';
      return null;
    }
    if (rest <= 0) return 'Troppo ${Money(-rest).format()}';
    return null;
  }

  bool get valid => included.isNotEmpty && warning == null;
}

/// The weights [weights] for [members]: the ones known as they are, a member
/// without one the average of [weights] (the same share in the common case
/// of equal weights).
Map<String, String> withAverage(
  Map<String, String> weights,
  Iterable<String> members,
) {
  final known = [for (final weight in weights.values) weightUnits(weight)];
  final average = known.isEmpty
      ? BigInt.from(10000)
      : known.fold(BigInt.zero, (sum, units) => sum + units) ~/
            BigInt.from(known.length);
  final text = _unitsText(average == BigInt.zero ? BigInt.one : average);
  return {
    ...weights,
    for (final member in members)
      if (!weights.containsKey(member)) member: text,
  };
}

/// Whole ten-thousandths as a decimal number: "1.5", "3120".
String _unitsText(BigInt units) {
  final whole = units ~/ BigInt.from(10000);
  final fraction = (units % BigInt.from(10000)).toString().padLeft(4, '0');
  final trimmed = fraction.replaceFirst(RegExp(r'0+$'), '');
  return trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
}

/// "50%", "40,1%".
String percentOf(int cents, int total) {
  if (total == 0) return '';
  final tenths = (cents * 1000 / total).round();
  final text = tenths % 10 == 0
      ? '${tenths ~/ 10}'
      : '${tenths ~/ 10},${tenths % 10}';
  return '$text%';
}

/// The shortcuts of E3.
enum _Shortcut { mine, all }

/// Opens E3 for [line], whose shares are [shares] now; the choice, or null.
Future<ShareChoice?> showSplitSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required CachedLine line,
  required List<CachedShare> shares,
  required ShareChoice current,
  required bool involvedOnly,
  required String subtitle,
}) => showDetailSheet<ShareChoice>(
  context,
  (context) => SplitSheet(
    snapshot: snapshot,
    line: line,
    shares: shares,
    current: current,
    involvedOnly: involvedOnly,
    subtitle: subtitle,
  ),
);

/// E3: the shortcuts "Mia" and "Con tutti", the result, every member with
/// the share and the tick, "Conferma".
class SplitSheet extends StatefulWidget {
  const new({
    required this.snapshot,
    required this.line,
    required this.shares,
    required this.current,
    required this.involvedOnly,
    required this.subtitle,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final CachedLine line;
  final List<CachedShare> shares;
  final ShareChoice current;

  /// Who is only involved has no "Mia".
  final bool involvedOnly;
  final String subtitle;

  @override
  State<SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends State<SplitSheet> {
  late SplitDraft _draft;

  FinanceSnapshot get _s => widget.snapshot;
  CachedLine get _line => widget.line;
  int get _total => _line.amountCents.abs();

  /// The members who can be ticked at the date of the line.
  late final Set<String> _eligible = {
    for (final member in _s.members.values)
      if (member.active && member.startDate.compareTo(_line.movementDate) <= 0)
        member.id,
  };

  /// The weights of "Con tutti" at the date of the line.
  late final Map<String, String> _defaults = defaultWeightsAt(
    _s,
    _line.movementDate,
  );

  late final Map<String, DateTime> _joined = {
    for (final member in _s.members.keys) member: joinedAtOf(_s, member),
  };

  @override
  void initState() {
    super.initState();
    final weights = weightsOf(widget.current, _line, _s);
    _draft = SplitDraft(
      total: _total,
      payer: _line.paidByMemberId,
      included: {...weights.keys},
      fixed: const {},
      weights: weights,
      joinedAt: _joined,
    );
  }

  void _set(SplitDraft draft) => setState(() => _draft = draft);

  void _mine() => _set(
    _draft.copyWith(
      included: {_line.paidByMemberId},
      fixed: const {},
      weights: {_line.paidByMemberId: '1'},
    ),
  );

  void _all() => _set(
    _draft.copyWith(
      included: {..._defaults.keys},
      fixed: const {},
      weights: _defaults,
    ),
  );

  void _toggle(String member, bool on) {
    final included = {..._draft.included};
    final fixed = {..._draft.fixed}..remove(member);
    var weights = _draft.weights;
    if (on) {
      included.add(member);
      if (!weights.containsKey(member)) {
        // A member who comes in takes the average weight of the others not
        // fixed: the same share when the weights are equal.
        final others = {for (final free in _draft.free) free: ?weights[free]};
        weights = {
          ...weights,
          member: withAverage(others, [member])[member]!,
        };
      }
    } else {
      included.remove(member);
    }
    _set(_draft.copyWith(included: included, fixed: fixed, weights: weights));
  }

  Future<void> _write(String member) async {
    final cents = await showDialog<int>(
      context: context,
      builder: (context) => _AmountDialog(
        name: memberName(_s, member),
        initial: _draft.shares[member] ?? 0,
      ),
    );
    if (cents == null || !mounted) return;
    if (cents == 0) {
      // A share at zero is not allowed: the tick goes.
      _toggle(member, false);
      return;
    }
    _set(_draft.copyWith(fixed: {..._draft.fixed, member: cents}));
  }

  bool get _mineSelected =>
      _draft.fixed.isEmpty &&
      setEquals(_draft.included, {_line.paidByMemberId});

  bool get _allSelected {
    if (_draft.fixed.isNotEmpty || _defaults.isEmpty) return false;
    if (!setEquals(_draft.included, {..._defaults.keys})) return false;
    final defaults = _draft.copyWith(weights: _defaults).shares;
    return mapEquals(defaults, _draft.shares);
  }

  ShareChoice _choice() {
    if (_mineSelected && !widget.involvedOnly) return const PayerOnlyShares();
    if (_allSelected) return const DefaultShares();
    return CustomShares({
      for (final MapEntry(:key, :value) in _draft.shares.entries) key: '$value',
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mine = _mineSelected;
    final all = _allSelected;
    final shares = _draft.shares;
    final warning = _draft.warning;
    final included = _draft.included;
    final custom = included.isNotEmpty && !mine && !all;
    final members = [
      for (final member in _s.members.values)
        if (member.active || _draft.included.contains(member.id)) member,
    ]..sort((a, b) => _joined[a.id]!.compareTo(_joined[b.id]!));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          SheetTitle('Ripartizione', subtitle: widget.subtitle),
          Semantics(
            label: 'Scorciatoie',
            container: true,
            child: SegmentedButton<_Shortcut>(
              expandedInsets: EdgeInsets.zero,
              emptySelectionAllowed: true,
              segments: [
                if (!widget.involvedOnly)
                  const ButtonSegment(
                    value: _Shortcut.mine,
                    label: Text('Mia'),
                  ),
                const ButtonSegment(
                  value: _Shortcut.all,
                  label: Text('Con tutti'),
                ),
              ],
              selected: {
                if (mine && !widget.involvedOnly) _Shortcut.mine,
                if (all) _Shortcut.all,
              },
              onSelectionChanged: (selection) {
                // A tap on the shortcut already chosen keeps it.
                final chosen = selection.firstOrNull;
                if (chosen == _Shortcut.mine) _mine();
                if (chosen == _Shortcut.all) _all();
              },
            ),
          ),
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xs,
                children: [
                  Icon(
                    Symbols.pie_chart_rounded,
                    size: AppSizes.iconSmall,
                    color: scheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (custom)
                          Text(
                            'Personalizzata',
                            style: withWeight(
                              theme.textTheme.bodySmall!,
                              FontWeight.w500,
                            ).copyWith(color: scheme.primary),
                          ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'Risultato: ',
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              TextSpan(
                                text: sharingLabel(
                                  _s,
                                  _line.paidByMemberId,
                                  included,
                                ),
                                style:
                                    withWeight(
                                      theme.textTheme.bodyMedium!,
                                      FontWeight.w500,
                                    ).copyWith(
                                      color: included.isEmpty
                                          ? scheme.error
                                          : scheme.onSurface,
                                    ),
                              ),
                            ],
                          ),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          EntryGroup(
            children: [
              for (final member in members)
                Material(
                  color: scheme.surfaceContainerHigh,
                  child: _memberTile(member, shares),
                ),
            ],
          ),
          if (warning != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: Row(
                  spacing: AppSpacing.xs,
                  children: [
                    Icon(
                      Symbols.error_rounded,
                      size: AppSizes.iconSmall,
                      color: scheme.error,
                    ),
                    Text(
                      warning,
                      style: theme.textTheme.bodyMedium?.listAmount.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              spacing: AppSpacing.xs,
              children: [
                Icon(
                  Symbols.edit_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    'Tocca un importo per cambiare la quota',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.fab),
            ),
            onPressed: _draft.valid
                ? () => Navigator.of(context).pop(_choice())
                : null,
            child: const Text('Conferma'),
          ),
        ],
      ),
    );
  }

  Widget _memberTile(CachedMember member, Map<String, int> shares) {
    final id = member.id;
    final dentro = _draft.included.contains(id);
    final eligible = _eligible.contains(id);
    final notYet =
        member.active && member.startDate.compareTo(_line.movementDate) > 0;
    final cents = shares[id] ?? 0;
    final name = memberName(_s, id);
    final start = DateTime.parse(member.startDate);
    final String? note;
    if (notYet) {
      note = 'Nella casa dal ${start.day} ${_shortMonth(start)}';
    } else if (!member.active) {
      note = formerMember;
    } else if (id == _line.paidByMemberId) {
      note = 'ha pagato';
    } else if (!dentro) {
      note = 'fuori da questa riga';
    } else {
      note = null;
    }
    return MemberShareTile(
      name: name,
      avatar: avatarName(_s, id),
      note: note,
      included: dentro,
      amount: dentro ? Money(cents).format() : '—',
      percent: dentro ? percentOf(cents, _total) : null,
      fixed: dentro && _draft.fixed.containsKey(id),
      enabled: eligible,
      tickLabel: id == _s.memberId
          ? 'Includi te nella ripartizione'
          : 'Includi $name nella ripartizione',
      onToggle: eligible ? (on) => _toggle(id, on) : null,
      onTapAmount: eligible ? () => unawaited(_write(id)) : null,
      onAutomatic: () =>
          _set(_draft.copyWith(fixed: {..._draft.fixed}..remove(id))),
    );
  }
}

String _shortMonth(DateTime date) => const [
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
][date.month - 1];

/// The share of a member in euro, with the keypad. It pops the cents.
class _AmountDialog extends StatefulWidget {
  const new({required this.name, required this.initial});

  final String name;
  final int initial;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  /// What was typed: euros, then optionally a comma and up to two digits.
  String _typed = '';

  int get _cents {
    if (_typed.isEmpty) return widget.initial;
    final [euros, ...rest] = _typed.split(',');
    final cents = rest.isEmpty ? '00' : rest.single.padRight(2, '0');
    return int.parse(euros.isEmpty ? '0' : euros) * 100 + int.parse(cents);
  }

  void _digit(int digit) => setState(() {
    final parts = _typed.split(',');
    if (parts.length == 2 && parts[1].length == 2) return;
    if (parts.length == 1 && parts[0].length >= 7) return;
    _typed = _typed == '0' ? '$digit' : '$_typed$digit';
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Quota di ${widget.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.md,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              Money(_cents).format(),
              style: theme.textTheme.headlineMedium?.amount,
            ),
          ),
          SizedBox(
            width: 280,
            child: NumericKeypad(
              onDigit: _digit,
              onDecimalSeparator: _typed.contains(',')
                  ? null
                  : () => setState(
                      () => _typed = _typed.isEmpty ? '0,' : '$_typed,',
                    ),
              onBackspace: _typed.isEmpty
                  ? null
                  : () => setState(
                      () => _typed = _typed.substring(0, _typed.length - 1),
                    ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_cents),
          child: const Text('Fatto'),
        ),
      ],
    );
  }
}
