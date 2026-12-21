import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/settings/recents_preference.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The name of a choice of "Blocco automatico": "Subito", "Dopo 1 minuto",
/// "Dopo 5 minuti", "Dopo 15 minuti".
String lockChoiceLabel(Duration after) => switch (after.inMinutes) {
  0 => 'Subito',
  1 => 'Dopo 1 minuto',
  final minutes => 'Dopo $minutes minuti',
};

/// The note at the end of I9.
const securityNote =
    'Queste scelte valgono solo su questo dispositivo. Il tempo del blocco '
    'conta solo mentre il dispositivo è acceso.';

/// Security (I9): the unlock, always on; "Blocco automatico" with the time
/// after which the app asks to unlock again; "Nascondi il contenuto tra le
/// app recenti" from Android 13. Values of the device, never of the
/// account. On a device without a secure screen lock a card asks to turn
/// one on, and "Blocco automatico" is off.
class SecurityScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gate = ref.watch(startupGateProvider);
    final secure =
        ref.watch(hubControllerProvider.select((hub) => hub.deviceSecure)) ??
        true;
    final recents = ref.watch(recentsControllerProvider).value;
    final theme = Theme.of(context);
    return SettingsPage(
      title: screenByCode('I9').title,
      children: [
        if (!secure)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: _NoScreenLock(
              onTurnOn: () => unawaited(
                ref.read(systemSettingsProvider).openSecuritySettings(),
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        SettingsCard(
          children: [
            const SettingsTile(
              icon: Symbols.fingerprint_rounded,
              title: 'Sblocco',
              subtitle:
                  "Con l'impronta o il blocco schermo del dispositivo. "
                  'Sempre attivo.',
            ),
            ListenableBuilder(
              listenable: gate,
              builder: (context, _) => SettingsTile(
                key: const ValueKey('security-lock-after'),
                icon: Symbols.timer_rounded,
                title: 'Blocco automatico',
                subtitle: secure
                    ? lockChoiceLabel(gate.lockAfter)
                    : 'Serve un blocco schermo',
                onTap: secure
                    ? () => unawaited(_chooseLockAfter(context, gate))
                    : null,
              ),
            ),
            if (recents != null && recents.supported)
              SettingsSwitchTile(
                icon: Symbols.visibility_off_rounded,
                title: 'Nascondi il contenuto tra le app recenti',
                subtitle:
                    'La miniatura resta coperta. Gli screenshot si possono '
                    'fare.',
                value: recents.hide,
                onChanged: (hide) => unawaited(
                  ref
                      .read(recentsControllerProvider.notifier)
                      .choose(hide: hide),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.xs,
            0,
          ),
          child: Text(
            securityNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  static Future<void> _chooseLockAfter(
    BuildContext context,
    StartupGate gate,
  ) async {
    final chosen = await showDialog<Duration>(
      context: context,
      builder: (context) => _LockAfterDialog(selected: gate.lockAfter),
    );
    if (chosen != null && chosen != gate.lockAfter) {
      await gate.chooseLockAfter(chosen);
    }
  }
}

/// The card of a device without a secure screen lock, with "Attiva".
class _NoScreenLock extends StatelessWidget {
  const new({required this.onTurnOn});

  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            Icon(
              Symbols.lock_open_rounded,
              size: AppSizes.icon,
              color: context.appColors.avviso,
            ),
            Expanded(
              child: Text(
                'Il dispositivo non ha un blocco schermo',
                style: theme.textTheme.titleSmall,
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, AppSizes.compactButtonHeight),
              ),
              onPressed: onTurnOn,
              child: const Text('Attiva'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The choice of "Blocco automatico": the four times, then "OK".
class _LockAfterDialog extends StatefulWidget {
  const new({required this.selected});

  final Duration selected;

  @override
  State<_LockAfterDialog> createState() => _LockAfterDialogState();
}

class _LockAfterDialogState extends State<_LockAfterDialog> {
  late Duration _selected = widget.selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Blocco automatico', style: theme.textTheme.headlineSmall),
      contentPadding: const EdgeInsets.fromLTRB(0, AppSpacing.md, 0, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Text(
                "Quanto tempo dopo aver lasciato l'app chiedere lo sblocco.",
                style: theme.textTheme.bodyMedium,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            RadioGroup<Duration>(
              groupValue: _selected,
              onChanged: (value) {
                if (value != null) setState(() => _selected = value);
              },
              child: Column(
                children: [
                  for (final choice in StartupGate.lockChoices)
                    RadioListTile<Duration>(
                      value: choice,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      title: Text(lockChoiceLabel(choice)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annulla'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
