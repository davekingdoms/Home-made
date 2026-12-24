import 'dart:async';
import 'dart:developer' as developer;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/profile_photo/photo_crop.dart';
import 'package:homemade/features/profile_photo/photo_crop_screen.dart';
import 'package:homemade/features/profile_photo/photo_picker.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

const photoSheetTitle = 'Foto del profilo';
const changePhotoLabel = 'Cambia';
const photoNotReadable = 'Questa foto non si può aprire.';

/// The photo of I2 and A3, with "Cambia" under it; both open the sheet
/// "Foto del profilo". Without [onPressed] they do not react.
class ProfilePhotoButton extends StatelessWidget {
  const new({
    required this.name,
    required this.url,
    required this.onPressed,
    this.bytes,
    this.saving = false,
    super.key,
  });

  static const double size = AppSizes.hubAvatar * 2;

  final String name;
  final String? url;
  final Uint8List? bytes;

  /// Whether the choice is being saved: an indicator covers the photo.
  final bool saving;

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xxs,
      children: [
        GestureDetector(
          // The screen reader has "Cambia", which does the same.
          excludeFromSemantics: true,
          onTap: onPressed,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AccountPhoto(
                name: name,
                url: url,
                bytes: bytes,
                size: size,
                style: Theme.of(context).textTheme.displaySmall,
              ),
              if (saving)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    shape: BoxShape.circle,
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(AppSpacing.xs),
                    child: SizedBox.square(
                      dimension: AppSizes.iconSmall,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: onPressed,
          icon: const Icon(Symbols.edit_rounded, size: AppSizes.iconSmall),
          label: const Text(
            changePhotoLabel,
            semanticsLabel: 'Cambia la foto del profilo',
          ),
        ),
      ],
    );
  }
}

/// Asks what the profile shows, with the sheet "Foto del profilo", the tick
/// on [current] and "Foto di Google" only with [googleUrl]. "Foto tua"
/// opens the photo picker of the system, then "Ritaglia". Null when the
/// person changes their mind at any step.
Future<ProfilePhotoChoice?> askProfilePhoto(
  BuildContext context,
  WidgetRef ref, {
  required ProfilePhotoSource current,
  required String? googleUrl,
}) async {
  final pick = ref.read(photoPickerProvider);
  final messenger = ScaffoldMessenger.of(context);
  final source = await showDetailSheet<ProfilePhotoSource>(
    context,
    (context) => _PhotoSheet(current: current, google: googleUrl != null),
  );
  switch (source) {
    case null:
      return null;
    case ProfilePhotoSource.google:
      return googleUrl == null ? null : GooglePhotoChoice(googleUrl);
    case ProfilePhotoSource.initial:
      return const InitialPhotoChoice();
    case ProfilePhotoSource.upload:
      final ui.Image photo;
      try {
        final picked = await pick();
        if (picked == null) return null;
        photo = await decodePhoto(picked);
      } on Object catch (error) {
        developer.log('read photo failed: ${error.runtimeType}', name: 'photo');
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(photoNotReadable),
              behavior: SnackBarBehavior.floating,
            ),
          );
        return null;
      }
      if (!context.mounted) {
        photo.dispose();
        return null;
      }
      final jpeg = await showPhotoCrop(context, photo);
      return jpeg == null ? null : OwnPhotoChoice(jpeg);
  }
}

class _PhotoSheet extends StatelessWidget {
  const new({required this.current, required this.google});

  final ProfilePhotoSource current;
  final bool google;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget tile(
      ProfilePhotoSource source,
      IconData icon,
      String title,
      String subtitle,
    ) => MergeSemantics(
      child: Semantics(
        button: true,
        selected: source == current,
        child: SettingsTile(
          icon: icon,
          title: title,
          subtitle: subtitle,
          trailing: source == current
              ? Icon(
                  Symbols.check_rounded,
                  size: AppSizes.icon,
                  color: scheme.primary,
                )
              : const SizedBox.shrink(),
          onTap: () => Navigator.of(context).pop(source),
        ),
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            const SheetTitle(photoSheetTitle),
            SettingsCard(
              children: [
                if (google)
                  tile(
                    ProfilePhotoSource.google,
                    Symbols.account_circle_rounded,
                    'Foto di Google',
                    "Dall'account Google",
                  ),
                tile(
                  ProfilePhotoSource.upload,
                  Symbols.photo_library_rounded,
                  'Foto tua',
                  'Scegli una foto dal dispositivo',
                ),
                tile(
                  ProfilePhotoSource.initial,
                  Symbols.match_case_rounded,
                  'Iniziale',
                  'La prima lettera del tuo nome',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
