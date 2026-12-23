import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/line_state.dart';
import 'package:homemade/features/finance/detail/advance_model.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/detail/split_sheet.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show searchable;
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// How E4 ended.
enum AdvanceOutcome {
  /// The whole line is an advance, or an open one changed.
  saved,

  /// A new line is the advance; the line keeps the rest.
  split,

  /// "Non rimborsabile".
  cleared,
}

/// Opens E4 (`docs/spec/dettaglio.md`) for [line] of [detail], with the
/// category, the shares and the tags of [state], also the ones not saved
/// yet; null when it closes without saving.
Future<AdvanceOutcome?> showAdvanceSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required TransactionDetail detail,
  required DetailLine line,
  required LineState state,
  required String title,
}) => showDetailSheet<AdvanceOutcome>(
  context,
  (context) => AdvanceSheet(
    snapshot: snapshot,
    detail: detail,
    line: line,
    state: state,
    title: title,
  ),
);

/// E4: the person, the amount expected, who gets it back, "Salva" and, on
/// an open advance, "Non rimborsabile".
class AdvanceSheet extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.detail,
    required this.line,
    required this.state,
    required this.title,
    super.key,
  });

  final FinanceSnapshot snapshot;
  final TransactionDetail detail;
  final DetailLine line;
  final LineState state;

  /// The title of the movement.
  final String title;

  @override
  ConsumerState<AdvanceSheet> createState() => _AdvanceSheetState();
}

class _AdvanceSheetState extends ConsumerState<AdvanceSheet> {
  late PersonChoice? _person = _firstPerson();
  late int _cents = _total;

  /// The new line of the advance when the line is split: the same id when
  /// the call goes again with the same amount.
  String _advanceLineId = const Uuid().v4();
  bool _saving = false;
  String? _error;

  CachedLine get _line => widget.line.line;
  CachedAdvance? get _advance => widget.line.advance;
  int get _total => _line.amountCents.abs();

  /// The person of the open advance, or of the one that was made an expense
  /// if still in the address book.
  PersonChoice? _firstPerson() {
    if (_advance case final advance?) {
      return (id: advance.contactId, name: advance.contactName);
    }
    final old =
        widget.snapshot.contacts[widget.snapshot.advances[_line.id]?.contactId];
    return old == null || old.archived ? null : (id: old.id, name: old.name);
  }

  /// Why the amount is the whole line; null when it can be written.
  String? get _lockedReason {
    if (_advance != null) {
      return "L'importo non si cambia: togli l'anticipo e rifallo";
    }
    if (!widget.detail.owner) {
      return 'La riga intera: solo chi ha pagato può dividerla';
    }
    if (_line.installmentPlanId != null ||
        widget.detail.transaction?.installmentPlanId != null) {
      return 'Le rate non si dividono';
    }
    return null;
  }

  Future<void> _choosePerson() async {
    final person = await showPersonSheet(
      context,
      snapshot: widget.snapshot,
      selected: _person?.id,
    );
    if (person != null && mounted) setState(() => _person = person);
  }

  Future<void> _writeAmount() async {
    final cents = await showDialog<int>(
      context: context,
      builder: (context) =>
          AmountDialog(title: 'Importo atteso', initial: _cents, max: _total),
    );
    if (cents == null || cents <= 0 || cents == _cents || !mounted) return;
    setState(() {
      _cents = cents;
      _advanceLineId = const Uuid().v4();
    });
  }

  Future<void> _run(
    AdvanceOutcome done,
    Future<Direct<Object>> Function(FinanceController controller) action,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final outcome = await action(ref.read(financeControllerProvider.notifier));
    if (!mounted) return;
    if (outcome.status == DirectStatus.done) {
      Navigator.of(context).pop(done);
      return;
    }
    setState(() {
      _saving = false;
      _error = directMessage(outcome, done: '', refusal: advanceRefusal);
    });
  }

