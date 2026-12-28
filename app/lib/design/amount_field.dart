import 'package:homemade/core/money/amount_input.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:homemade/theme/text_scale.dart';
import 'package:material_ui/material_ui.dart';

/// The decoration of a field drawn inside its own box: no borders of the
/// theme, no padding.
InputDecoration bareInput({required String hintText, TextStyle? hintStyle}) =>
    InputDecoration(
      isCollapsed: true,
      contentPadding: EdgeInsets.zero,
      // Once something is written the field is as wide as its text.
      maintainHintSize: false,
      hintText: hintText,
      hintStyle: hintStyle,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
    );

/// Opens the keyboard on the field of [node]. The back of Android closes the
/// keyboard and leaves the focus where it is: there asking for the focus
/// again does nothing.
void openKeyboard(FocusNode node) {
  final field = node.hasFocus
      ? node.context?.findAncestorStateOfType<EditableTextState>()
      : null;
  if (field == null) {
    node.requestFocus();
  } else {
    field.requestKeyboard();
  }
}

/// The amount of a sheet or of a new movement (section 8 of
/// `docs/spec/stile.md`): large and in the middle, written with the numeric
/// keyboard of the system, with "€" after it.
///
/// The whole box takes the tap; while it is written it has the border in
/// `primary`.
class AmountField extends StatefulWidget {
  const new({
    required this.controller,
    required this.label,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.max,
    this.sign = '',
    this.color,
    this.style,
    this.onChanged,
    super.key,
  });

  final AmountController controller;

  /// What the screen reader says before the amount.
  final String label;

  /// The same one for the whole life of the field.
  final FocusNode? focusNode;

  /// Whether the keyboard opens with the field: not when the amount is
  /// already the likely one.
  final bool autofocus;
  final bool enabled;

  /// The most that can be written, in cents.
  final int? max;

  /// "+" before an income.
  final String sign;

  /// Null for `onSurface`.
  final Color? color;

  /// Null for `headlineMedium`.
  final TextStyle? style;

  /// After each change of the text.
  final VoidCallback? onChanged;

  @override
  State<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<AmountField> {
  FocusNode? _ownNode;
  late final FocusNode _node = widget.focusNode ?? (_ownNode = FocusNode());

  @override
  void initState() {
    super.initState();
    _node.addListener(_selectAll);
  }

  @override
  void dispose() {
    _node.removeListener(_selectAll);
    _ownNode?.dispose();
    super.dispose();
  }

  /// The first tap selects the whole amount, to type in its place; the next
  /// ones move the cursor.
  void _selectAll() {
    if (!_node.hasFocus) return;
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.controller.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = (widget.style ?? theme.textTheme.headlineMedium)?.amount
        .copyWith(color: widget.color ?? scheme.onSurface);
    final node = _node;
    return ListenableBuilder(
      listenable: node,
      builder: (context, child) => Material(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner),
          side: node.hasFocus
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
      child: InkWell(
        excludeFromSemantics: true,
        canRequestFocus: false,
        onTap: widget.enabled ? () => openKeyboard(node) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: AppTextScale.clamp(
            maxScaleFactor: AppTextScale.amountMax,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.sign.isNotEmpty) Text(widget.sign, style: style),
                Flexible(
                  child: IntrinsicWidth(
                    child: Semantics(
                      label: widget.label,
                      child: TextField(
                        controller: widget.controller,
                        focusNode: node,
                        autofocus: widget.autofocus,
                        enabled: widget.enabled,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        inputFormatters: [AmountInput(max: widget.max)],
                        style: style,
                        decoration: bareInput(
                          hintText: '0,00',
                          hintStyle: style?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        onChanged: (_) => widget.onChanged?.call(),
                      ),
                    ),
                  ),
                ),
                ExcludeSemantics(child: Text(' €', style: style)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
