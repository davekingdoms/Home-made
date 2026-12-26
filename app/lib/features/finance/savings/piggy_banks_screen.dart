import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/analytics/analysis_cards.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/savings/piggy_bank_model.dart';
import 'package:homemade/features/finance/savings/piggy_bank_parts.dart';
import 'package:homemade/features/finance/savings/piggy_banks_controller.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of C4 (`docs/spec/riepilogo-saldi.md`).
const newPiggyBankLabel = 'Nuovo salvadanaio';
const noPiggyBanksTitle = 'Nessun salvadanaio';
const noPiggyBanksText =
    'Accantona una parte dei tuoi soldi per un obiettivo: resta sul tuo '
    "conto, l'app tiene il conto.";
const readPiggyBanksFailedText = 'Non riesco a leggere i salvadanai';

/// "Archiviati (1)".
String archivedPiggyBanksText(int count) => 'Archiviati ($count)';

/// Salvadanai (C4): a card for each piggy bank, the archived ones closed
/// at the bottom.
class PiggyBanksScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PiggyBanksScreen> createState() => _PiggyBanksScreenState();
}

class _PiggyBanksScreenState extends ConsumerState<PiggyBanksScreen> {
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    unawaited(readPiggyBanks(ref));
  }

  void _create() => context.go(newPiggyBankPath);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(piggyBanksControllerProvider);
    final snapshot = ref.watch(
      financeControllerProvider.select((state) => state.snapshot),
    );
    final data = state.data;
    final create = state.offline ? null : _create;
    return Scaffold(
      appBar: AppBar(
        title: const Text(piggyBanksTitle),
        actions: [if (state.offline) const FinanceStatusChip(offlineText)],
      ),
      floatingActionButton: data == null || data.active.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: create,
              icon: const Icon(Symbols.add_rounded),
              label: const Text(newPiggyBankLabel),
            ),
      body: RefreshIndicator(
        onRefresh: ref.read(piggyBanksControllerProvider.notifier).refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.xs,
            AppSpacing.screenMargin,
            // The last card stays above the button.
            AppSizes.fab + 2 * AppSpacing.xl,
          ),
          children: [
            ContentColumn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.cardGap,
                children: data == null
                    ? [PiggyBanksMissing(state: state)]
                    : _content(data, snapshot, create),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    PiggyBanksData data,
    FinanceSnapshot? snapshot,
    VoidCallback? create,
  ) {
    final theme = Theme.of(context);
    final archived = data.archived;
    final variant = theme.colorScheme.onSurfaceVariant;
    Widget card(PiggyBank bank) => Card(
      clipBehavior: Clip.antiAlias,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: () => context.go(piggyBankPath(bank.id)),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.cardPadding),
              child: PiggyBankSummary(bank: bank, snapshot: snapshot),
            ),
          ),
        ),
      ),
    );
    return [
      if (data.active.isEmpty)
        AnalysisMessage(
          icon: Symbols.savings_rounded,
          title: noPiggyBanksTitle,
          text: noPiggyBanksText,
          compact: archived.isNotEmpty,
          action: FilledButton(
            onPressed: create,
            child: const Text(createPiggyBankLabel),
          ),
        ),
      for (final bank in data.active) card(bank),
      if (archived.isNotEmpty) ...[
        Semantics(
          button: true,
          expanded: _showArchived,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.card),
            onTap: () => setState(() => _showArchived = !_showArchived),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Row(
                  spacing: AppSpacing.sm,
                  children: [
                    Icon(
                      _showArchived
                          ? Symbols.expand_less_rounded
                          : Symbols.expand_more_rounded,
                      color: variant,
                    ),
                    Expanded(
                      child: Text(
                        archivedPiggyBanksText(archived.length),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: variant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_showArchived)
          for (final bank in archived) card(bank),
      ],
    ];
  }
}

/// Reads the piggy banks of a screen that opens, and the finances for the
/// names of the members and of the accounts when they are not there yet; it
/// ends with the piggy banks.
Future<void> readPiggyBanks(WidgetRef ref) {
  if (ref.read(financeControllerProvider).snapshot == null) {
    unawaited(
      Future.microtask(ref.read(financeControllerProvider.notifier).refresh),
    );
  }
  // After the first frame: a provider does not change while building.
  return Future.microtask(
    ref.read(piggyBanksControllerProvider.notifier).refresh,
  );
}

/// Without piggy banks to show: the wait, or why they are not there.
class PiggyBanksMissing extends ConsumerWidget {
  const new({required this.state, super.key});

  final PiggyBanksState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) => state.failed
      ? AnalysisMessage(
          icon: state.offline
              ? Symbols.cloud_off_rounded
              : Symbols.error_rounded,
          title: readPiggyBanksFailedText,
          text: state.offline ? piggyBanksNeedConnection : null,
          action: FilledButton(
            onPressed: () => unawaited(
              ref.read(piggyBanksControllerProvider.notifier).refresh(),
            ),
            child: const Text('Riprova'),
          ),
        )
      : const Padding(
          padding: EdgeInsets.all(AppSpacing.xl),
          child: Center(child: CircularProgressIndicator()),
        );
}
