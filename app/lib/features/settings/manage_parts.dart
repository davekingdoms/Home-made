import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart'
    show needsConnection;
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of the actions of I6, I7 and I8 (`docs/spec/impostazioni.md`).
const renameLabel = 'Rinomina';
const mergeIntoLabel = 'Unisci in…';
const archiveLabel = 'Archivia';
const restoreLabel = 'Ripristina';
const changeNotSaved = 'Non salvato: riprova';

/// Longest name of a category or of a tag.
const manageNameLength = 60;

/// The writes of a page that manages a list (I6, I7, I8): one at a time,
/// each with its outcome in a snack bar.
mixin ManageWrites<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Whether a write is under way.
  bool saving = false;

  /// Reads the finances again when the page opens.
  void refreshOnOpen() {
    // Not while the tree builds: the read changes the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        await ref.read(financeControllerProvider.notifier).refresh();
      }
    });
  }

  /// Runs [call]: [done] when it is saved, [duplicate] when the name is
  /// already used. Whether it is saved.
  Future<bool> write(
    Future<OnlineResult> Function(FinanceController controller) call, {
    required String done,
    String duplicate = changeNotSaved,
  }) async {
    setState(() => saving = true);
    final result = await call(ref.read(financeControllerProvider.notifier));
    if (!mounted) return false;
    setState(() => saving = false);
    say(switch (result) {
      OnlineResult.done => done,
      OnlineResult.offline => needsConnection,
      OnlineResult.duplicate => duplicate,
      OnlineResult.failed => changeNotSaved,
    });
    return result == OnlineResult.done;
  }

  /// Shows [text] in a snack bar.
  void say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
}

/// A sheet with a [title] and its [children], as tall as they are.
class ManageSheet extends StatelessWidget {
  const new({
    required this.title,
    required this.children,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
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
          SheetTitle(title, subtitle: subtitle),
          ...children,
        ],
      ),
    ),
  );
}

/// An action of a [ManageSheet]: it pops [action]. With a [reason] it is
/// off and says why.
class ManageAction<T> extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.action,
    this.reason,
    super.key,
  });

  final IconData icon;
  final String title;
  final T action;
  final String? reason;

  @override
  Widget build(BuildContext context) => DetailEntry(
    icon: icon,
    title: title,
    value: '',
    disabledNote: reason,
    onTap: reason == null ? () => Navigator.of(context).pop(action) : null,
  );
}

/// A choice among [choices], each with its id and its name; the id chosen.
Future<String?> showManageChoice(
  BuildContext context, {
  required String title,
  required String subtitle,
  required IconData icon,
  required List<({String id, String name})> choices,
}) => showDetailSheet<String>(
  context,
  (context) => ManageSheet(
    title: title,
    subtitle: subtitle,
    children: [
      EntryGroup(
        children: [
          for (final choice in choices)
            ManageAction(icon: icon, title: choice.name, action: choice.id),
        ],
      ),
    ],
  ),
);

/// Asks before an action: "Annulla" or [confirm].
Future<bool> confirmManage(
  BuildContext context, {
  required String title,
  required String text,
  required String confirm,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    ) ??
    false;

/// What to do with a personal category or tag whose name a shared one
/// already has.
enum TakenName { merge, rename }

/// "Rendi condivisa" with a name already used (`docs/spec/categorie.md`,
/// section 2): merge into the shared one, when [canMerge], or rename.
Future<TakenName?> askTakenName(
  BuildContext context, {
  required String title,
  required String text,
  required bool canMerge,
}) => showDialog<TakenName>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(text),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annulla'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(TakenName.rename),
        child: const Text(renameLabel),
      ),
      if (canMerge)
        FilledButton(
          onPressed: () => Navigator.of(context).pop(TakenName.merge),
          child: const Text('Unisci'),
        ),
    ],
  ),
);

/// The icon at the end of a row whose tap opens its actions.
const manageMoreIcon = Icon(Symbols.more_vert_rounded);
