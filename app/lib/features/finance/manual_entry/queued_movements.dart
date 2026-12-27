import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/manual_entry/manual_movement.dart';

/// Kinds of account a manual movement can use (`docs/spec/inserimento.md`,
/// section 0).
const manualAccountKinds = {'cash', 'manual'};

/// Whether [account] is the cash or a manual account.
bool isManualAccount(CachedAccount? account) =>
    account != null && manualAccountKinds.contains(account.kind);

/// The operations of the new movements of [ops], in the order they were
/// made.
Iterable<PendingOp> movementOps(List<PendingOp> ops) =>
    ops.where((op) => op.op == OpKind.insertMovement);

/// The operation of the new movement [transactionId] (also the other side
/// of a transfer), if the queue holds one.
PendingOp? movementOpOf(List<PendingOp> ops, String transactionId) {
  for (final op in movementOps(ops)) {
    if (op.lineId == transactionId) return op;
    if (ManualMovement.decode(op.state).pairId == transactionId) return op;
  }
  return null;
}

/// [snapshot] with the new movements of [ops] that the cache does not have
/// yet (`docs/spec/inserimento.md`, "Movimenti non inviati"): a transaction
/// and its classified line for each side on an own cash or manual account,
/// or without account, with the shares as the server would compute them.
/// The line has the id of its transaction. Their ids go in
/// [FinanceSnapshot.queued]: shown in Transactions, never in the totals.
FinanceSnapshot withQueuedMovements(
  FinanceSnapshot snapshot,
  List<PendingOp> ops,
) {
  final pending = [
    for (final op in movementOps(ops))
      if (!snapshot.transactions.containsKey(op.lineId)) op,
  ];
  if (pending.isEmpty) return snapshot;
  final lines = [...snapshot.lines];
  final shares = {...snapshot.shares};
  final tags = {...snapshot.lineTags};
  final transactions = {...snapshot.transactions};
  final queued = <String>{...snapshot.queued};
  final me = snapshot.memberId;

  void side(
    PendingOp op,
    ManualMovement movement, {
    required String id,
    required String? accountId,
    required int cents,
  }) {
    final payer = movement.paidBy ?? me;
    final category = snapshot.categories[movement.categoryId];
    final kind = movement.kind.key;
    transactions[id] = CachedTransaction(
      id: id,
      accountId: accountId,
      source: 'manual',
      paidByMemberId: payer,
      enteredByMemberId: me,
      movementDate: movement.date,
      movementTime: movement.time,
      amountCents: cents,
      currency: 'EUR',
      counterparty: movement.counterparty,
      createdAt: op.createdAt,
      updatedAt: op.createdAt,
      version: 0,
    );
    final line = CachedLine(
      id: id,
      transactionId: id,
      position: 1,
      amountCents: cents,
      kind: kind,
      categoryId: movement.categoryId,
      excludedFromBudget: false,
      deductible730: category?.deductible730Default ?? false,
      movementDate: movement.date,
      movementTime: movement.time,
      counterparty: movement.counterparty,
      paidByMemberId: payer,
      createdAt: op.createdAt,
      updatedAt: op.createdAt,
      version: 0,
    );
    lines.add(line);
    final weights = movement.isTransfer
        ? {payer: '1'}
        : weightsOf(movement.shares ?? const PayerOnlyShares(), line, snapshot);
    shares[id] = weights.isEmpty
        ? const []
        : previewShares(line, weights, snapshot);
    tags[id] = movement.tagIds;
    queued.add(id);
  }

  for (final op in pending) {
    final movement = ManualMovement.decode(op.state);
    switch (movement.kind) {
      case MovementKind.expense:
        side(
          op,
          movement,
          id: movement.id,
          accountId: movement.accountId,
          cents: -movement.cents,
        );
      case MovementKind.income:
        side(
          op,
          movement,
          id: movement.id,
          accountId: movement.accountId,
          cents: movement.cents,
        );
      case MovementKind.transfer:
        final from = snapshot.accounts[movement.accountId];
        final to = snapshot.accounts[movement.toAccountId];
        final fromManual = isManualAccount(from);
        if (fromManual) {
          side(
            op,
            movement,
            id: movement.id,
            accountId: movement.accountId,
            cents: -movement.cents,
          );
        }
        if (isManualAccount(to)) {
          side(
            op,
            movement,
            id: fromManual ? movement.pairId! : movement.id,
            accountId: movement.toAccountId,
            cents: movement.cents,
          );
        }
    }
  }
  return snapshot.copyWith(
    lines: lines,
    shares: shares,
    lineTags: tags,
    transactions: transactions,
    queued: queued,
  );
}
