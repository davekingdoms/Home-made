import 'package:homemade/core/money/amount_input.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/amount_field.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the sheet "Saldo iniziale" (H2.5).
const openingTitle = 'Saldo iniziale';
const openingNote =
    "Non è un'entrata e non conta nel bilancio: cambia solo il saldo del "
    'conto.';
const debtLabel = 'Debito';
const dontKnowLabel = 'Non lo so: conterò i contanti';
const saveLabel = 'Salva';
const amountFieldLabel = 'Importo';

/// What the sheet gives back: the amount, signed, or nothing saved when
/// `skipped`.
typedef AmountChoice = ({int cents, bool skipped});

/// An amount typed with the keyboard, always positive, with the switch
/// "Debito" for a card (the amount saved negative), a note and "Salva";
/// with [skipLabel] also a button that closes without saving.
class AmountSheet extends StatefulWidget {
  const new({
    required this.title,
    this.subtitle,
    this.initialCents,
    this.debtSwitch = false,
    this.note,
    this.skipLabel,
    super.key,
  });

  final String title;
  final String? subtitle;

  /// Signed; null for none.
  final int? initialCents;

  /// The switch "Debito".
  final bool debtSwitch;
  final String? note;
  final String? skipLabel;

  @override
  State<AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<AmountSheet> {
  late final _amount = AmountController(widget.initialCents ?? 0);
  late bool _debt = (widget.initialCents ?? 0) < 0;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final signed = _debt ? -_amount.cents : _amount.cents;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          // Above the keyboard.
          AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            SheetTitle(widget.title, subtitle: widget.subtitle),
            AmountField(
              controller: _amount,
              label: amountFieldLabel,
              sign: _debt ? Money.minus : '',
              autofocus: true,
              onChanged: () => setState(() {}),
            ),
            if (widget.debtSwitch)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(debtLabel),
                value: _debt,
                onChanged: (value) => setState(() => _debt = value),
              ),

            if (widget.note case final note?)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xs,
                children: [
                  Icon(Symbols.info_rounded, size: 16, color: variant),
                  Expanded(
                    child: Text(
                      note,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: variant,
                      ),
                    ),
                  ),
                ],
              ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context)
                      .pop<AmountChoice>((cents: signed, skipped: false)),
              child: const Text(saveLabel),
            ),
            if (widget.skipLabel case final label?)
              TextButton(
                onPressed: () =>
                    Navigator.of(context)
                        .pop<AmountChoice>((cents: 0, skipped: true)),
                child: Text(label),
              ),
          ],
        ),
      ),
    );
  }
}
