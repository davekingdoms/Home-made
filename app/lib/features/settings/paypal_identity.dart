import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of I13 (`claude/spec-I-impostazioni.md`, I13 and P11b-13).
const paypalMeLabel = 'Nome PayPal.Me';
const paypalMePrefix = 'paypal.me/';
const paypalMeHelp = 'Gli altri membri lo usano per pagarti.';
const paypalMeError = 'Solo lettere e numeri, fino a 20.';
const savePaypalMeTooltip = 'Salva';
const paypalEmailsTitle = 'Email PayPal';
const paypalEmailsNote =
    'Servono a riconoscere i pagamenti tra voi. Le vedi solo tu.';
const linkedEmailText = 'Dal conto collegato';
const addEmailLabel = 'Aggiungi email';
const addEmailHelp = "L'email con cui usi PayPal.";
const emailInvalid = 'Email non valida.';
const emailDuplicate = "L'hai già aggiunta.";
const emailTaken = 'Questa email è già usata da un altro membro della casa.';
const removeEmailTooltip = 'Togli';
const paypalSavedSnack = 'Salvato';
const paypalFailedSnack = 'Non è stato possibile salvare. Riprova.';

/// The PayPal.Me name and the PayPal emails of I13, above "Addebiti su":
/// always there, also with one member. PayPal.Me is saved with the ✓ in
/// the field, shown once the name changes, or when the keyboard confirms;
/// the emails at once. Only with the network.
class PaypalIdentitySection extends ConsumerStatefulWidget {
  const new({required this.offline, super.key});

  final bool offline;

  @override
  ConsumerState<PaypalIdentitySection> createState() =>
      _PaypalIdentitySectionState();
}

class _PaypalIdentitySectionState extends ConsumerState<PaypalIdentitySection> {
  final _name = TextEditingController();
  PaypalProfile? _profile;
  String? _nameError;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_nameChanged);
    unawaited(_read());
  }

  @override
  void dispose() {
    _name
      ..removeListener(_nameChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final profile = await ref.read(paypalRepositoryProvider).read();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _failed = false;
        _name.text = profile.paypalMe ?? '';
      });
    } on Object catch (error) {
      developer.log(
        'read paypal failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Whether the name typed differs from the one saved.
  bool get _nameEdited => _name.text.trim() != (_profile?.paypalMe ?? '');

  bool _wasEdited = false;

  /// The ✓ shown or hidden as the name typed changes.
  void _nameChanged() {
    if (_nameEdited != _wasEdited && mounted) {
      setState(() => _wasEdited = _nameEdited);
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

  /// Runs [call], then the profile again; false when it failed.
  Future<bool> _run(Future<void> Function(PaypalRepository) call) async {
    setState(() => _saving = true);
    try {
      await call(ref.read(paypalRepositoryProvider));
      await _read();
      return true;
    } on Object catch (error) {
      developer.log(
        'write paypal failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      if (mounted) {
        _snack(
          RemoteFailure.of(error) == RemoteFailure.connection
              ? needsConnection
              : paypalFailedSnack,
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveName(String typed) async {
    final name = typed.trim();
    if (name.isNotEmpty && !validPaypalMe(name)) {
      setState(() => _nameError = paypalMeError);
      return;
    }
    setState(() => _nameError = null);
    final value = name.isEmpty ? null : name;
    if (_saving || value == _profile?.paypalMe) return;
    if (await _run((repository) => repository.setPaypalMe(value)) && mounted) {
      _snack(paypalSavedSnack);
    }
  }

  Future<void> _addEmail() async {
    final own = {
      for (final email in _profile?.emails ?? const <PaypalEmail>[])
        email.email,
    };
    final repository = ref.read(paypalRepositoryProvider);
    final added = await showDialog<bool>(
      context: context,
      builder: (context) => _AddEmailDialog(own: own, repository: repository),
    );
    if ((added ?? false) && mounted) {
      await _read();
      if (mounted) _snack(paypalSavedSnack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final profile = _profile;
    final enabled = !widget.offline && !_saving && profile != null;
    if (profile == null) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Center(
          child: _failed
              ? TextButton(
                  onPressed: () => unawaited(_read()),
                  child: const Text('Riprova'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _name,
          enabled: enabled,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 20,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: paypalMeLabel,
            prefixText: paypalMePrefix,
            helperText: widget.offline ? needsConnection : paypalMeHelp,
            errorText: _nameError,
            counterText: '',
            suffixIcon: _nameEdited
                ? IconButton(
                    tooltip: savePaypalMeTooltip,
                    onPressed: enabled
                        ? () => unawaited(_saveName(_name.text))
                        : null,
                    icon: const Icon(Symbols.check_rounded),
                  )
                : null,
          ),
          onSubmitted: (value) => unawaited(_saveName(value)),
        ),
        const SettingsGroupTitle(paypalEmailsTitle),
        EntryGroup(
          children: [
            for (final email in profile.emails)
              Material(
                color: theme.colorScheme.surfaceContainerHigh,
                child: ListTile(
                  title: Text(email.email),
                  subtitle: email.linked ? const Text(linkedEmailText) : null,
                  trailing: email.linked
                      ? Icon(Symbols.lock_rounded, color: variant)
                      : IconButton(
                          tooltip: removeEmailTooltip,
                          onPressed: enabled
                              ? () => unawaited(
                                  _run(
                                    (repository) =>
                                        repository.removeEmail(email.id),
                                  ),
                                )
                              : null,
                          icon: const Icon(Symbols.close_rounded),
                        ),
                ),
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: enabled ? () => unawaited(_addEmail()) : null,
            icon: const Icon(Symbols.add_rounded),
            label: const Text(addEmailLabel),
          ),
        ),
        const SettingsNote(paypalEmailsNote),
      ],
    );
  }
}

/// "Aggiungi email": the email checked, then added; it closes with true
/// once saved.
class _AddEmailDialog extends StatefulWidget {
  const new({required this.own, required this.repository});

  /// The emails the account has already.
  final Set<String> own;
  final PaypalRepository repository;

  @override
  State<_AddEmailDialog> createState() => _AddEmailDialogState();
}

class _AddEmailDialogState extends State<_AddEmailDialog> {
  final _email = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final email = _email.text.trim().toLowerCase();
    if (!validEmail(email)) return setState(() => _error = emailInvalid);
    if (widget.own.contains(email)) {
      return setState(() => _error = emailDuplicate);
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final refusal = await widget.repository.addEmail(email);
      if (!mounted) return;
      if (refusal == PaypalEmailRefusal.taken) {
        setState(() {
          _saving = false;
          _error = emailTaken;
        });
        return;
      }
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      developer.log(
        'add email failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _error = RemoteFailure.of(error) == RemoteFailure.connection
              ? needsConnection
              : paypalFailedSnack;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text(addEmailLabel),
    content: TextField(
      controller: _email,
      autofocus: true,
      keyboardType: TextInputType.emailAddress,
      autocorrect: false,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(helperText: addEmailHelp, errorText: _error),
      onSubmitted: (_) => unawaited(_add()),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        child: const Text('Annulla'),
      ),
      TextButton(
        onPressed: _saving ? null : () => unawaited(_add()),
        child: const Text('Aggiungi'),
      ),
    ],
  );
}
