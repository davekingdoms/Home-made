import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// The tags a line can take: not archived, shared and, on a line "Mia"
/// ([shared] false), the own personal ones.
bool tagAllowed(
  FinanceSnapshot snapshot,
  CachedTag tag, {
  required bool shared,
}) =>
    !tag.archived &&
    (tag.scope == 'shared' ||
        (!shared && tag.ownerMemberId == snapshot.memberId));

/// Opens the sheet of the tags (`docs/spec/dettaglio.md`, "Tag"): more than
/// one at a time; "Fatto" gives the ids chosen.
Future<List<String>?> showTagSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required bool shared,
  required List<String> selected,
  required String subtitle,
}) => showDetailSheet<List<String>>(
  context,
  (context) => _TagSheet(
    snapshot: snapshot,
    shared: shared,
    selected: selected,
    subtitle: subtitle,
  ),
  fullHeight: true,
);

class _TagSheet extends ConsumerStatefulWidget {
  const new({
    required this.snapshot,
    required this.shared,
    required this.selected,
    required this.subtitle,
  });

  final FinanceSnapshot snapshot;
  final bool shared;
  final List<String> selected;
  final String subtitle;

  @override
  ConsumerState<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends ConsumerState<_TagSheet> {
  final _search = TextEditingController();
  late final Set<String> _chosen = {...widget.selected};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final snapshot =
        ref.watch(
          financeControllerProvider.select((state) => state.snapshot),
        ) ??
        widget.snapshot;
    final reachable = ref.watch(
      financeControllerProvider.select((state) => state.reachable),
    );
    final query = _search.text.trim().toLowerCase();
    final tags = [
      for (final tag in snapshot.tags.values)
        if (tagAllowed(snapshot, tag, shared: widget.shared) &&
            tag.name.toLowerCase().contains(query))
          tag,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              SheetTitle('Tag', subtitle: widget.subtitle),
              const SizedBox(height: AppSpacing.md),
              SearchBar(
                controller: _search,
                hintText: 'Cerca tag',
                leading: const Icon(Symbols.search_rounded),
                elevation: const WidgetStatePropertyAll(0),
                backgroundColor: WidgetStatePropertyAll(
                  scheme.surfaceContainerHighest,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.md),
              if (tags.isNotEmpty)
                EntryGroup(
                  children: [
                    for (final tag in tags)
                      Material(
                        color: scheme.surfaceContainerHigh,
                        child: CheckboxListTile(
                          value: _chosen.contains(tag.id),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(tag.name),
                          onChanged: (value) => setState(() {
                            if (value ?? false) {
                              _chosen.add(tag.id);
                            } else {
                              _chosen.remove(tag.id);
                            }
                          }),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: reachable ? () => unawaited(_newTag()) : null,
                  icon: const Icon(Symbols.add_rounded),
                  label: Text(
                    reachable
                        ? 'Nuovo tag'
                        : 'Nuovo tag · Serve la connessione',
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop([..._chosen]),
              child: const Text('Fatto'),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _newTag() async {
    final id = await showDialog<String>(
      context: context,
      builder: (context) => NewTagDialog(personalAllowed: !widget.shared),
    );
    if (id != null && mounted) setState(() => _chosen.add(id));
  }
}

/// "Nuovo tag": the name, shared or personal (personal only on a line
/// "Mia"; in I7 always personal, [onlyPersonal]). It pops the id of the tag
/// made.
class NewTagDialog extends ConsumerStatefulWidget {
  const new({
    this.personalAllowed = true,
    this.onlyPersonal = false,
    super.key,
  });

  final bool personalAllowed;
  final bool onlyPersonal;

  @override
  ConsumerState<NewTagDialog> createState() => _NewTagDialogState();
}

class _NewTagDialogState extends ConsumerState<NewTagDialog> {
  final _name = TextEditingController();
  late bool _personal = widget.onlyPersonal;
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
    final id = const Uuid().v4();
    final result = await ref
        .read(financeControllerProvider.notifier)
        .createTag(id: id, name: _name.text.trim(), personal: _personal);
    if (!mounted) return;
    if (result == OnlineResult.done) {
      Navigator.of(context).pop(id);
      return;
    }
    setState(() {
      _saving = false;
      _error = switch (result) {
        OnlineResult.duplicate => 'Esiste già un tag con questo nome',
        OnlineResult.offline => 'Serve la connessione',
        _ => 'Non è stato possibile creare il tag. Riprova.',
      };
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nuovo tag'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Nome',
            helperText: widget.onlyPersonal
                ? 'Personale: lo vedi solo tu. Puoi renderlo condiviso dopo.'
                : null,
            helperMaxLines: 2,
            errorText: _error,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        if (!widget.onlyPersonal)
          SegmentedButton<bool>(
            segments: [
              const ButtonSegment(value: false, label: Text('Condiviso')),
              ButtonSegment(
                value: true,
                label: const Text('Personale'),
                enabled: widget.personalAllowed,
              ),
            ],
            selected: {_personal},
            onSelectionChanged: (value) =>
                setState(() => _personal = value.single),
          ),
      ],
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
        child: const Text('Crea'),
      ),
    ],
  );
}
