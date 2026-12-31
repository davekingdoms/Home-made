import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/features/finance/summary/external_person.dart'
    show PersonInitial;
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show searchable;
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A row of a sheet of F2: off with [note] when it cannot be chosen.
@immutable
class SheetOption {
  const new({
    required this.id,
    required this.name,
    this.note,
    this.avatar,
    this.section,
    this.external = false,
  });

  final String id;
  final String name;

  /// Why the row is off: "Nella casa dal 3 gen".
  final String? note;

  /// The name whose initial the avatar shows; null without avatar.
  final String? avatar;

  /// The title over the row, the first of a group; null without one.
  final String? section;

  /// A person outside the household: a circle with the initial, the cookie
  /// is of the members.
  final bool external;

  bool get enabled => note == null;
}

/// The choice of one row among [options], [selected] ticked; the id, or
/// null when the sheet closes.
Future<String?> showChoiceSheet(
  BuildContext context, {
  required String title,
  required List<SheetOption> options,
  String? subtitle,
  String? selected,
  String? footer,
  Widget? last,
}) => showDetailSheet<String>(
  context,
  (context) => ChoiceSheet(
    title: title,
    subtitle: subtitle,
    options: options,
    selected: selected,
    footer: footer,
    last: last,
  ),
);

/// The sheet "Pagato da" (`docs/spec/inserimento.md`): one row for each
/// active member, the own member first as "Tu"; a member who starts after
/// [date] (`YYYY-MM-DD`) is off with "Nella casa dal 3 gen". Under them the
/// people of the own address book, who paid for the own member
/// (`docs/spec/debiti.md`), and "Nuova persona", which gives back
/// [newPersonId].
Future<String?> showPayerSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required String selected,
  required String date,
  required String subtitle,
  required bool online,
}) {
  final me = snapshot.memberId;
  final members =
      [
        for (final member in snapshot.members.values)
          if (member.active) member,
      ]..sort((a, b) {
        if (a.id == me) return -1;
        if (b.id == me) return 1;
        return memberName(snapshot, a.id).compareTo(memberName(snapshot, b.id));
      });
  final people = [
    for (final person in snapshot.contacts.values)
      if (!person.archived || person.id == selected) person,
  ]..sort((a, b) => searchable(a.name).compareTo(searchable(b.name)));
  return showChoiceSheet(
    context,
    title: payerTitle,
    subtitle: subtitle,
    selected: selected,
    footer: members.length > 1
        ? '$payerNote $payerPeopleNote'
        : payerPeopleNote,
    last: _NewPersonRow(online: online, titled: people.isEmpty),
    options: [
      for (final member in members)
        SheetOption(
          id: member.id,
          name: memberName(snapshot, member.id),
          avatar: avatarName(snapshot, member.id),
          note: member.startDate.compareTo(date) > 0
              ? 'Nella casa dal ${dayMonth(DateTime.parse(member.startDate))}'
              : null,
        ),
      for (final (index, person) in people.indexed)
        SheetOption(
          id: person.id,
          name: person.name,
          avatar: person.name,
          external: true,
          section: index == 0 ? payerPeopleTitle : null,
        ),
    ],
  );
}

/// What [showPayerSheet] gives back for "Nuova persona".
const newPersonId = 'new-person';

/// The title of a group of rows.
class _SectionTitle extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _NewPersonRow extends StatelessWidget {
  const new({required this.online, required this.titled});

  final bool online;

  /// Whether the title of the people goes over it: nobody is there yet.
  final bool titled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (titled) const _SectionTitle(payerPeopleTitle),
      ListTile(
        enabled: online,
        leading: const SizedBox.square(
          dimension: 40,
          child: Icon(Symbols.add_rounded),
        ),
        title: const Text(newPersonOption),
        subtitle: online ? null : const Text(needsConnection),
        onTap: () => Navigator.of(context).pop(newPersonId),
      ),
    ],
  );
}

/// The rows of [showChoiceSheet]: a radio, or the avatar, the name and the
/// note of a row that is off.
class ChoiceSheet extends StatelessWidget {
  const new({
    required this.title,
    required this.options,
    this.subtitle,
    this.selected,
    this.footer,
    this.last,
    super.key,
  });

  final String title;
  final String? subtitle;
  final List<SheetOption> options;
  final String? selected;
  final String? footer;

  /// A row after the options, which is not one of them.
  final Widget? last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variant = theme.colorScheme.onSurfaceVariant;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: SheetTitle(title, subtitle: subtitle),
            ),
            for (final option in options) ...[
              if (option.section case final section?) _SectionTitle(section),
              Semantics(
                selected: option.id == selected,
                inMutuallyExclusiveGroup: true,
                child: ListTile(
                  enabled: option.enabled,
                  leading: option.avatar == null
                      ? null
                      : option.external
                      ? PersonInitial(name: option.avatar!, size: 40)
                      : CookieAvatar(
                          name: option.avatar!,
                          size: 40,
                          style: theme.textTheme.titleMedium,
                        ),
                  title: Text(option.name),
                  subtitle: option.note == null ? null : Text(option.note!),
                  trailing: Icon(
                    option.id == selected
                        ? Symbols.radio_button_checked_rounded
                        : Symbols.radio_button_unchecked_rounded,
                  ),
                  onTap: option.enabled
                      ? () => Navigator.of(context).pop(option.id)
                      : null,
                ),
              ),
            ],
            ?last,
            if (footer case final footer?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.xs,
                  children: [
                    Icon(Symbols.info_rounded, size: 16, color: variant),
                    Expanded(
                      child: Text(
                        footer,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: variant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
