import 'dart:async';

import 'package:homemade/features/finance/analytics/analysis_period.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_text_theme.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The sheet "Periodo" of the Analysis (`docs/spec/analisi.md`, G1.1): a
/// month, a quarter, a year or the days chosen, from the start date to
/// today. It pops the period of "Mostra …".
class AnalysisPeriodSheet extends StatefulWidget {
  const new({
    required this.initial,
    required this.start,
    required this.today,
    this.kinds = AnalysisPeriodKind.values,
    this.action = 'Mostra',
    super.key,
  });

  final AnalysisPeriod initial;

  /// The kinds to choose from; with one, as the year of a report, there is
  /// no choice of kind.
  final List<AnalysisPeriodKind> kinds;

  /// The verb of the button, before the period.
  final String action;

  /// The own start date: nothing before it can be chosen.
  final DateTime start;
  final DateTime today;

  @override
  State<AnalysisPeriodSheet> createState() => _AnalysisPeriodSheetState();
}

class _AnalysisPeriodSheetState extends State<AnalysisPeriodSheet> {
  late AnalysisPeriod _period = widget.initial;

  /// The year of the months and of the quarters shown.
  late int _year = widget.initial.from.year;

  DateTime get _start => widget.start;
  DateTime get _today => widget.today;

  bool _available(AnalysisPeriod period) =>
      !period.to.isBefore(_start) && !period.from.isAfter(_today);

  void _choose(AnalysisPeriod period) => setState(() => _period = period);

  /// The period of [kind] around the last day of the one chosen.
  void _chooseKind(AnalysisPeriodKind kind) {
    final day = _clamp(_period.to);
    final period = switch (kind) {
      AnalysisPeriodKind.month => AnalysisPeriod.month(day),
      AnalysisPeriodKind.quarter => AnalysisPeriod.quarter(day),
      AnalysisPeriodKind.year => AnalysisPeriod.year(day),
      AnalysisPeriodKind.range => AnalysisPeriod.range(
        _clamp(_period.from),
        day,
      ),
    };
    setState(() {
      _period = period;
      _year = period.from.year;
    });
  }

  DateTime _clamp(DateTime day) {
    if (day.isBefore(_start)) return _start;
    return day.isAfter(_today) ? _today : day;
  }

  Future<void> _pickDay({required bool first}) async {
    final picked = await showDatePicker(
      context: context,
      // The arrows of G1 may have gone partly before the start date.
      initialDate: _clamp(first ? _period.from : _period.to),
      firstDate: _start,
      lastDate: _today,
    );
    if (picked == null || !mounted) return;
    final other = first ? _period.to : _period.from;
    // The other end follows when it would be on the wrong side.
    final moved = first ? other.isBefore(picked) : other.isAfter(picked);
    final end = moved ? picked : other;
    _choose(
      first
          ? AnalysisPeriod.range(picked, end)
          : AnalysisPeriod.range(end, picked),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          const SheetTitle('Periodo'),
          if (widget.kinds.length > 1)
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                for (final kind in widget.kinds)
                  ChoiceChip(
                    label: Text(kind.label),
                    showCheckmark: false,
                    selected: _period.kind == kind,
                    onSelected: (_) => _chooseKind(kind),
                  ),
              ],
            ),
          ...switch (_period.kind) {
            AnalysisPeriodKind.month => [_yearRow(context), _months()],
            AnalysisPeriodKind.quarter => [_yearRow(context), _quarters()],
            AnalysisPeriodKind.year => [_years()],
            AnalysisPeriodKind.range => [_days()],
          },
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
            ),
            onPressed: () => Navigator.of(context).pop(_period),
            child: Text('${widget.action} ${_period.inText}'),
          ),
        ],
      ),
    ),
  );

  Widget _yearRow(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Anno precedente',
        onPressed: _year > _start.year ? () => setState(() => _year--) : null,
        icon: const Icon(Symbols.chevron_left_rounded),
      ),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            '$_year',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.amount,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Anno successivo',
        onPressed: _year < _today.year ? () => setState(() => _year++) : null,
        icon: const Icon(Symbols.chevron_right_rounded),
      ),
    ],
  );

  Widget _months() => _Grid(
    columns: 4,
    children: [
      for (var month = 1; month <= 12; month++)
        _pill(
          AnalysisPeriod.month(DateTime(_year, month)),
          shortMonth(DateTime(_year, month)),
          spoken: italianMonth(DateTime(_year, month)),
        ),
    ],
  );

  Widget _quarters() => _Grid(
    columns: 2,
    children: [
      for (final (index, month) in const [1, 4, 7, 10].indexed)
        _pill(
          AnalysisPeriod.quarter(DateTime(_year, month)),
          'Q${index + 1} · ${shortMonth(DateTime(_year, month))} – '
          '${shortMonth(DateTime(_year, month + 2))}',
          spoken:
              'Q${index + 1}, ${italianMonth(DateTime(_year, month))} – '
              '${italianMonth(DateTime(_year, month + 2))}',
        ),
    ],
  );

  Widget _years() => _Grid(
    columns: 3,
    children: [
      for (var year = _start.year; year <= _today.year; year++)
        _pill(AnalysisPeriod.year(DateTime(year)), '$year'),
    ],
  );

  Widget _pill(AnalysisPeriod period, String label, {String? spoken}) =>
      _PeriodPill(
        label: label,
        spoken: spoken,
        selected: period == _period,
        onTap: _available(period) ? () => _choose(period) : null,
      );

  Widget _days() => EntryGroup(
    children: [
      DetailEntry(
        icon: Symbols.event_rounded,
        title: 'Dal',
        value: formatItalianDate(_period.from),
        strongValue: true,
        onTap: () => unawaited(_pickDay(first: true)),
      ),
      DetailEntry(
        icon: Symbols.event_rounded,
        title: 'Al',
        value: formatItalianDate(_period.to),
        strongValue: true,
        onTap: () => unawaited(_pickDay(first: false)),
      ),
    ],
  );
}

/// Rows of [columns] cells as wide as one another.
class _Grid extends StatelessWidget {
  const new({required this.columns, required this.children});

  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    spacing: AppSpacing.xs,
    children: [
      for (var first = 0; first < children.length; first += columns)
        Row(
          spacing: AppSpacing.xs,
          children: [
            for (var index = first; index < first + columns; index++)
              Expanded(
                child: index < children.length
                    ? children[index]
                    : const SizedBox.shrink(),
              ),
          ],
        ),
    ],
  );
}

/// A month, a quarter or a year to choose; without [onTap] it is outside
/// the days with movements.
class _PeriodPill extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    this.spoken,
  });

  final String label;

  /// Read in place of [label]: the whole name of the month.
  final String? spoken;
  final bool selected;
  final VoidCallback? onTap;

  /// Under the disabled ones, half of the one of a disabled button: they
  /// are many.
  static const double _disabledContainer = AppOpacities.disabledContainer / 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onTap != null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: spoken ?? label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: !enabled
            ? scheme.onSurface.withValues(alpha: _disabledContainer)
            : selected
            ? scheme.primary
            : scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: AppSizes.minTouchTarget,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style:
                        withWeight(
                          theme.textTheme.bodyMedium!,
                          selected ? FontWeight.w600 : FontWeight.w500,
                        ).copyWith(
                          color: !enabled
                              ? scheme.onSurface.withValues(
                                  alpha: AppOpacities.disabledContent,
                                )
                              : selected
                              ? scheme.onPrimary
                              : scheme.onSurface,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
