import 'dart:async';

import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the actions on an open invite (`docs/spec/accesso.md`,
/// section 7): the button of the row, the sheet, the confirmation and the
/// snackbars.
const cancelInviteLabel = 'Annulla invito';
const cancelInviteTitle = "Annullare l'invito?";
const cancelInviteText = 'Il link e il codice smetteranno di funzionare.';
const cancelInviteDismissLabel = 'Annulla';
const inviteCancelledMessage = 'Invito annullato.';
const cancelInviteFailedMessage =
    "Non è stato possibile annullare l'invito. Riprova.";

/// What the screen reader says of the button of the row of an invite with
/// [label], or of one without.
String inviteActionsLabel(String? label) => label == null
    ? "Azioni per l'invito senza nome"
    : "Azioni per l'invito: $label";

/// Opens the sheet of the open invite with [title] (its label, or "Invito
/// senza nome") and [expiry]: true when "Annulla invito" was chosen.
///
/// The same sheet will be the menu of the invites in the settings of the
/// household (I4).
Future<bool> showInviteActionsSheet(
  BuildContext context, {
  required String title,
  required String expiry,
}) async {
  final chosen = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => InviteActionsSheet(title: title, expiry: expiry),
  );
  return chosen ?? false;
}

/// The sheet of an open invite: its label and its expiry, then the one
/// action "Annulla invito", in `error`. It pops true for that action.
class InviteActionsSheet extends StatelessWidget {
  const new({required this.title, required this.expiry, super.key});

  /// Height of the row of the action.
  static const double actionHeight = 56;

  final String title;
  final String expiry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xxs,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleLarge),
                  ),
                  Text(
                    expiry,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            ListTile(
              minTileHeight: actionHeight,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
              ),
              iconColor: scheme.error,
              textColor: scheme.error,
              leading: const Icon(Symbols.link_off_rounded),
              title: const Text(cancelInviteLabel),
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
  }
}

/// What [CancelInviteDialog] pops once [CancelInviteDialog.revoke] ran:
/// `error` is what it threw, null when it went well. Closed without
/// revoking ("Annulla", the back, a tap outside), the dialog pops null.
typedef CancelInviteOutcome = ({Object? error});

/// The confirmation of "Annulla invito", as the one of "Esci": "Annulla"
/// keeps the invite; "Annulla invito", filled in `error`, runs [revoke]
/// with the indicator in the button, then pops a [CancelInviteOutcome].
class CancelInviteDialog extends StatefulWidget {
  const new({required this.revoke, super.key});

  final Future<void> Function() revoke;

  @override
  State<CancelInviteDialog> createState() => _CancelInviteDialogState();
}

class _CancelInviteDialogState extends State<CancelInviteDialog> {
  bool _busy = false;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    CancelInviteOutcome outcome;
    try {
      await widget.revoke();
      outcome = (error: null);
    } on Object catch (error) {
      outcome = (error: error);
    }
    if (mounted) Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      // Not while the server is asked: the answer would go nowhere.
      canPop: !_busy,
      child: AlertDialog(
        title: const Text(cancelInviteTitle),
        content: const Text(cancelInviteText),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text(cancelInviteDismissLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: _busy ? null : () => unawaited(_confirm()),
            child: _busy
                ? Semantics(
                    label: cancelInviteLabel,
                    child: SizedBox.square(
                      dimension: AppSizes.iconSmall,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.error,
                      ),
                    ),
                  )
                : const Text(cancelInviteLabel),
          ),
        ],
      ),
    );
  }
}
