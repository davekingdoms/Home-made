import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/classification/classification_queue.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:material_ui/material_ui.dart';

/// Asks to confirm "Esci" and, if the user confirms, leaves the account:
/// the row of this device and its local id go, then the session. Sign-in
/// (A2) follows, without the message of the expired session.
///
/// The one way out of the account: Account (I2) and the menus of first
/// access (A3) and of the household (A7). Unlock (A1) has no way out: the
/// account is left after the unlock.
///
/// The classifications waiting to be sent try to leave first; if some are
/// still waiting, the confirmation with the red button says they will be
/// lost (`docs/spec/dettaglio.md`, section 1), in place of the usual one.
Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final gate = ref.read(startupGateProvider);
  final waiting = await ref
      .read(financeControllerProvider.notifier)
      .flush()
      .timeout(flushTimeout, onTimeout: () => pendingCount(ref));
  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => waiting > 0
        ? UnsentChangesDialog(count: waiting)
        : const SignOutDialog(),
  );
  if (confirmed ?? false) await gate.signOut();
}

/// Longest wait for the last sending before leaving.
const flushTimeout = Duration(seconds: 8);

/// The operations still waiting to be sent.
int pendingCount(WidgetRef ref) => ref
    .read(financeControllerProvider)
    .ops
    .where((op) => op.status == OpStatus.pending)
    .length;

/// "Esci" with [count] changes not sent yet: the confirmation with the red
/// button. It pops `true` to leave anyway.
class UnsentChangesDialog extends StatelessWidget {
  const new({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) => DangerDialog(
    title: 'Uscire senza inviare le modifiche?',
    text: count == 1
        ? '1 modifica non è ancora stata inviata e andrà persa.'
        : '$count modifiche non sono ancora state inviate e andranno perse.',
    action: 'Esci comunque',
  );
}

/// The confirmation of "Esci": it pops `true` to sign out.
class SignOutDialog extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text("Uscire dall'account?"),
      content: const Text('Per rientrare ti servirà il tuo account Google.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annulla'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Esci'),
        ),
      ],
    );
  }
}
