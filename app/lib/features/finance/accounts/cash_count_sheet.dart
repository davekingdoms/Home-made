import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/numeric_keypad.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of H3 (`docs/spec/conti.md`).
const cashCountTitle = 'Conta i contanti';
const cashCountQuestion = 'Quanti contanti hai adesso?';
const inAppLabel = "Nell'app";
const countedLabel = 'Contati';
const differenceLabel = 'Differenza';
const recordDifferenceLabel = 'Registra la differenza';
const setOpeningLabel = 'Imposta il saldo iniziale';
const balancedText = 'I conti tornano.';
const differenceRecordedSnack = 'Differenza registrata';

/// "Non avevi indicato i contanti al 1° gen: questa conta diventa il saldo
/// iniziale, non una differenza."
String firstCountNote(String day) =>
    'Non avevi indicato i contanti al $day: questa conta diventa il saldo '
    'iniziale, non una differenza.';

/// "Il resto diventa una differenza di cassa di −20,00 €."
String restNote(int cents) =>
    'Il resto diventa una differenza di cassa di ${Money(cents).format()}.';

/// What H3 gives back.
@immutable
sealed class CashCount {
  const new();
}

/// "Registra la differenza": [cents] signed, counted less the balance.
class RecordDifference extends CashCount {
  const new(this.cents);

  final int cents;
}

/// "Imposta il saldo iniziale" at the first count: the [opening] balance,
/// never under zero, and the [rest] that becomes a Differenza di cassa (0
/// without one).
class SetOpening extends CashCount {
  const new({required this.opening, required this.rest});

  final int opening;
  final int rest;
}

/// What the first count of [counted] cents gives, when the movements of the
/// cash add up to [movements]: the opening balance is what makes the two
/// meet, and when it would be negative (a withdrawal not counted, for
/// example) it is 0 and the rest is a difference (it74-2).
SetOpening firstCount({required int counted, required int movements}) {
  final opening = counted - movements;
  return opening < 0
      ? SetOpening(opening: 0, rest: opening)
      : SetOpening(opening: opening, rest: 0);
}

/// Conta i contanti (H3, `docs/spec/conti.md`): the cash counted with the
/// keypad, against the balance of the app ([balance], cents); with no
/// [openingBalance] the first count sets it ([startDay], "1° gen").
class CashCountSheet extends StatefulWidget {
  const new({
    required this.balance,
    required this.openingBalance,
    required this.startDay,
    super.key,
  });

  final int balance;
  final int? openingBalance;
  final String startDay;

  @override
  State<CashCountSheet> createState() => _CashCountSheetState();
}

class _CashCountSheetState extends State<CashCountSheet> {
  /// What was typed: euros, then optionally a comma and up to two digits.
  String _typed = '';

  int get _counted {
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
    final typed = _typed.isNotEmpty;
    final counted = _counted;
    final first = widget.openingBalance == null;
    final difference = counted - widget.balance;
    final opening = firstCount(
      counted: counted,
      movements: widget.balance - (widget.openingBalance ?? 0),
    );

    Widget row(String label, int cents, {bool sign = false}) => Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
        Text(
          Money(cents)
              .format(sign: sign ? MoneySign.always : MoneySign.negativeOnly),
          style: theme.textTheme.bodyLarge?.amount,
        ),
      ],
    );

    Widget note(String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Icon(Symbols.info_rounded, size: 16, color: variant),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: variant),
          ),
        ),
      ],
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
            const SheetTitle(cashCountTitle, subtitle: cashCountQuestion),
            Center(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  Money(counted).format(),
                  style: theme.textTheme.headlineMedium?.amount,
                ),
              ),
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
            if (typed) ...[
              row(inAppLabel, widget.balance),
              row(countedLabel, counted),
              row(differenceLabel, difference, sign: true),
            ],
            if (first) ...[
              note(firstCountNote(widget.startDay)),
              if (typed && opening.rest != 0) note(restNote(opening.rest)),
              FilledButton(
                onPressed: typed
                    ? () => Navigator.of(context).pop<CashCount>(opening)
                    : null,
                child: const Text(setOpeningLabel),
              ),
            ] else if (typed && difference == 0)
              Text(
                balancedText,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              )
            else
              FilledButton(
                onPressed: typed
                    ? () =>
                          Navigator.of(context)
                              .pop<CashCount>(RecordDifference(difference))
                    : null,
                child: const Text(recordDifferenceLabel),
              ),
          ],
        ),
      ),
    );
  }
}
