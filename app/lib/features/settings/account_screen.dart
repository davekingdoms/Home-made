import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/delete_demo_account.dart';
import 'package:homemade/features/auth/sign_out.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/settings/account_settings_repository.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The note under the card of I2.
const accountNote =
    'Gli altri membri della casa ti vedono con questo nome e questa foto.';

/// The help of the field of the name.
const nameHelp = 'Gli altri membri della casa ti vedono con questo nome.';

/// The error of an empty name.
const emptyNameError = 'Scrivi un nome.';

/// Account (I2): the photo, the name (changed with a dialog, only with the
/// network), the email of the Google account, read only, and "Esci" with
/// its confirmation. A demo account also has "Elimina account demo"
/// (`docs/spec/accesso.md`, section 12). The choice of the photo and
/// "Elimina account" come later (`docs/spec/impostazioni.md`, I2).
class AccountScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _deleting = false;

  /// The name saved in this visit, until the hub reads it again.
  String? _savedName;

  /// Asks to confirm, then deletes the demo account. The router leaves this
  /// screen when it is done; a failure is a snackbar.
  Future<void> _deleteDemoAccount() => confirmDeleteDemoAccount(
    context,
    ref,
    onDeleting: (deleting) => setState(() => _deleting = deleting),
  );

  Future<void> _editName(String current) async {
    final messenger = ScaffoldMessenger.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _NameDialog(initial: current),
    );
    if (name == null || name == current) return;
    String message;
    try {
      await ref.read(accountSettingsRepositoryProvider).setDisplayName(name);
      if (mounted) setState(() => _savedName = name);
      unawaited(ref.read(hubControllerProvider.notifier).refresh());
      message = 'Nome salvato';
    } on Object catch (error) {
      developer.log(
        'save name failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      message = RemoteFailure.of(error) == RemoteFailure.connection
          ? 'Serve la connessione'
          : 'Nome non salvato. Riprova.';
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final gate = ref.watch(startupGateProvider);
    final user = ref.watch(authRepositoryProvider).currentUser;
    final data = ref.watch(hubControllerProvider.select((hub) => hub.data));
    final name =
        _savedName ?? data?.displayName ?? gate.displayName ?? user?.name ?? '';
    final email = user?.email;
    final errorStyle = OutlinedButton.styleFrom(
      foregroundColor: scheme.error,
      minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
    );
    return SettingsPage(
      title: screenByCode('I2').title,
      children: [
        const SizedBox(height: AppSpacing.md),
        Center(
          child: AccountPhoto(
            name: name,
            url: data?.avatarUrl ?? user?.avatarUrl,
            size: 96,
            style: theme.textTheme.displaySmall,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        SettingsCard(
          children: [
            SettingsTile(
              key: const ValueKey('account-name'),
              icon: Symbols.badge_rounded,
              title: 'Nome',
              subtitle: name,
              trailing: Icon(
                Symbols.edit_rounded,
                size: AppSizes.iconSmall,
                color: context.appColors.testoTerziario,
              ),
              onTap: _deleting ? null : () => unawaited(_editName(name)),
            ),
            SettingsTile(
              icon: Symbols.mail_rounded,
              title: 'Email',
              subtitle: email == null
                  ? 'Accesso con Google'
                  : '$email · Accesso con Google',
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.sm,
            AppSpacing.xs,
            0,
          ),
          child: Text(
            accountNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.appColors.testoTerziario,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        OutlinedButton.icon(
          style: errorStyle,
          onPressed: _deleting
              ? null
              : () => unawaited(confirmSignOut(context, ref)),
          icon: const Icon(Symbols.logout_rounded, size: AppSizes.iconSmall),
          label: const Text('Esci'),
        ),
        ValueListenableBuilder(
          valueListenable: gate,
          builder: (context, _, _) => !gate.isDemo
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: OutlinedButton(
                    style: errorStyle,
                    onPressed: _deleting
                        ? null
                        : () => unawaited(_deleteDemoAccount()),
                    child: _deleting
                        ? const SizedBox.square(
                            dimension: AppSizes.iconSmall,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(deleteDemoAccountLabel),
                  ),
                ),
        ),
      ],
    );
  }
}

/// "Nome": the field with the current name, then "Salva". The name is
/// trimmed, 1 to 80 characters.
class _NameDialog extends StatefulWidget {
  const new({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = emptyNameError);
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Nome', style: Theme.of(context).textTheme.headlineSmall),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: maxDisplayNameLength,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _save(),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      decoration: InputDecoration(
        labelText: 'Nome',
        helperText: nameHelp,
        helperMaxLines: 2,
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      TextButton(onPressed: _save, child: const Text('Salva')),
    ],
  );
}