  Future<void> _save(PersonChoice person) {
    final split = _cents < _total;
    return _run(
      split ? AdvanceOutcome.split : AdvanceOutcome.saved,
      (controller) => controller.lineAction(
        _line.id,
        (remote, version) => remote.saveAdvance(
          advanceJson(
            lineId: _line.id,
            version: version,
            contactId: person.id,
            expectedCents: _cents,
            advanceLineId: split ? _advanceLineId : null,
            state: widget.state,
          ),
        ),
      ),
    );
  }

  Future<void> _clear() => _run(
    AdvanceOutcome.cleared,
    (controller) => controller.lineAction(
      _line.id,
      (remote, version) =>
          remote.clearAdvance(lineId: _line.id, version: version),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final snapshot = widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final advance = _advance;
    final refunded = advance == null
        ? 0
        : advance.expectedCents - residualOf(snapshot, advance);
    final locked = _lockedReason;
    final rest = _total - _cents;
    final kind = _line.kind;
    final restKind = kind == null
        ? 'da classificare'
        : kindLabel(kind, _line.amountCents);
    final shares = previewShares(
      _line.copyWith(amountCents: -_cents),
      weightsOf(widget.state.shares, _line, snapshot),
      snapshot,
    );
    final creditors = creditorsText(snapshot, shares);
    final person = _person;
    final what = !widget.detail.owner
        ? 'la tua riga'
        : 'riga ${kindLabel(widget.state.kind, _line.amountCents)}';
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
            SheetTitle(
              'Rimborsabile da terzi',
              subtitle: '${widget.title} · $what · ${Money(_total).format()}',
            ),
            SheetField(
              icon: Symbols.person_rounded,
              label: 'Persona',
              value: person?.name,
              helper: 'Dalla tua rubrica · cerca o «+ Nuova persona»',
              onTap: _saving ? null : () => unawaited(_choosePerson()),
            ),
            SheetField(
              icon: Symbols.payments_rounded,
              label: 'Importo atteso',
              value: Money(_cents).format(),
              helper:
                  locked ??
                  (rest == 0
                      ? null
                      : 'Il resto, ${Money(rest).format()}, resta $restKind'),
              locked: locked != null,
              onTap: _saving || locked != null
                  ? null
                  : () => unawaited(_writeAmount()),
            ),
            Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  ExcludeSemantics(
                    child: CookieAvatar(
                      name: avatarName(
                        snapshot,
                        shares.any(
                              (share) => share.memberId == snapshot.memberId,
                            )
                            ? snapshot.memberId
                            : shares.first.memberId,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          creditors.owed,
                          style: withWeight(
                            theme.textTheme.bodyLarge!.amount,
                            FontWeight.w600,
                          ).copyWith(color: scheme.primary),
                        ),
                        if (creditors.shared case final shared?)
                          Text(
                            shared,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        if (refunded > 0)
                          Text(
                            'Rimborsati ${Money(refunded).format()} · restano '
                            '${Money(_cents - refunded).format()}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_error case final error?) SheetError(error),
            if (!reachable)
              Text(
                needsConnection,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.fab),
              ),
              onPressed: person == null || _saving || !reachable
                  ? null
                  : () => unawaited(_save(person)),
              child: const Text('Salva'),
            ),
            if (advance != null)
              TextButton(
                onPressed: _saving || !reachable || refunded > 0
                    ? null
                    : () => unawaited(_clear()),
                child: Text(
                  refunded > 0
                      ? 'Non rimborsabile · Annulla prima i rimborsi'
                      : 'Non rimborsabile',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A field of E4 and of "Segna come rimborsato" (C3) that opens something:
/// its icon, the label, the value and the text under it; with [locked] a
/// lock on the right.
class SheetField extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.helper,
    this.locked = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String? value;
  final String? helper;
  final bool locked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: !locked,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.small),
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          prefixIcon: Icon(icon),
          suffixIcon: locked ? const Icon(Symbols.lock_rounded) : null,
        ),
        child: value == null
            ? null
            : Text(
                value!,
                style: Theme.of(context).textTheme.bodyLarge?.amount,
              ),
      ),
    ),
  );
}

/// A person of the own address book.
typedef PersonChoice = ({String id, String name});

/// Opens the own address book: the search, the people not archived and
/// "+ Nuova persona". The person chosen, or null.
Future<PersonChoice?> showPersonSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  String? selected,
}) => showDetailSheet<PersonChoice>(
  context,
  (context) => _PersonSheet(snapshot: snapshot, selected: selected),
  fullHeight: true,
);

