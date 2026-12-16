import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart';
import 'package:homemade/features/finance/accounts/amount_sheet.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of H5 (`docs/spec/conti.md`).
const manualAccountTitle = 'Nuovo conto manuale';
const manualNameLabel = 'Nome';
const manualNameHint = 'Carta di prova';
const todayBalanceTitle = 'Saldo di oggi';
const todayDebtTitle = 'Debito di oggi';
const manualAccountNote =
    'Usalo per un conto che la banca non collega, per esempio una carta di '
    'credito. Spese ed entrate si inseriscono a mano con il +.';
const manualSaveFailed = 'Conto non creato: riprova';
const manualNeedsConnection = 'Serve la connessione';
const closeLabel = 'Chiudi';

/// Conto manuale (H5): name, type (Conto, Carta di credito, Altro) and the
/// balance of today, which is the opening balance (a card has a debt,
/// saved negative). Saved with the network; then H2 of the new account.
class ManualAccountScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ManualAccountScreen> createState() =>
      _ManualAccountScreenState();
}

class _ManualAccountScreenState extends ConsumerState<ManualAccountScreen> {
  final _name = TextEditingController();
  ManualAccountType _type = ManualAccountType.account;

  /// Always positive; the sign comes from the type.
  int? _cents;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _card => _type == ManualAccountType.card;

  int? get _opening {
    final cents = _cents;
    if (cents == null) return null;
    return _card ? -cents : cents;
  }

  Future<void> _chooseAmount() async {
    final chosen = await showDetailSheet<AmountChoice>(
      context,
      (context) => AmountSheet(
        title: _card ? todayDebtTitle : todayBalanceTitle,
        initialCents: _cents,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _cents = chosen.cents.abs());
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await ref
          .read(bankLinkRepositoryProvider)
          .createManualAccount(
            name: name,
            type: _type,
            openingBalanceCents: _opening,
          );
      unawaited(_refreshCache());
      unawaited(router.pushReplacement<void>(accountPath(id)));
    } on Object catch (error) {
      developer.log(
        'create account failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      setState(() => _saving = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              BankLinkError.of(error) == BankLinkError.connection
                  ? manualNeedsConnection
                  : manualSaveFailed,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _refreshCache() async {
    try {
      await ref.read(financeControllerProvider.notifier).refresh();
    } on Object {
      // The cache says on its own that it was not updated.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSave = _name.text.trim().isNotEmpty && !_saving;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: closeLabel,
          icon: const Icon(Symbols.close_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text(manualAccountTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: TextButton(
              onPressed: canSave ? () => unawaited(_save()) : null,
              child: const Text(saveLabel),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          ContentColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.lg,
              children: [
                TextField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: manualNameLabel,
                    hintText: manualNameHint,
                  ),
                ),
                SegmentedButton<ManualAccountType>(
                  segments: [
                    for (final type in ManualAccountType.values)
                      ButtonSegment(value: type, label: Text(type.label)),
                  ],
                  selected: {_type},
                  showSelectedIcon: false,
                  onSelectionChanged: (types) =>
                      setState(() => _type = types.single),
                ),
                EntryGroup(
                  children: [
                    DetailEntry(
                      icon: Symbols.account_balance_wallet_rounded,
                      title: _card ? todayDebtTitle : todayBalanceTitle,
                      value: Money(_opening ?? 0).format(),
                      onTap: _saving ? null : () => unawaited(_chooseAmount()),
                    ),
                  ],
                ),
                Text(
                  manualAccountNote,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
