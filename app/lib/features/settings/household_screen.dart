import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/household/invite_screen.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/settings/default_shares.dart';
import 'package:homemade/features/settings/household_settings_repository.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Text of the row of I4 that opens invite (A9).
const inviteMemberLabel = 'Invita un membro';

/// Why "Invita un membro" is off with the household full.
const householdFullReason = 'La casa è piena: 8 posti, inviti compresi.';

/// The note of the start date of the household.
const startDateFixedNote = 'La data di inizio non si può cambiare.';

/// The help of the field of the name of the household. No notification
/// goes to the other members until the notifications exist (S-1).
const householdNameHelp = 'Lo vedono tutti i membri della casa.';

/// The error of an empty name of the household.
const emptyHouseholdNameError = 'Scrivi un nome.';

/// What I4 says when it cannot read the household.
const householdReadFailed = 'Non è stato possibile leggere la casa.';

/// Casa e membri (I4): the name of the household (any member changes it,
/// only with the network), its start date, read only, the active members
/// with the day they started, then "Invita un membro" (A9 on top of I4; off
/// with the household full), and the open invites with "Annulla invito"
/// (`docs/spec/impostazioni.md`, I4). "Lascia la casa" comes later.
///
/// It reads the household from the server each time it opens and shows the
/// last reading meanwhile.
class HouseholdScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends ConsumerState<HouseholdScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    ref.invalidate(householdSettingsProvider);
  }

  DateTime _today() => dateOnly(ref.read(wallClockProvider)());

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );

  Future<void> _rename(HouseholdSettings household) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => SettingsTextDialog(
        title: 'Nome della casa',
        initial: household.name,
        help: householdNameHelp,
        maxLength: maxHouseholdNameLength,
        emptyError: emptyHouseholdNameError,
      ),
    );
    if (name == null || name == household.name || !mounted) return;
    setState(() => _saving = true);
    String message;
    try {
      await ref
          .read(householdSettingsRepositoryProvider)
          .rename(household.householdId, name);
      ref.invalidate(householdSettingsProvider);
      unawaited(ref.read(hubControllerProvider.notifier).refresh());
      message = 'Nome della casa salvato';
    } on Object catch (error) {
      developer.log(
        'rename household failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      message = RemoteFailure.of(error) == RemoteFailure.connection
          ? needsConnection
          : 'Nome non salvato. Riprova.';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _tell(message);
  }

  Future<void> _cancel(OpenInvite invite) async {
    final revoked = await cancelOpenInvite(
      context,
      ref.read(householdRepositoryProvider),
      invite,
      today: _today(),
    );
    if (revoked && mounted) ref.invalidate(householdSettingsProvider);
  }

  Future<void> _invite() async {
    await context.push<void>(settingsInvitePath);
    // An invite made there takes a place.
    if (mounted) ref.invalidate(householdSettingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final reading = ref.watch(householdSettingsProvider);
    final household = reading.value;
    final title = screenByCode('I4').title;
    if (household == null) {
      return SettingsPage(
        title: title,
        children: [
          if (reading.hasError)
            _ReadError(
              offline:
                  RemoteFailure.of(reading.error!) == RemoteFailure.connection,
              onRetry: () => ref.invalidate(householdSettingsProvider),
            )
          else
            const Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      );
    }
    // The last reading failed for the network: changes wait for it.
    final offline =
        reading.hasError &&
        !reading.isLoading &&
        RemoteFailure.of(reading.error!) == RemoteFailure.connection;
    final today = _today();
    return SettingsPage(
      title: title,
      children: [
        const SizedBox(height: AppSpacing.xs),
        SettingsCard(
          children: [
            SettingsTile(
              key: const ValueKey('household-name'),
              icon: Symbols.home_rounded,
              title: 'Nome della casa',
              subtitle: household.name,
              note: offline ? needsConnection : null,
              trailing: Icon(
                Symbols.edit_rounded,
                size: AppSizes.iconSmall,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              onTap: offline || _saving
                  ? null
                  : () => unawaited(_rename(household)),
            ),
            SettingsTile(
              icon: Symbols.event_rounded,
              title: 'Data di inizio',
              subtitle: formatItalianDate(household.startDate),
              note: startDateFixedNote,
            ),
          ],
        ),
        const SettingsGroupTitle('Membri'),
        SettingsCard(
          indent: SettingsCard.avatarDividerIndent,
          children: [
            for (final member in household.members)
              SettingsTile(
                leading: AccountPhoto(
                  name: member.name ?? '?',
                  url: member.avatarUrl,
                  size: AppSizes.listAvatar,
                ),
                title: memberTitle(member),
                subtitle: 'Nella casa dal ${shortDay(member.startDate, today)}',
              ),
            _InviteRow(
              reason: household.full
                  ? householdFullReason
                  : offline
                  ? needsConnection
                  : null,
              onTap: () => unawaited(_invite()),
            ),
          ],
        ),
        if (household.openInvites.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sectionGap),
          OpenInvitesList(
            invites: household.openInvites,
            today: today,
            onActions: (invite) => unawaited(_cancel(invite)),
          ),
        ],
      ],
    );
  }
}

/// The name of a member in I4: "Anna (tu)" for the own one.
String memberTitle(HouseholdMember member) {
  final name = member.name ?? 'Membro';
  return member.own ? '$name (tu)' : name;
}

/// "Invita un membro", the last row of the card of the members: the icon on
/// a round tint, the label in the primary colour. With a [reason] it is off
/// and says why under the label.
class _InviteRow extends StatelessWidget {
  const new({required this.reason, required this.onTap});

  final String? reason;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reason = this.reason;
    final off = reason != null;
    final color = off ? scheme.onSurface : scheme.primary;
    return Opacity(
      opacity: off ? 0.38 : 1,
      child: InkWell(
        key: const ValueKey('household-invite'),
        onTap: off ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSizes.listRowMinHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              spacing: AppSpacing.md,
              children: [
                Container(
                  width: AppSizes.listAvatar,
                  height: AppSizes.listAvatar,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Symbols.person_add_rounded,
                    size: AppSizes.iconSmall + 2,
                    color: color,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      Text(
                        inviteMemberLabel,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (reason != null)
                        Text(
                          reason,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: color,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The household could not be read: why, and "Riprova".
class _ReadError extends StatelessWidget {
  const new({required this.offline, required this.onRetry});

  final bool offline;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xl),
    child: Column(
      spacing: AppSpacing.md,
      children: [
        Text(
          offline ? needsConnection : householdReadFailed,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        FilledButton.tonal(onPressed: onRetry, child: const Text('Riprova')),
      ],
    ),
  );
}