class _PersonSheet extends ConsumerStatefulWidget {
  const new({required this.snapshot, this.selected});

  final FinanceSnapshot snapshot;
  final String? selected;

  @override
  ConsumerState<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends ConsumerState<_PersonSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _newPerson() async {
    final person = await showDialog<PersonChoice>(
      context: context,
      builder: (context) => NewPersonDialog(initial: _search.text.trim()),
    );
    if (person != null && mounted) Navigator.of(context).pop(person);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final query = searchable(_search.text.trim());
    final people = [
      for (final contact in snapshot.contacts.values)
        if (!contact.archived && searchable(contact.name).contains(query))
          contact,
    ]..sort((a, b) => searchable(a.name).compareTo(searchable(b.name)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      children: [
        const SheetTitle('Persona', subtitle: 'Dalla tua rubrica'),
        const SizedBox(height: AppSpacing.md),
        SearchBar(
          controller: _search,
          hintText: 'Cerca persona',
          leading: const Icon(Symbols.search_rounded),
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStatePropertyAll(
            scheme.surfaceContainerHighest,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        if (people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              query.isEmpty
                  ? 'La rubrica è vuota: aggiungi la prima persona.'
                  : 'Nessuna persona con questo nome.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        else
          EntryGroup(
            children: [
              for (final person in people)
                DetailEntry(
                  icon: person.id == widget.selected
                      ? Symbols.check_rounded
                      : Symbols.person_rounded,
                  title: person.name,
                  value: '',
                  onTap: () =>
                      Navigator.of(context)
                          .pop((id: person.id, name: person.name)),
                ),
            ],
          ),
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: reachable ? () => unawaited(_newPerson()) : null,
            icon: const Icon(Symbols.add_rounded),
            label: Text(
              reachable ? 'Nuova persona' : 'Nuova persona · $needsConnection',
            ),
          ),
        ),
      ],
    );
  }
}

/// "Nuova persona": the name. It pops the person made.
class NewPersonDialog extends ConsumerStatefulWidget {
  const new({this.initial = '', super.key});

  /// What was searched.
  final String initial;

  @override
  ConsumerState<NewPersonDialog> createState() => _NewPersonDialogState();
}

class _NewPersonDialogState extends ConsumerState<NewPersonDialog> {
  late final _name = TextEditingController(text: widget.initial);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final person = (id: const Uuid().v4(), name: _name.text.trim());
    final result = await ref
        .read(financeControllerProvider.notifier)
        .createContact(id: person.id, name: person.name);
    if (!mounted) return;
    if (result == OnlineResult.done) {
      Navigator.of(context).pop(person);
      return;
    }
    setState(() {
      _saving = false;
      _error = result == OnlineResult.offline
          ? needsConnection
          : 'Non è stato possibile aggiungere la persona. Riprova.';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nuova persona'),
    content: TextField(
      controller: _name,
      autofocus: true,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: 'Nome',
        helperText: 'Solo nella tua rubrica.',
        errorText: _error,
      ),
      onChanged: (_) => setState(() => _error = null),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isNotEmpty && !_saving
            ? () => unawaited(_save())
            : null,
        child: const Text('Aggiungi'),
      ),
    ],
  );
}
