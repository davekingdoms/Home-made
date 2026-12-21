import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/account_photo.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/transactions/transaction_list.dart'
    show formerMember;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/settings/default_shares.dart';
import 'package:homemade/features/settings/household_settings_repository.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The note of I5 under "Valide dal".
const sharesNote =
    'Valgono per le spese da classificare con data da quel giorno; quelle '
    'già classificate non cambiano.';

/// The help of "Valide dal" when the household has not started.
const sharesNotStartedHelp =
    "Prima dell'inizio della casa valgono dalla data di inizio.";

/// "La somma deve fare 100%: ora 105,0%."
String sharesSumError(int tenths) =>
    'La somma deve fare 100%: ora ${formatTenths(tenths)}%.';

/// The help of "Valide dal": "Da oggi indietro fino al 1° novembre.".
String validFromHelp(
  ValidFromRange range,
  DateTime householdStart,
  DateTime today,
) {
  if (range.fixed) {
    return range.notStarted(householdStart, today)
        ? sharesNotStartedHelp
        : 'Valgono dal ${formatItalianDayInYear(range.first, range.first)}.';
  }
  if (isSameDay(range.first, range.last)) return 'Solo da oggi.';
  return 'Da oggi indietro fino al '
      '${formatItalianDayInYear(range.first, range.last)}.';
}

/// Quote predefinite (I5), only with two members or more: the share of
/// each active member in percent, "Uguali", "Valide dal", "Salva" with the
/// sum at 100%, and the history of the versions, read only
/// (`docs/spec/impostazioni.md`, I5). It reads the cache of the finances,
/// so it opens offline too; saving needs the network.
class SharesScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SharesScreen> createState() => _SharesScreenState();
}

class _SharesScreenState extends ConsumerState<SharesScreen> {
  /// The members of the rows, set at the first snapshot.
  List<CachedMember>? _members;
  final _controllers = <String, TextEditingController>{};

