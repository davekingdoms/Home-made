import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/transactions/transactions_view.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The search of Transactions (`docs/spec/movimenti.md`, D1.9), in place
/// of the top bar and the title: the back arrow, the field "Cerca
/// movimenti" and the "✕" that empties it. The text is searched 250 ms
/// after the last key; it is never written in the logs.
class TransactionsSearchField extends ConsumerStatefulWidget {
  const new({super.key});

  /// Wait after the last key.
  static const delay = Duration(milliseconds: 250);

  @override
  ConsumerState<TransactionsSearchField> createState() =>
      _TransactionsSearchFieldState();
}

class _TransactionsSearchFieldState
    extends ConsumerState<TransactionsSearchField> {
  late final TextEditingController _text = TextEditingController(
    text: ref.read(transactionsViewControllerProvider).query ?? '',
  );
  Timer? _wait;

  TransactionsViewController get _views =>
      ref.read(transactionsViewControllerProvider.notifier);

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String text) {
    setState(() {});
    _wait?.cancel();
    _wait = Timer(TransactionsSearchField.delay, () {
      if (mounted) _views.search(text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: AppSizes.topBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Row(
          spacing: AppSpacing.xxs,
          children: [
            IconButton(
              tooltip: 'Chiudi la ricerca',
              onPressed: _views.closeSearch,
              icon: const Icon(Symbols.arrow_back_rounded),
            ),
            Expanded(
              child: TextField(
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.search,
                style: theme.textTheme.bodyLarge,
                decoration: const InputDecoration(
                  hintText: 'Cerca movimenti',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
                onChanged: _changed,
                onSubmitted: (text) {
                  _wait?.cancel();
                  _views.search(text);
                },
              ),
            ),
            if (_text.text.isNotEmpty)
              IconButton(
                tooltip: 'Cancella',
                onPressed: () {
                  _text.clear();
                  _wait?.cancel();
                  setState(() {});
                  _views.search('');
                },
                icon: const Icon(Symbols.close_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
