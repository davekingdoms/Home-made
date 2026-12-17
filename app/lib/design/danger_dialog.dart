import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The confirmation with the red button (`docs/spec/dettaglio.md`, E1.10;
/// section 8 of `docs/spec/stile.md`): an M3 dialog for actions that are
/// destructive or hard to undo. Title in headlineSmall, text in
/// bodyMedium, an optional box, "Annulla" as a text button and the action
/// in `error`/`onError`.
///
/// The blocked variant ([blockedReason]) says why in `error` and keeps the
/// action off. It pops `true` for the action, with [checkboxLabel] the
/// value of the box in [onChecked].
///
/// Not [destructive], the same dialog has the action in `primary`: the
/// change of date of a manual movement (`docs/spec/inserimento.md`).
class DangerDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.text,
    required this.action,
    this.checkboxLabel,
    this.initiallyChecked = false,
    this.onChecked,
    this.blockedReason,
    this.destructive = true,
    super.key,
  });

  final String title;
  final String text;

  /// The label of the red button: "Esci comunque", "Togli la mia quota".
  final String action;

  /// A box under the text, such as "Usa le quote predefinite…".
  final String? checkboxLabel;
  final bool initiallyChecked;

  /// The value of the box when the action is confirmed.
  final ValueChanged<bool>? onChecked;

  /// Why the action is not possible: the button stays off.
  final String? blockedReason;

  /// The action in `error`; otherwise in `primary`, for a change that is
  /// not destructive.
  final bool destructive;

  @override
  State<DangerDialog> createState() => _DangerDialogState();
}

class _DangerDialogState extends State<DangerDialog> {
  late bool _checked = widget.initiallyChecked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final blocked = widget.blockedReason;
    return AlertDialog(
      title: Text(widget.title, style: theme.textTheme.headlineSmall),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Text(widget.text, style: theme.textTheme.bodyMedium),
            if (widget.checkboxLabel case final label?)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _checked,
                onChanged: blocked != null
                    ? null
                    : (value) => setState(() => _checked = value ?? false),
                title: Text(label, style: theme.textTheme.bodyMedium),
              ),
            if (blocked != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xs,
                children: [
                  Icon(
                    Symbols.error_rounded,
                    size: AppSizes.iconSmall,
                    color: scheme.error,
                  ),
                  Expanded(
                    child: Text(
                      blocked,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          style: widget.destructive
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: blocked != null
              ? null
              : () {
                  widget.onChecked?.call(_checked);
                  Navigator.of(context).pop(true);
                },
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Shows a [DangerDialog]; true when the action is confirmed.
Future<bool> confirmDanger(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) =>
          DangerDialog(title: title, text: text, action: action),
    ) ??
    false;
