import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart'
    show DayField, InvestmentSheet;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pet_care_parts.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/pets/reminder_sheet.dart' show saveLabel;
import 'package:material_ui/material_ui.dart';

/// Texts of the sheet "Dati" (`docs/spec/animali.md`, section 4).
const detailsTitle = 'Dati';
const sexLabel = 'Sesso';
const birthLabel = 'Nascita';
const microchipLabel = 'Microchip';
const microchipHelp = '15 cifre';

/// What a tap on "Sterilizzata" or "Castrato" chooses.
const neuteredChoices = <bool?>[true, false, null];

/// "Sì", "No", "Non so".
String neuteredText(bool? neutered) => switch (neutered) {
  true => 'Sì',
  false => 'No',
  null => 'Non so',
};
const microchipError = 'Il microchip ha 15 cifre.';
const vetNameLabel = 'Nome del veterinario';
const vetPhoneLabel = 'Telefono del veterinario';
const vetPhoneError = 'Scrivi un numero di telefono.';

/// Digits of a microchip and longest name of a vet (`pets`).
const microchipLength = 15;
const maxVetNameLength = 80;

/// What `pets_vet_phone_check` takes.
final vetPhonePattern = RegExp(r'^[+]?[0-9][0-9 ()./-]{2,29}$');

/// The address that opens the phone app on [phone], as it is written.
Uri phoneUri(String phone) =>
    Uri(scheme: 'tel', path: phone.replaceAll(RegExp('[^+0-9]'), ''));

/// "Dati" of [pet]: sex and neutering, birth, microchip and vet, all
/// optional. It saves by itself and closes with true; a failure stays in the
/// sheet.
class PetDetailsSheet extends ConsumerStatefulWidget {
  const new({required this.pet, super.key});

  final Pet pet;

  @override
  ConsumerState<PetDetailsSheet> createState() => _PetDetailsSheetState();
}

class _PetDetailsSheetState extends ConsumerState<PetDetailsSheet> {
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late PetSex? _sex = widget.pet.details.sex;
  late bool? _neutered = widget.pet.details.neutered;
  late DateTime? _birth = widget.pet.details.birthDate;
  late final _microchip = TextEditingController(
    text: widget.pet.details.microchip,
  );
  late final _vetName = TextEditingController(text: widget.pet.details.vetName);
  late final _vetPhone = TextEditingController(
    text: widget.pet.details.vetPhone,
  );
  String? _microchipError;
  String? _phoneError;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _microchip.dispose();
    _vetName.dispose();
    _vetPhone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final microchip = textOrNull(_microchip.text);
    final phone = textOrNull(_vetPhone.text);
    setState(() {
      _error = null;
      _microchipError = microchip != null && microchip.length != microchipLength
          ? microchipError
          : null;
      _phoneError = phone != null && !vetPhonePattern.hasMatch(phone)
          ? vetPhoneError
          : null;
      _busy = _microchipError == null && _phoneError == null;
    });
    if (!_busy) return;
    try {
      await ref
          .read(petsRepositoryProvider)
          .updateDetails(
            widget.pet.id,
            PetDetails(
              sex: _sex,
              neutered: _neutered,
              birthDate: _birth,
              microchip: microchip,
              vetName: textOrNull(_vetName.text),
              vetPhone: phone,
            ),
            before: widget.pet.details,
          );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = petCareFailure(error);
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => InvestmentSheet(
    children: [
      SheetTitle(detailsTitle, subtitle: widget.pet.name),
      PetCareChoice<PetSex>(
        label: sexLabel,
        values: PetSex.values,
        labelOf: (sex) => sex.label,
        selected: _sex,
        // A second tap takes it away.
        onSelected: _busy
            ? null
            : (sex) => setState(() => _sex = sex == _sex ? null : sex),
      ),
      if (_sex case final sex?)
        PetCareChoice<bool?>(
          label: sex.neuteredLabel,
          values: neuteredChoices,
          labelOf: neuteredText,
          selected: _neutered,
          onSelected: _busy
              ? null
              : (neutered) => setState(() => _neutered = neutered),
        ),
      DayField(
        label: birthLabel,
        date: _birth,
        today: _today,
        onChanged: _busy ? null : (date) => setState(() => _birth = date),
        onCleared: _busy ? null : () => setState(() => _birth = null),
      ),
      TextField(
        key: const ValueKey('pet-microchip'),
        controller: _microchip,
        enabled: !_busy,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(microchipLength),
        ],
        decoration: InputDecoration(
          labelText: microchipLabel,
          helperText: microchipHelp,
          errorText: _microchipError,
        ),
      ),
      TextField(
        key: const ValueKey('pet-vet-name'),
        controller: _vetName,
        enabled: !_busy,
        maxLength: maxVetNameLength,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: vetNameLabel,
          counterText: '',
        ),
      ),
      TextField(
        key: const ValueKey('pet-vet-phone'),
        controller: _vetPhone,
        enabled: !_busy,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(
          labelText: vetPhoneLabel,
          errorText: _phoneError,
        ),
      ),
      if (_error case final error?) SheetError(error),
      FilledButton(
        key: const ValueKey('pet-details-save'),
        onPressed: _busy ? null : () => unawaited(_save()),
        child: const Text(saveLabel),
      ),
    ],
  );
}
