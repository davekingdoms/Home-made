import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Longest name of a movement and longest note of a line, as the database
/// takes them.
const maxNameLength = 100;
const maxNoteLength = 500;

/// Texts of the dialog of the time, in E1 and in F2.
const timeTitle = 'Ora';
const timeHelp = 'Lascia vuoto per toglierla';
const timeError = 'Scrivi ore e minuti, come 14:05';

final _time = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

/// A dialog with one text of a movement: its name, a note, its time. It
/// pops the text without the spaces around it, also empty: the text is
/// taken away. With [validate] it says why a text is refused, and stays; so
/// with [onSave], which saves the text before the dialog closes.
class DetailTextDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.initial,
    this.help,
    this.hint,
    this.maxLength,
    this.multiline = false,
    this.keyboard,
    this.formatters,
    this.validate,
    this.onSave,
    super.key,
  });

  final String title;
  final String initial;
  final String? help;
  final String? hint;
  final int? maxLength;

  /// More lines: the keyboard goes to a new line, "Salva" saves.
  final bool multiline;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;

  /// The error of a text that is not empty; null when it is fine.
  final String? Function(String text)? validate;

  /// Saves a text other than [initial]: why it was not saved, or null.
  final Future<String?> Function(String text)? onSave;

  @override
  State<DetailTextDialog> createState() => _DetailTextDialogState();
}

class _DetailTextDialogState extends State<DetailTextDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final text = _controller.text.trim();
    var error = text.isEmpty ? null : widget.validate?.call(text);
    if (error == null && widget.onSave != null && text != widget.initial) {
      setState(() => _saving = true);
      error = await widget.onSave!(text);
      if (!mounted) return;
    }
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
    content: TextField(
      controller: _controller,
      autofocus: true,
      readOnly: _saving,
      maxLength: widget.maxLength,
      minLines: widget.multiline ? 3 : null,
      maxLines: widget.multiline ? 6 : 1,
      keyboardType: widget.keyboard,
      inputFormatters: widget.formatters,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: widget.multiline ? null : (_) => unawaited(_save()),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      decoration: InputDecoration(
        labelText: widget.title,
        hintText: widget.hint,
        helperText: widget.help,
        helperMaxLines: 3,
        errorText: _error,
        errorMaxLines: 2,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      TextButton(
        onPressed: _saving ? null : () => unawaited(_save()),
        child: const Text('Salva'),
      ),
    ],
  );
}

/// Asks a time with the keyboard of the numbers, from [current] (`HH:MM`):
/// null when the dialog closes without saving, an empty text for no time.
Future<String?> askTime(
  BuildContext context,
  String? current, {
  Future<String?> Function(String text)? onSave,
}) => showDialog<String>(
  context: context,
  builder: (context) => DetailTextDialog(
    title: timeTitle,
    initial: current ?? '',
    help: timeHelp,
    hint: '14:05',
    keyboard: TextInputType.number,
    formatters: const [TimeInputFormatter()],
    validate: (text) => _time.hasMatch(text) ? null : timeError,
    onSave: onSave,
  ),
);

/// Keeps the digits of a time and puts the colon: "1405" is "14:05", "830"
/// is "08:30".
class TimeInputFormatter extends TextInputFormatter {
  const new();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    // No hour begins with 3 or more: the zero is left out.
    if (digits.isNotEmpty && int.parse(digits[0]) > 2) digits = '0$digits';
    if (digits.length > 4) digits = digits.substring(0, 4);
    final text = digits.length <= 2
        ? digits
        : '${digits.substring(0, 2)}:${digits.substring(2)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
