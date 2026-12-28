import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/links/text_sharer.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/danger_dialog.dart';
import 'package:homemade/features/finance/accounts/accounts_screen.dart'
    show offlineText;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/category_sheet.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/finance_bar.dart';
import 'package:homemade/features/finance/summary/balances_screen.dart'
    show SectionTitle;
import 'package:homemade/features/finance/summary/repaid_sheet.dart';
import 'package:homemade/features/finance/summary/summary_parts.dart';
import 'package:homemade/features/finance/transactions/transactions_screen.dart'
    show detailPath;
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of the external people (`docs/spec/riepilogo-saldi.md`, C2 and C3).
const externalPeopleTitle = 'Persone esterne';
const openAdvancesTitle = 'Aperti';
const closedAdvancesTitle = 'Chiusi';
const noOpenAdvancesText = 'Nessun anticipo aperto.';
const repaidLabel = 'Segna come rimborsato';
const reminderLabel = 'Invia promemoria';
const writeOffLabel = 'Trasforma in spesa';
const writeOffTitle = 'Trasformare in spesa?';
const writeOffAction = 'Trasforma';
const writtenOffSnack = 'Trasformato in spesa';

/// Days after the expense when C1 says that an advance still waits
/// (it8-2).
const oldAdvanceDays = 30;

/// "1 anticipo in sospeso da più di 30 giorni".
String oldAdvancesTitle(int count) => count == 1
    ? '1 anticipo in sospeso da più di $oldAdvanceDays giorni'
    : '$count anticipi in sospeso da più di $oldAdvanceDays giorni';

/// The reminder (C-14): "Ciao Marta, ti ricordo i 20,00 € per Pizzeria di
/// prova del 12 nov. Grazie!".
String reminderText(FinanceSnapshot snapshot, OwedAdvance owed) {
  final what =
      owed.line.shownName ??
      snapshot.transactions[owed.line.transactionId]?.description;
  return 'Ciao ${personName(snapshot, owed.advance)}, ti ricordo i '
      '${Money(owed.owedCents).format()}'
      '${what == null ? '' : ' per $what'} del '
      '${shortDayText(owed.line.movementDate)}. Grazie!';
}

/// Why "Trasforma in spesa" is off for [owed]: after a refund the line is
/// split, only by who paid and never an installment; null when it can be.
String? writeOffBlocked(FinanceSnapshot snapshot, OwedAdvance owed) {
  if (owed.residual == owed.advance.expectedCents) return null;
  if (owed.line.paidByMemberId != snapshot.memberId) {
    return 'Dopo un rimborso solo chi ha pagato può trasformare il resto in '
        'spesa.';
  }
  if (owed.line.installmentPlanId != null) {
    return 'Una rata non si divide: per trasformarla in spesa annulla prima '
        'i rimborsi.';
  }
  return null;
}

/// The circle with the initial of an external person: the cookie is of the
/// members.
class PersonInitial extends StatelessWidget {
  const new({required this.name, this.size = AppSizes.listAvatar, super.key});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: Text(
          name.isEmpty ? '' : name.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: size > AppSizes.listAvatar
              ? theme.textTheme.titleLarge
              : theme.textTheme.titleMedium,
        ),
      ),
    );
  }
}

/// "Persone esterne" of C2: a row for each open advance, to C3.
class ExternalPeopleCard extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.advances,
    required this.today,
    required this.open,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final List<OwedAdvance> advances;
  final DateTime today;
  final void Function(String path) open;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final owed in advances)
          ListTile(
            key: ValueKey('external-${owed.advance.id}'),
            leading: PersonInitial(name: personName(snapshot, owed.advance)),
            title: Text(personName(snapshot, owed.advance)),
            subtitle: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: owesText(owed),
                    style: TextStyle(color: context.appColors.credito),
                  ),
                  TextSpan(
                    text:
                        '\n${owed.sharedText} · '
                        '${sinceText(owed.daysOn(today))}',
                  ),
                ],
              ),
            ),
            trailing: const Icon(Symbols.chevron_right_rounded),
            onTap: () => open(personPath(owed.advance.contactId)),
          ),
      ],
    ),
  );
}