  /// Whether the shares are equal ("Uguali"): saved as 1 each.
  bool _equal = false;
  DateTime? _validFrom;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(financeControllerProvider.notifier).refresh());
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  DateTime _today() => dateOnly(ref.read(wallClockProvider)());

  /// Fills the rows from the latest version, once.
  void _start(FinanceSnapshot snapshot) {
    if (_members != null) return;
    final members = shareMembers(snapshot);
    final ids = [for (final member in members) member.id];
    final latest = latestShareSet(snapshot);
    final weights = latest?.weights ?? equalWeightsOf(ids);
    final tenths = percentTenths(weights, ids);
    _members = members;
    _equal = equalWeights(weights, ids);
    for (final id in ids) {
      _controllers[id] = TextEditingController(text: formatTenths(tenths[id]!));
    }
  }

  /// The tenths in the fields; null for a field that is not a percentage.
  Map<String, int?> get _tenths => {
    for (final MapEntry(:key, :value) in _controllers.entries)
      key: parseTenths(value.text),
  };

  void _pickEqual() {
    final members = _members;
    if (members == null) return;
    setState(() {
      _equal = true;
      for (final member in members) {
        _controllers[member.id]!.text = formatTenths(
          equalTenths(members.length),
        );
      }
    });
  }

  Future<void> _pickDate(ValidFromRange range) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _validFrom ?? range.last,
      firstDate: range.first,
      lastDate: range.last,
      currentDate: _today(),
    );
    if (picked == null || !mounted) return;
    setState(() => _validFrom = dateOnly(picked));
  }

  Future<void> _save(DateTime validFrom) async {
    final members = _members;
    if (members == null) return;
    final weights = _equal
        ? equalWeightsOf([for (final member in members) member.id])
        : weightsOf({
            for (final MapEntry(:key, :value) in _tenths.entries) key: value!,
          });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    String message;
    var saved = false;
    try {
      await ref
          .read(householdSettingsRepositoryProvider)
          .setDefaultShares(validFrom: validFrom, weights: weights);
      unawaited(ref.read(financeControllerProvider.notifier).refresh());
      message = 'Quote salvate';
      saved = true;
    } on Object catch (error) {
      developer.log(
        'save default shares failed: ${remoteErrorCode(error)}',
        name: 'settings',
      );
      message = RemoteFailure.of(error) == RemoteFailure.connection
          ? needsConnection
          : 'Quote non salvate. Riprova.';
    }
    if (mounted) setState(() => _saving = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
    if (saved && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    final title = screenByCode('I5').title;
    if (snapshot == null) {
      return SettingsPage(
        title: title,
        children: const [
          Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }
    _start(snapshot);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final offline =
        !finance.reachable || finance.freshness == FinanceFreshness.offline;
    final today = _today();
    final householdStart = dateOnly(
      DateTime.parse(snapshot.householdStartDate),
    );
    final range = validFromRange(snapshot, today);
    var validFrom = _validFrom ?? (range.fixed ? range.first : range.last);
    if (validFrom.isBefore(range.first)) validFrom = range.first;
    if (validFrom.isAfter(range.last)) validFrom = range.last;
    final members = _members!;
    final tenths = _tenths;
    final complete = tenths.values.every((value) => value != null);
    final sum = tenths.values.fold(0, (a, b) => a + (b ?? 0));
    final sumOk = _equal || (complete && sum == fullTenths);
    return SettingsPage(
      title: title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xxs,
            AppSpacing.sm,
            0,
            AppSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Quota di ciascuno',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              FilledButton.tonal(
                key: const ValueKey('shares-equal'),
                style: context.buttonStyles.tonal,
                onPressed: _pickEqual,
                child: const Text('Uguali'),
              ),
            ],
          ),
        ),
        SettingsCard(
          indent: SettingsCard.avatarDividerIndent,
          children: [
            for (final member in members)
              _ShareRow(
                member: member,
                own: member.id == snapshot.memberId,
                controller: _controllers[member.id]!,
                onChanged: () => setState(() => _equal = false),
              ),
          ],
        ),
        if (!sumOk)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
              0,
            ),
            child: Semantics(
              liveRegion: true,
              child: Row(
                spacing: AppSpacing.xxs,
                children: [
                  Icon(
                    Symbols.error_rounded,
                    size: AppSizes.iconSmall - 4,
                    color: scheme.error,
                  ),
                  Expanded(
                    child: Text(
                      complete
                          ? sharesSumError(sum)
                          : 'Scrivi una percentuale da 0 a 100.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.xl),
        InkWell(
          key: const ValueKey('shares-valid-from'),
          borderRadius: BorderRadius.circular(AppRadii.textField),
          onTap: range.fixed ? null : () => unawaited(_pickDate(range)),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: 'Valide dal',
              helperText: validFromHelp(range, householdStart, today),
              helperMaxLines: 2,
              suffixIcon: Icon(
                range.fixed
                    ? Symbols.lock_rounded
                    : Symbols.calendar_month_rounded,
              ),
            ),
            child: Text(
              formatItalianDate(validFrom),
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ),
        const SettingsNote(sharesNote),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          key: const ValueKey('shares-save'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
          ),
          onPressed: !sumOk || offline || _saving
              ? null
              : () => unawaited(_save(validFrom)),
          child: _saving
              ? const SizedBox.square(
                  dimension: AppSizes.iconSmall,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Salva'),
        ),
        if (offline)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              needsConnection,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        const SettingsGroupTitle('Storico'),
        SettingsCard(
          indent: 0,
          children: [
            for (final entry in shareHistory(snapshot))
              _HistoryRow(entry: entry, snapshot: snapshot, today: today),
          ],
        ),
      ],
    );
  }
}

/// A member with the field of their share, in percent.
class _ShareRow extends StatelessWidget {
  const new({
    required this.member,
    required this.own,
    required this.controller,
    required this.onChanged,
  });

  /// Width of the field, as in the board.
  static const double fieldWidth = 104;

  final CachedMember member;
  final bool own;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = member.displayName ?? formerMember;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          spacing: AppSpacing.md,
          children: [
            AccountPhoto(name: name, url: null, size: AppSizes.listAvatar),
            Expanded(
              child: Text(
                own ? '$name (tu)' : name,
                style: theme.textTheme.bodyLarge,
              ),
            ),
            SizedBox(
              width: fieldWidth,
              child: TextField(
                key: ValueKey('share-${member.id}'),
                controller: controller,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                  LengthLimitingTextInputFormatter(5),
                ],
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                onChanged: (_) => onChanged(),
                decoration: InputDecoration(
                  suffixText: '%',
                  semanticCounterText: '',
                  hintText: '0',
                  isDense: true,
                  suffixStyle: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A version in "Storico": "Dal 1° nov · 50% · 50%", then its members.
class _HistoryRow extends StatelessWidget {
  const new({required this.entry, required this.snapshot, required this.today});

  final ShareHistoryEntry entry;
  final FinanceSnapshot snapshot;
  final DateTime today;

  String _name(String id) {
    if (id == snapshot.memberId) return 'Tu';
    final member = snapshot.members[id];
    return member != null && member.active && member.displayName != null
        ? member.displayName!
        : formerMember;
  }

  @override
  Widget build(BuildContext context) {
    final percents = [
      for (final share in entry.shares) compactPercent(share.tenths),
    ];
    return SettingsTile(
      key: ValueKey('share-history-${entry.validFrom}'),
      title:
          'Dal ${shortDay(entry.validFrom, today)} · ${percents.join(' · ')}',
      subtitle: [for (final share in entry.shares) _name(share.memberId)]
          .join(', '),
      minHeight: 60,
    );
  }
}
