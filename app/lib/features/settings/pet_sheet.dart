import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Why "Cane" is off, and why the database refused a second dog.
const secondDogText = "C'è già un cane in casa.";

/// The error of an empty name of an animal.
const emptyPetNameError = 'Scrivi un nome.';

/// What goes with an animal when it is deleted.
const deletePetText = "Sparisce dall'elenco e dalla casa dell'hub.";
const deletePetWithCareText =
    "Sparisce dall'elenco e dalla casa dell'hub, con i suoi promemoria, lo "
    'storico, le medicine e le patologie.';

/// Opens the sheet of [pet], or of a new animal, over the household's
/// [pets]; the message for the snackbar when something changed.
Future<String?> showPetSheet(
  BuildContext context,
  List<Pet> pets, [
  Pet? pet,
]) => showDetailSheet<String>(
  context,
  (context) => PetSheet(
    pet: pet,
    otherDog: pets.any(
      (other) => other.species == PetSpecies.dog && other.id != pet?.id,
    ),
  ),
);

/// The sheet of an animal of I4.1 (`docs/spec/animali.md`, section 2): its
/// name, species, breed (only a dog), coat and soft toy (only a drawn
/// breed), "Salva" and, for a saved animal, "Elimina". It saves and deletes
/// by itself and closes with the message for the snackbar of I4.1; a failure
/// stays in the sheet. With [otherDog] another dog is in the household and
/// "Cane" is off.
class PetSheet extends ConsumerStatefulWidget {
  const new({required this.pet, required this.otherDog, super.key});

  /// Null for a new animal.
  final Pet? pet;
  final bool otherDog;

  @override
  ConsumerState<PetSheet> createState() => _PetSheetState();
}

class _PetSheetState extends ConsumerState<PetSheet> {
  late final _name = TextEditingController(text: widget.pet?.name);
  late PetSpecies _species =
      widget.pet?.species ??
      (widget.otherDog ? PetSpecies.cat : PetSpecies.dog);
  late PetBreed _breed = widget.pet?.breed ?? PetBreed.labrador;
  late PetCoat _coat = widget.pet?.coat ?? _breed.coats.firstOrNull ?? .yellow;
  late bool _withToy = widget.pet?.draft.withToy ?? false;
  String? _nameError;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  PetDraft get _draft {
    final dog = _species == PetSpecies.dog;
    return PetDraft(
      name: _name.text.trim(),
      species: _species,
      breed: dog ? _breed : null,
      coat: dog && _breed.drawn ? _coat : null,
      withToy: dog && _breed.drawn && _withToy,
    );
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft.name.isEmpty) {
      setState(() => _nameError = emptyPetNameError);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repository = ref.read(petsRepositoryProvider);
    try {
      final pet = widget.pet;
      if (pet == null) {
        await repository.add(draft);
      } else {
        await repository.update(pet.id, draft);
      }
    } on Object catch (error) {
      _log('save', error);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          SecondDogException() => secondDogText,
          _ when RemoteFailure.of(error) == RemoteFailure.connection =>
            needsConnection,
          _ => 'Animale non salvato. Riprova.',
        };
      });
      return;
    }
    if (mounted) Navigator.of(context).pop('Animale salvato');
  }

  Future<void> _delete(Pet pet) async {
    final confirmed = await confirmDanger(
      context,
      title: 'Eliminare ${pet.name}?',
      text:
          ref
              .read(developmentFeaturesProvider)
              .contains(DevelopmentFeature.pets)
          ? deletePetWithCareText
          : deletePetText,
      action: 'Elimina',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(petsRepositoryProvider).delete(pet.id);
    } on Object catch (error) {
      _log('delete', error);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = RemoteFailure.of(error) == RemoteFailure.connection
            ? needsConnection
            : 'Animale non eliminato. Riprova.';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop('Animale eliminato');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pet = widget.pet;
    final dog = _species == PetSpecies.dog;
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          SheetTitle(pet?.name ?? 'Nuovo animale'),
          TextField(
            key: const ValueKey('pet-name'),
            controller: _name,
            autofocus: pet == null,
            maxLength: maxPetNameLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Nome',
              errorText: _nameError,
            ),
            onChanged: (_) => setState(() => _nameError = null),
          ),
          _Label('Specie', style: theme.textTheme.titleSmall),
          SegmentedButton<PetSpecies>(
            key: const ValueKey('pet-species'),
            showSelectedIcon: false,
            segments: [
              for (final species in PetSpecies.values)
                ButtonSegment(
                  value: species,
                  label: Text(species.label),
                  enabled: species != PetSpecies.dog || !widget.otherDog,
                ),
            ],
            selected: {_species},
            onSelectionChanged: _busy
                ? null
                : (value) => setState(() => _species = value.single),
          ),
          if (widget.otherDog && !dog) Text(secondDogText, style: hint),
          if (dog) ...[
            _Label('Razza', style: theme.textTheme.titleSmall),
            SegmentedButton<PetBreed>(
              key: const ValueKey('pet-breed'),
              showSelectedIcon: false,
              segments: [
                for (final breed in PetBreed.values)
                  ButtonSegment(value: breed, label: Text(breed.label)),
              ],
              selected: {_breed},
              onSelectionChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _breed = value.single;
                      if (!_breed.coats.contains(_coat)) {
                        _coat = _breed.coats.firstOrNull ?? _coat;
                      }
                    }),
            ),
            if (_breed.drawn) ...[
              _Label('Mantello', style: theme.textTheme.titleSmall),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final coat in _breed.coats)
                    ChoiceChip(
                      key: ValueKey('pet-coat-${coat.code}'),
                      label: Text(coat.label),
                      selected: coat == _coat,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _coat = coat),
                    ),
                ],
              ),
              SwitchListTile(
                key: const ValueKey('pet-toy'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                ),
                title: const Text('Con il peluche'),
                subtitle: const Text(
                  "Nella casa dell'hub cammina con un peluche in bocca.",
                ),
                value: _withToy,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _withToy = value),
              ),
            ] else
              Text(
                'Per ora si disegna solo il Labrador: questo cane resta '
                "nell'elenco.",
                style: hint,
              ),
          ],
          if (_error case final error?)
            Text(
              error,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          FilledButton(
            key: const ValueKey('pet-save'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.fab),
            ),
            onPressed: _busy ? null : () => unawaited(_save()),
            child: const Text('Salva'),
          ),
          if (pet != null)
            TextButton(
              key: const ValueKey('pet-delete'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: _busy ? null : () => unawaited(_delete(pet)),
              child: const Text('Elimina'),
            ),
        ],
      ),
    );
  }
}

/// Logs a failed change of an animal, with only its code.
void _log(String action, Object error) => developer.log(
  '$action pet failed: ${remoteErrorCode(error)}',
  name: 'settings',
);

/// The name of a choice of the sheet.
class _Label extends StatelessWidget {
  const new(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpacing.xs),
    child: Text(text, style: style),
  );
}
