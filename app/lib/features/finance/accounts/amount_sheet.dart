import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/app_text_theme.dart';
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

/// What the sheet gives back: the amount, signed, or nothing saved when
/// `skipped`.
typedef AmountChoice = ({int cents, bool skipped});

/// An amount typed with the keypad, always positive, with the switch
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
  /// What was typed: euros, then optionally a comma and up to two digits.
  late String _typed = _initialText();
  late bool _debt = (widget.initialCents ?? 0) < 0;

  String _initialText() {
    final cents = widget.initialCents?.abs();
    if (cents == null || cents == 0) return '';
    final rest = cents % 100;
    return rest == 0
        ? '${cents ~/ 100}'
        : '${cents ~/ 100},${rest.toString().padLeft(2, '0')}';
  }

  int get _cents {
    if (_typed.isEmpty) return 0;
    final [euros, ...rest] = _typed.split(',');
    final cents = rest.isEmpty ? '00' : rest.single.padRight(2, '0');
    return int.parse(euros.isEmpty ? '0' : euros) * 100 + int.parse(cents);
  }

  void _digit(int digit) => setState(() {
    final parts = _typed.split(',');
    if (parts.length == 2 && parts[1].length == 2) return;
    if (parts.length == 1 && parts[0].length >= 7) return;
    _typed = _typed == '0' ? '$digit' : '$_typed$digit';
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final signed = _debt ? -_cents : _cents;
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
            SheetTitle(widget.title, subtitle: widget.subtitle),
            Center(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  Money(signed).format(),
                  style: theme.textTheme.headlineMedium?.amount,
                ),
              ),
            ),
            if (widget.debtSwitch)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(debtLabel),
                value: _debt,
                onChanged: (value) => setState(() => _debt = value),
              ),
            Center(
              child: SizedBox(
                width: 280,
                child: NumericKeypad(
                  onDigit: _digit,
                  onDecimalSeparator: _typed.contains(',')
                      ? null
                      : () => setState(
                          () => _typed = _typed.isEmpty ? '0,' : '$_typed,',
                        ),
                  onBackspace: _typed.isEmpty
                      ? null
                      : () => setState(
                          () => _typed = _typed.substring(0, _typed.length - 1),
                        ),
                ),
              ),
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
