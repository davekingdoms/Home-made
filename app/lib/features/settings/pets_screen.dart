import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/settings/pet_sheet.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The label of the last row of I4.1.
const addPetLabel = 'Aggiungi un animale';

/// What I4.1 says without animals.
const noPetsText = 'Nessun animale in casa.';

/// What I4.1 says when it cannot read the animals.
const petsReadFailed = 'Non è stato possibile leggere gli animali.';

/// The note under the list of I4.1.
const petsNote =
    'Gli animali li vedono e li modificano tutti i membri della casa. '
    "Per ora nella casa dell'hub cammina solo il Labrador miele.";

/// Animali di casa (I4.1, `docs/spec/animali.md`, section 2): the animals
/// of the household, each opening its sheet, then "Aggiungi un animale".
/// It reads them from the server each time it opens and shows the last
/// reading meanwhile; every change needs the network.
class PetsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PetsScreen> createState() => _PetsScreenState();
}

class _PetsScreenState extends ConsumerState<PetsScreen> {
  @override
  void initState() {
    super.initState();
    // After the first frame: I4 under it watches the same reading.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(petsProvider);
    });
  }

  Future<void> _open(List<Pet> pets, [Pet? pet]) async {
    final message = await showDetailSheet<String>(
      context,
      (context) => PetSheet(
        pet: pet,
        otherDog: pets.any(
          (other) => other.species == PetSpecies.dog && other.id != pet?.id,
        ),
      ),
    );
    if (!mounted) return;
    // Also after a sheet closed by hand: a save may have gone through, or
    // another member may have added a dog.
    ref.invalidate(petsProvider);
    if (message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    final reading = ref.watch(petsProvider);
    final pets = reading.value;
    final title = screenByCode('I4.1').title;
    if (pets == null) {
      return SettingsPage(
        title: title,
        children: [
          if (reading.hasError)
            _ReadError(
              offline:
                  RemoteFailure.of(reading.error!) == RemoteFailure.connection,
              onRetry: () => ref.invalidate(petsProvider),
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
    final theme = Theme.of(context);
    return SettingsPage(
      title: title,
      children: [
        const SizedBox(height: AppSpacing.xs),
        SettingsCard(
          children: [
            if (pets.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  noPetsText,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final pet in pets)
              SettingsTile(
                key: ValueKey('pet-${pet.id}'),
                icon: Symbols.pets_rounded,
                title: pet.name,
                subtitle: pet.description,
                onTap: offline ? null : () => unawaited(_open(pets, pet)),
              ),
            SettingsActionRow(
              key: const ValueKey('pets-add'),
              icon: Symbols.add_rounded,
              label: addPetLabel,
              reason: offline ? needsConnection : null,
              onTap: () => unawaited(_open(pets)),
            ),
          ],
        ),
        const SettingsNote(petsNote),
      ],
    );
  }
}

/// The animals could not be read: why, and "Riprova".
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
          offline ? needsConnection : petsReadFailed,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        FilledButton.tonal(onPressed: onRetry, child: const Text('Riprova')),
      ],
    ),
  );
}
