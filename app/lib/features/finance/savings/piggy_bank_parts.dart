import 'dart:math' as math;

import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/avatar_stack.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart'
    show SaveFailure, SaveOutcome;
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Texts shared by the screens of the piggy banks
/// (`docs/spec/riepilogo-saldi.md`, C4).
const piggyBanksTitle = 'Salvadanai';
const createPiggyBankLabel = 'Crea un salvadanaio';
const piggyBanksNeedConnection = 'Serve la connessione';
const piggyBankNotSaved = 'Non salvato: riprova';
const piggyBankConflict =
    'È cambiato nel frattempo: chiudi e riprova con i dati nuovi.';

/// Path of C4.
const piggyBanksPath = '/finance/summary/savings';

/// Path of the form of a new one.
const newPiggyBankPath = '$piggyBanksPath/new';

/// Path of the piggy bank [id].
String piggyBankPath(String id) => '$piggyBanksPath/$id';

/// "1.200 €", with the cents only when there are some.
String shortAmount(int cents) =>
    cents % 100 == 0 ? Money(cents).formatRounded() : Money(cents).format();

/// "1.200 di 3.000 €", or "850 € accantonati" without a target.
String progressText(PiggyBank bank) {
  final total = shortAmount(bank.totalCents);
  final target = bank.targetCents;
  if (target == null) return '$total accantonati';
  final number = total.replaceFirst('${Money.symbolSeparator}€', '');
  return '$number di ${shortAmount(target)}';
}

/// "Condiviso con Bruno", "Condiviso con Bruno e Carla".
String sharedWithText(FinanceSnapshot snapshot, PiggyBank bank) {
  final names = [
    for (final id in bank.memberIds)
      if (id != snapshot.memberId) memberName(snapshot, id),
  ];
  final last = names.length > 1 ? ' e ${names.removeLast()}' : '';
  return 'Condiviso con ${names.join(', ')}$last';
}

/// What to say of an [outcome] that did not save.
String piggyBankRefusal(SaveOutcome outcome) => switch (outcome) {
  (saved: _, key: _, failure: SaveFailure.connection) =>
    piggyBanksNeedConnection,
  (saved: _, key: _, failure: SaveFailure.conflict) => piggyBankConflict,
  (saved: _, key: 'not_found', failure: _) =>
    'Non c’è più, o non ne fai più parte.',
  (saved: _, key: 'member_not_eligible', failure: _) =>
    'Un membro scelto non fa più parte della casa.',
  (saved: _, key: 'piggy_bank_last_member', failure: _) =>
    "L'ultimo membro non si toglie: archivia il salvadanaio.",
  (saved: _, key: 'piggy_bank_archived', failure: _) =>
    'È archiviato: ripristinalo prima.',
  (saved: _, key: 'account_not_allowed', failure: _) =>
    'Questo conto non si può usare.',
  (saved: _, key: 'entry_in_future', failure: _) => 'La data è nel futuro.',
  (saved: _, key: 'not_enough_saved', failure: _) =>
    'Non puoi togliere più di quanto hai messo.',
  (saved: _, key: 'line_not_linkable', failure: _) =>
    'Questo movimento non si può collegare.',
  _ => piggyBankNotSaved,
};

/// A bar 8 high: [part] of [whole].
class SavingsBar extends StatelessWidget {
  const new({required this.part, required this.whole, super.key});

  final int part;
  final int whole;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LinearProgressIndicator(
      value: whole <= 0 ? 0 : math.min(1, math.max(0, part / whole)),
      minHeight: 8,
      borderRadius: BorderRadius.circular(4),
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
    ),
  );
}

/// A piggy bank in C4 and in the card of C1: the name, who shares it, how
/// far it is.
class PiggyBankSummary extends StatelessWidget {
  const new({required this.bank, this.snapshot, this.large = true, super.key});

  final PiggyBank bank;

  /// For the avatars of the members; null while it is read.
  final FinanceSnapshot? snapshot;

  /// The name as the title of its own card, in C4.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = this.snapshot;
    final progress = Text(
      progressText(bank),
      style: theme.textTheme.bodySmall?.amount.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: large ? AppSpacing.xs : 6,
      children: [
        Row(
          spacing: AppSpacing.xs,
          children: [
            Expanded(
              child: Text(
                bank.name,
                style: large
                    ? theme.textTheme.titleMedium
                    : theme.textTheme.bodyLarge,
              ),
            ),
            if (!large)
              progress
            else if (bank.shared && snapshot != null)
              AvatarStack(
                names: [
                  for (final id in bank.memberIds) avatarName(snapshot, id),
                ],
                semanticLabel: sharedWithText(snapshot, bank),
              ),
          ],
        ),
        if (bank.targetCents case final target?)
          SavingsBar(part: bank.totalCents, whole: target),
        if (large) progress,
      ],
    );
  }
}
