import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/summary/balances_screen.dart';
import 'package:homemade/features/finance/summary/external_person.dart';
import 'package:homemade/features/finance/summary/settlement_expense.dart';
import 'package:homemade/features/finance/summary/summary_controller.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of C3 (`docs/spec/riepilogo-saldi.md`).
const visibilityNote =
    'Il saldo netto di ogni membro è visibile a tutti i membri.';
const betweenYouTitle = 'Conguagli tra voi';
const personTitle = 'Dettaglio persona';
const unknownPersonText = 'Questa persona non è tra i membri della casa.';

/// Dettaglio persona (C3). Of a member of the household: their net balance,
/// visible to every member, and the settlements between the two of you. Of
/// an external person: [ExternalPersonScreen].
class PersonScreen extends ConsumerStatefulWidget {
  const new({required this.personId, super.key});

  final String personId;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  @override
  void initState() {
    super.initState();
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _refresh() =>
      ref.read(summaryControllerProvider.notifier).refresh();

  void _open(String path) => unawaited(
    context.push(path).then((_) {
      if (mounted) unawaited(_refresh());
    }),
  );

  @override
  Widget build(BuildContext context) {
    final external = ref.watch(
      financeControllerProvider.select((state) {
        final snapshot = state.snapshot;
        return snapshot != null &&
            (snapshot.contacts.containsKey(widget.personId) ||
                snapshot.advances.values.any(
                  (advance) => advance.contactId == widget.personId,
                ) ||
                snapshot.debts.values.any(
                  (debt) => debt.contactId == widget.personId,
                ));
      }),
    );
    if (external) return ExternalPersonScreen(contactId: widget.personId);
    final state = ref.watch(summaryControllerProvider);
    final member = state.data?.member(widget.personId);
    return SummaryPage(
      title: member == null
          ? personTitle
          : memberName(state.data!, widget.personId),
      state: state,
      onRefresh: _refresh,
      builder: (data) => _content(context, data, state.online),
    );
  }

  List<Widget> _content(BuildContext context, SummaryData data, bool online) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final id = widget.personId;
    final member = data.member(id);
    if (member == null || id == data.memberId) {
      return [const Text(unknownPersonText)];
    }
    final name = memberName(data, id);
    final cents = data.balances[id] ?? 0;
    final amount = Money(cents).format(sign: MoneySign.always);
    final text = memberBalanceText(cents, own: false);
    final history = [
      for (final settlement in data.settlements)
        if (settlement.otherThan(data.memberId) == id) settlement,
    ];
    return [
      Semantics(
        container: true,
        label: '$name: $amount, $text',
        excludeSemantics: true,
        child: Row(
          spacing: AppSpacing.md,
          children: [
            CookieAvatar(name: name, size: AppSizes.hubAvatar),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: theme.textTheme.titleLarge),
                  Text(
                    amount,
                    style: theme.textTheme.headlineMedium?.amount.copyWith(
                      color: balanceColor(context, cents),
                    ),
                  ),
                  Text(text, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
      Text(
        visibilityNote,
        style: theme.textTheme.bodySmall?.copyWith(color: variant),
      ),
      const SectionTitle(betweenYouTitle),
      if (history.isEmpty)
        Text(
          'Nessun conguaglio con $name.',
          style: theme.textTheme.bodyMedium?.copyWith(color: variant),
        )
      else
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final settlement in history)
                settlementRow(
                  data,
                  settlement,
                  online: online,
                  open: _open,
                  expense: switch (expenseLine(
                    ref.watch(
                      financeControllerProvider.select(
                        (state) => state.snapshot,
                      ),
                    ),
                    settlement.expenseLineId,
                  )) {
                    final line? => expenseShortText(line),
                    null => null,
                  },
                ),
            ],
          ),
        ),
    ];
  }
}
