import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/delete_demo_account.dart';
import 'package:homemade/features/auth/sign_out.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/profile_photo/profile_photo_picker.dart';
import 'package:homemade/features/profile_photo/profile_photo_repository.dart';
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

/// Account (I2): the photo and the name (changed only with the network), the
/// email of the Google account, read only, and "Esci" with its confirmation.
/// A demo account also has "Elimina account demo" (`docs/spec/accesso.md`,
/// section 12). "Elimina account" comes later (`docs/spec/impostazioni.md`,
/// I2).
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

  /// The photo saved in this visit, until the hub reads it again.
  ProfilePhotoChoice? _savedPhoto;
  bool _savingPhoto = false;

  Future<void> _changePhoto(
    ProfilePhotoSource current,
    String? googleUrl,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await askProfilePhoto(
      context,
      ref,
      current: current,
      googleUrl: googleUrl,
    );
    if (choice == null || !mounted) return;
    setState(() => _savingPhoto = true);
    String message;
    try {
      await ref.read(profilePhotoRepositoryProvider).save(choice);
      if (mounted) {
        setState(() => _savedPhoto = choice);
        unawaited(ref.read(hubControllerProvider.notifier).refresh());
      }
      message = 'Foto salvata';
    } on Object catch (error) {
      developer.log(
        'save photo failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      message = RemoteFailure.of(error) == RemoteFailure.connection
          ? 'Serve la connessione'
          : 'Foto non salvata. Riprova.';
    }
    if (mounted) setState(() => _savingPhoto = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _editName(String current) async {
    final messenger = ScaffoldMessenger.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => SettingsTextDialog(
        title: 'Nome',
        initial: current,
        help: nameHelp,
        maxLength: maxDisplayNameLength,
        emptyError: emptyNameError,
        capitalization: TextCapitalization.words,
      ),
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
    final photoUrl = switch (_savedPhoto) {
      GooglePhotoChoice(:final url) => url,
      OwnPhotoChoice() || InitialPhotoChoice() => null,
      null => data?.avatarUrl,
    };
    final photoSource = _savedPhoto?.source ?? ProfilePhotoSource.of(photoUrl);
    final errorStyle = OutlinedButton.styleFrom(
      foregroundColor: scheme.error,
      minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
    );
    return SettingsPage(
      title: screenByCode('I2').title,
      children: [
        const SizedBox(height: AppSpacing.md),
        Center(
          child: ProfilePhotoButton(
            name: name,
            url: photoUrl,
            bytes: switch (_savedPhoto) {
              OwnPhotoChoice(:final bytes) => bytes,
              _ => null,
            },
            saving: _savingPhoto,
            onPressed: _deleting || _savingPhoto
                ? null
                : () => unawaited(_changePhoto(photoSource, user?.avatarUrl)),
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
