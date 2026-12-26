import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show InvestmentSheet, NumberField;
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the form (`docs/spec/riepilogo-saldi.md`, C4).
const newPiggyBankTitle = 'Nuovo salvadanaio';
const editPiggyBankTitle = 'Modifica';
const piggyBankNameLabel = 'Nome';
const piggyBankTargetLabel = 'Obiettivo (facoltativo)';
const piggyBankMembersLabel = 'Membri';
const piggyBankMembersNote =
    'I membri vedono quanto ha messo ciascuno, mai i saldi dei conti.';
const removedMemberNote =
    'Chi togli non lo vede più. Quello che ha messo resta nel totale.';
const createLabel = 'Crea';
const savePiggyBankLabel = 'Salva';
const _maxName = 40;

/// What is typed in the form, shared by the screen of a new piggy bank and
/// by the sheet of one to change.
class _Typed {
  new(this.bank);

  /// Null for a new one.
  final PiggyBank? bank;

  late final name = TextEditingController(text: bank?.name);
  late final target = TextEditingController(
    text: switch (bank?.targetCents) {
      final cents? => typedCents(cents),
      null => '',
    },
  );

  /// The members besides the own one, that is always there.
  late final Set<String> members = {...?bank?.memberIds};

  int? get targetCents =>
      target.text.isEmpty ? null : tryParseCents(target.text);

  bool get valid =>
      name.text.trim().isNotEmpty &&
      (target.text.isEmpty || (targetCents ?? 0) > 0);

  void dispose() {
    name.dispose();
    target.dispose();
  }
}

/// Name, target and, with two members or more, who shares it.
class _Fields extends StatelessWidget {
  const new({
    required this.typed,
    required this.snapshot,
    required this.onChanged,
    this.autofocus = false,
  });

  final _Typed typed;
  final FinanceSnapshot? snapshot;
  final VoidCallback onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final snapshot = this.snapshot;
    final others = [
      if (snapshot != null)
        for (final member in snapshot.members.values)
          if (member.active && member.id != snapshot.memberId) member,
    ]..sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    final removed =
        typed.bank?.memberIds.any(
          (id) => id != snapshot?.memberId && !typed.members.contains(id),
        ) ??
        false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.lg,
      children: [
        TextField(
          controller: typed.name,
          autofocus: autofocus,
          textCapitalization: TextCapitalization.sentences,
          maxLength: _maxName,
          decoration: const InputDecoration(
            labelText: piggyBankNameLabel,
            counterText: '',
          ),
          onChanged: (_) => onChanged(),
        ),
        NumberField(
          controller: typed.target,
          label: piggyBankTargetLabel,
          decimals: 2,
          euros: true,
          onChanged: (_) => onChanged(),
        ),
        if (others.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xs,
            children: [
              Text(piggyBankMembersLabel, style: small),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  // Always there: who sees it is a member of it.
                  Opacity(
                    opacity: 0.7,
                    child: IgnorePointer(
                      child: FilterChip(
                        selected: true,
                        showCheckmark: false,
                        avatar: const Icon(Symbols.lock_rounded),
                        label: const Text(
                          'Tu',
                          semanticsLabel: 'Tu, sempre incluso',
                        ),
                        onSelected: (_) {},
                      ),
                    ),
                  ),
                  for (final member in others)
                    FilterChip(
                      selected: typed.members.contains(member.id),
                      label: Text(memberName(snapshot!, member.id)),
                      onSelected: (selected) {
                        if (selected) {
                          typed.members.add(member.id);
                        } else {
                          typed.members.remove(member.id);
                        }
                        onChanged();
                      },
                    ),
                ],
              ),
              Text(
                removed ? removedMemberNote : piggyBankMembersNote,
                style: small,
              ),
            ],
          ),
      ],
    );
  }
}

/// Nuovo salvadanaio (C4.2): saved, its detail opens in its place.
class PiggyBankFormScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PiggyBankFormScreen> createState() =>
      _PiggyBankFormScreenState();
}

class _PiggyBankFormScreenState extends ConsumerState<PiggyBankFormScreen> {
  final _typed = _Typed(null);

  /// The same id when the save goes again: never two piggy banks.
  final String _id = const Uuid().v4();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // The members to choose come from the cache.
    if (ref.read(financeControllerProvider).snapshot == null) {
      unawaited(
        Future.microtask(ref.read(financeControllerProvider.notifier).refresh),
      );
    }
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await ref
        .read(piggyBanksControllerProvider.notifier)
        .save(
          (repository) => repository.save(
            id: _id,
            name: _typed.name.text.trim(),
            targetCents: _typed.targetCents,
            memberIds: _typed.members.toList(),
          ),
        );
    if (!mounted) return;
    if (outcome.saved) return context.go(piggyBankPath(_id));
    setState(() {
      _saving = false;
      _error = piggyBankRefusal(outcome);
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: const Text(newPiggyBankTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          ContentColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.lg,
              children: [
                _Fields(
                  typed: _typed,
                  snapshot: snapshot,
                  autofocus: true,
                  onChanged: () => setState(() => _error = null),
                ),
                if (_error case final error?) SheetError(error),
                FilledButton(
                  onPressed: _saving || !_typed.valid
                      ? null
                      : () => unawaited(_save()),
                  child: const Text(createLabel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Modifica" of C4.1: name, target and members of [bank]. It pops true
/// when saved.
class PiggyBankEditSheet extends ConsumerStatefulWidget {
  const new({required this.bank, super.key});

  final PiggyBank bank;

  @override
  ConsumerState<PiggyBankEditSheet> createState() => _PiggyBankEditSheetState();
}

class _PiggyBankEditSheetState extends ConsumerState<PiggyBankEditSheet> {
  late final _typed = _Typed(widget.bank);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final bank = widget.bank;
    final outcome = await ref
        .read(piggyBanksControllerProvider.notifier)
        .save(
          (repository) => repository.save(
            id: bank.id,
            version: bank.version,
            name: _typed.name.text.trim(),
            targetCents: _typed.targetCents,
            memberIds: _typed.members.toList(),
          ),
        );
    if (!mounted) return;
    if (outcome.saved) return Navigator.of(context).pop(true);
    setState(() {
      _saving = false;
      _error = piggyBankRefusal(outcome);
    });
  }

  @override
  Widget build(BuildContext context) => InvestmentSheet(
    children: [
      SheetTitle(editPiggyBankTitle, subtitle: widget.bank.name),
      _Fields(
        typed: _typed,
        snapshot: ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ),
        onChanged: () => setState(() => _error = null),
      ),
      if (_error case final error?) SheetError(error),
      FilledButton(
        onPressed: _saving || !_typed.valid ? null : () => unawaited(_save()),
        child: const Text(savePiggyBankLabel),
      ),
    ],
  );
}
