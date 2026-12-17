import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth;
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/detail/detail_model.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/manual_entry/movement_texts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// A row of a sheet of F2: off with [note] when it cannot be chosen.
@immutable
class SheetOption {
  const new({required this.id, required this.name, this.note, this.avatar});

  final String id;
  final String name;

  /// Why the row is off: "Nella casa dal 3 gen".
  final String? note;

  /// The name whose initial the avatar shows; null without avatar.
  final String? avatar;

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
}) => showDetailSheet<String>(
  context,
  (context) => ChoiceSheet(
    title: title,
    subtitle: subtitle,
    options: options,
    selected: selected,
    footer: footer,
  ),
);

/// The sheet "Pagato da" (`docs/spec/inserimento.md`): one row for each
/// active member, the own member first as "Tu"; a member who starts after
/// [date] (`YYYY-MM-DD`) is off with "Nella casa dal 3 gen".
Future<String?> showPayerSheet(
  BuildContext context, {
  required FinanceSnapshot snapshot,
  required String selected,
  required String date,
  required String subtitle,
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
  return showChoiceSheet(
    context,
    title: payerTitle,
    subtitle: subtitle,
    selected: selected,
    footer: payerNote,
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
    super.key,
  });

  final String title;
  final String? subtitle;
  final List<SheetOption> options;
  final String? selected;
  final String? footer;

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
            for (final option in options)
              Semantics(
                selected: option.id == selected,
                inMutuallyExclusiveGroup: true,
                child: ListTile(
                  enabled: option.enabled,
                  leading: option.avatar == null
                      ? null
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
