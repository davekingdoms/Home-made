import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/detail/debt_model.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/detail_text_dialog.dart'
    show timeTitle;
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/manual_entry/new_movement_screen.dart';
import 'package:homemade/features/finance/manual_entry/queued_movements.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The text of the confirmation of "Elimina" of a new movement still on
/// the device.
const deleteQueuedText = 'Non è ancora stato inviato: non verrà salvato.';

/// E1 of a new movement still in the queue of the device
/// (`docs/spec/inserimento.md`, "Movimenti non inviati"): what it holds,
/// "Da inviare" or "Non inviato" with the reason, "Modifica" or
/// "Correggi", which open F2 on it, and "Elimina", which takes it out of
/// the queue. The other actions of E1 wait for the sending.
class QueuedMovementView extends ConsumerWidget {
  const new({required this.transactionId, super.key});

  final String transactionId;

  Future<void> _delete(BuildContext context, WidgetRef ref, String id) async {
    final confirmed = await confirmDanger(
      context,
      title: deleteTitle,
      text: deleteQueuedText,
      action: deleteLabel,
    );
    if (!confirmed) return;
    // E1 leaves on its own, with "Movimento eliminato".
    await ref.read(financeControllerProvider.notifier).removeQueuedMovement(id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    final op = movementOpOf(finance.ops, transactionId);
    if (snapshot == null || op == null) return const SizedBox.shrink();
    final movement = ManualMovement.decode(op.state);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final transaction = snapshot.transactions[transactionId];
    final rejected = op.status == OpStatus.rejected;
    final pending = op.status == OpStatus.pending;
    final title = switch (movement.kind) {
      MovementKind.transfer => MovementKind.transfer.label,
      _ =>
        movement.counterparty ??
            snapshot.categories[movement.categoryId]?.name ??
            movement.kind.label,
    };
    final amount = Money(transaction?.amountCents ?? -movement.cents);
    final edit = newMovementPath(movement.kind, edit: op.lineId);

    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        const SizedBox(height: AppSpacing.md),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          amount.format(sign: MoneySign.always),
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.amount,
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          [longDate(DateTime.parse(movement.date)), ?movement.time].join(', '),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: rejected
              ? const DetailLabel(
                  icon: Symbols.error_rounded,
                  label: notSentLabel,
                  error: true,
                )
              : const DetailLabel(
                  icon: Symbols.schedule_rounded,
                  label: unsentLabel,
                ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (rejected || pending)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.xs,
              children: [
                Text(
                  rejected ? notSentText(op.errorKey) : unsentNote,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: rejected ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: AppSpacing.xs,
                  children: [
                    TextButton(
                      onPressed: () =>
                          unawaited(_delete(context, ref, op.lineId)),
                      child: const Text(deleteLabel),
                    ),
                    FilledButton.tonal(
                      onPressed: () => unawaited(context.push(edit)),
                      child: Text(rejected ? correctLabel : 'Modifica'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        EntryGroup(children: _entries(snapshot, movement)),
      ],
    );
  }

  List<Widget> _entries(FinanceSnapshot snapshot, ManualMovement movement) {
    final date = DetailEntry(
      icon: Symbols.calendar_today_rounded,
      title: 'Data',
      value: longDate(DateTime.parse(movement.date)),
    );
    final time = movement.time == null
        ? null
        : DetailEntry(
            icon: Symbols.schedule_rounded,
            title: timeTitle,
            value: movement.time!,
          );
    final accounts = snapshot.accounts;
    if (movement.isTransfer) {
      return [
        DetailEntry(
          icon: Symbols.logout_rounded,
          title: 'Da',
          value: accountName(accounts, movement.accountId) ?? '',
        ),
        DetailEntry(
          icon: Symbols.login_rounded,
          title: 'A',
          value: accountName(accounts, movement.toAccountId) ?? '',
        ),
        date,
        ?time,
      ];
    }
    final payer = movement.paidBy ?? snapshot.memberId;
    final shares = snapshot.shares[movement.id] ?? const <CachedShare>[];
    return [
      DetailEntry(
        icon: Symbols.category_rounded,
        title: 'Categoria',
        value: categoryLabel(snapshot, movement.categoryId) ?? '',
      ),
      if (manyMembers(snapshot)) ...[
        DetailEntry(
          icon: Symbols.group_rounded,
          title: 'Ripartizione',
          value: sharingLabel(snapshot, payer, {
            for (final share in shares) share.memberId,
          }),
        ),
      ],
      if (movement.kind == MovementKind.expense &&
          (manyMembers(snapshot) || movement.creditorId != null))
        DetailEntry(
          icon: Symbols.person_rounded,
          title: payerTitle,
          value: switch (movement.creditorId) {
            final id? => contactName(snapshot, id),
            null => memberName(snapshot, payer),
          },
        ),
      DetailEntry(
        icon: Symbols.account_balance_wallet_rounded,
        title: 'Conto',
        value: accountName(accounts, movement.accountId) ?? noAccountValue,
      ),
      date,
      ?time,
      if (movement.tagIds.isNotEmpty)
        DetailEntry(
          icon: Symbols.sell_rounded,
          title: 'Tag',
          value: tagsLabel(snapshot, movement.tagIds),
        ),
    ];
  }
}

/// Whether [snapshot] shows [transactionId] as a new movement still on the
/// device.
bool isQueued(FinanceSnapshot? snapshot, String transactionId) =>
    snapshot?.queued.contains(transactionId) ?? false;