/// C3 of an external person: their advances, open with the actions and
/// closed. It reads the cache of the finances, also offline.
class ExternalPersonScreen extends ConsumerStatefulWidget {
  const new({required this.contactId, super.key});

  final String contactId;

  @override
  ConsumerState<ExternalPersonScreen> createState() =>
      _ExternalPersonScreenState();
}

class _ExternalPersonScreenState extends ConsumerState<ExternalPersonScreen> {
  /// The advance being made an expense.
  String? _busy;

  Future<void> _refresh() =>
      ref.read(financeControllerProvider.notifier).refresh();

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

  Future<void> _repaid(FinanceSnapshot snapshot, OwedAdvance owed) async {
    final done = await showDetailSheet<String>(
      context,
      (context) => RepaidSheet(snapshot: snapshot, owed: owed),
    );
    if (done != null && mounted) _snack(done);
  }

  Future<void> _writeOff(FinanceSnapshot snapshot, OwedAdvance owed) async {
    final left = Money(owed.residual).format();
    var category = owed.line.categoryId;
    if (category == null) {
      category = await showCategorySheet(
        context,
        snapshot: snapshot,
        kind: 'expense',
        shared: owed.others.isNotEmpty,
        subtitle: '${lineTitle(snapshot, owed.line)} · riga Spesa · $left',
      );
      if (category == null || !mounted) return;
    }
    final confirmed = await confirmDanger(
      context,
      title: writeOffTitle,
      text:
          '$left diventano una spesa normale e non aspetti più il rimborso. '
          'Puoi tornare indietro da «Rimborsabile da terzi» nel movimento.',
      action: writeOffAction,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = owed.advance.id);
    final chosen = category;
    final lineId = const Uuid().v4();
    final outcome = await ref
        .read(financeControllerProvider.notifier)
        .advanceAction(
          owed.advance,
          (remote, version) => remote.writeOffAdvance(
            advanceId: owed.advance.id,
            version: version,
            categoryId: chosen,
            expenseLineId: lineId,
          ),
        );
    if (!mounted) return;
    setState(() => _busy = null);
    _snack(
      directMessage(outcome, done: writtenOffSnack, refusal: advanceRefusal),
    );
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    if (snapshot == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final all = [
      for (final owed in owedAdvances(snapshot))
        if (owed.advance.contactId == widget.contactId) owed,
    ];
    final open = [
      for (final owed in all)
        if (owed.open) owed,
    ];
    final closed = [
      for (final owed in all)
        if (!owed.open) owed,
    ];
    final name =
        snapshot.contacts[widget.contactId]?.name ??
        all.firstOrNull?.advance.contactName ??
        snapshot.advances.values
            .where((advance) => advance.contactId == widget.contactId)
            .firstOrNull
            ?.contactName ??
        '';
    final total = open.fold(0, (sum, owed) => sum + owed.owedCents);
    final note = theme.textTheme.bodyMedium?.copyWith(color: variant);
    return Scaffold(
      appBar: AppBar(
        actions: [if (!finance.reachable) const FinanceStatusChip(offlineText)],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          children: [
            ContentColumn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.cardGap,
                children: [
                  Column(
                    spacing: AppSpacing.xxs,
                    children: [
                      PersonInitial(name: name, size: 64),
                      Semantics(
                        header: true,
                        child: Text(
                          name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      if (total > 0)
                        Text(
                          'Ti deve ${Money(total).format()}',
                          style: theme.textTheme.titleSmall?.amount.copyWith(
                            color: context.appColors.credito,
                          ),
                        ),
                    ],
                  ),
                  if (all.isEmpty)
                    Text('Nessun anticipo con $name.', style: note)
                  else ...[
                    const SectionTitle(openAdvancesTitle),
                    if (open.isEmpty) Text(noOpenAdvancesText, style: note),
                    for (final owed in open)
                      _OpenAdvanceCard(
                        snapshot: snapshot,
                        owed: owed,
                        online: finance.reachable,
                        busy: _busy != null,
                        onRepaid: () => unawaited(_repaid(snapshot, owed)),
                        onReminder: () => unawaited(
                          ref.read(textSharerProvider)(
                            reminderText(snapshot, owed),
                          ),
                        ),
                        onWriteOff: () => unawaited(_writeOff(snapshot, owed)),
                      ),
                    if (closed.isNotEmpty) ...[
                      const SectionTitle(closedAdvancesTitle),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (final owed in closed)
                              _ClosedAdvanceRow(snapshot: snapshot, owed: owed),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An open advance: what it is for, the own part and what came back, with
/// "Segna come rimborsato", "Invia promemoria" and "Trasforma in spesa". A
/// tap on the text opens the movement.
class _OpenAdvanceCard extends StatelessWidget {
  const new({
    required this.snapshot,
    required this.owed,
    required this.online,
    required this.busy,
    required this.onRepaid,
    required this.onReminder,
    required this.onWriteOff,
  });

  final FinanceSnapshot snapshot;
  final OwedAdvance owed;
  final bool online;
  final bool busy;
  final VoidCallback onRepaid;
  final VoidCallback onReminder;
  final VoidCallback onWriteOff;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final back = owed.shareCents - owed.owedCents;
    final blocked = writeOffBlocked(snapshot, owed);
    final off = !online || busy;
    final compact = context.buttonStyles.compact;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => context.go(detailPath(owed.line.transactionId)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    spacing: AppSpacing.xs,
                    children: [
                      Expanded(
                        child: Text(
                          lineTitle(snapshot, owed.line),
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                      Text(
                        Money(owed.owedCents).format(),
                        style: theme.textTheme.bodyLarge?.listAmount.copyWith(
                          color: context.appColors.credito,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    [
                      shortDayText(owed.line.movementDate),
                      'tua parte ${Money(owed.shareCents).format()}',
                      if (back > 0) 'rimborsati ${Money(back).format()}',
                    ].join(' · '),
                    style: small,
                  ),
                  Text(owed.sharedText, style: small),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.xs,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    FilledButton(
                      style: compact,
                      onPressed: off ? null : onRepaid,
                      child: const Text(repaidLabel),
                    ),
                    FilledButton.tonalIcon(
                      style: context.buttonStyles.tonal.merge(compact),
                      onPressed: onReminder,
                      icon: const Icon(
                        Symbols.share_rounded,
                        size: AppSizes.iconSmall,
                      ),
                      label: const Text(reminderLabel),
                    ),
                    OutlinedButton(
                      style: compact,
                      onPressed: off || blocked != null ? null : onWriteOff,
                      child: const Text(writeOffLabel),
                    ),
                  ],
                ),
                if (blocked != null) Text(blocked, style: small),
                if (!online) Text(needsConnection, style: small),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A closed advance: when, with whom it was shared and how it ended; a tap
/// opens the movement, where it can be undone.
class _ClosedAdvanceRow extends StatelessWidget {
  const new({required this.snapshot, required this.owed});

  final FinanceSnapshot snapshot;
  final OwedAdvance owed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    final refundedOn = owed.refundedOn;
    return ListTile(
      title: Text(lineTitle(snapshot, owed.line)),
      subtitle: Text(
        [
          shortDayText(owed.line.movementDate),
          if (owed.others.isEmpty)
            'solo a te'
          else
            'condiviso con ${joinNames(owed.others)}',
          if (owed.advance.writtenOff)
            'trasformato in spesa'
          else if (refundedOn != null)
            'rimborsato il ${shortDayText(refundedOn)}',
        ].join(' · '),
      ),
      trailing: Text(
        Money(owed.shareCents).format(),
        style: theme.textTheme.bodyLarge?.listAmount.copyWith(color: variant),
      ),
      onTap: () => context.go(detailPath(owed.line.transactionId)),
    );
  }
}
