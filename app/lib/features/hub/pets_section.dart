import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_section_card.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart'
    show dayMonth, dayMonthYear;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/finance_section.dart'
    show unknownValue, unknownValueSpoken;
import 'package:homemade/features/pets/pet_care.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pets_section.g.dart';

const _name = 'Animali';
const _nextVisit = 'Prossima visita';
const _next = 'Prossimo';
const _toDo = 'da fare';

/// Whether the section Animali shows in the hub.
@riverpod
bool hubHasPets(Ref ref) =>
    ref.watch(developmentFeaturesProvider).contains(DevelopmentFeature.pets);

/// The section Animali of the hub (`docs/spec/hub.md`, section 3.3), from
/// [reading] on [today]; everything opens M1 with [open].
HubSection petsHubSection(
  AsyncValue<PetSummary> reading, {
  required DateTime today,
  required void Function() open,
}) {
  final summary = reading.value;
  final loading = summary == null && !reading.hasError;
  final cookie = _cookie(summary, loading: loading, open: open);
  final pill = _pill(summary, today, loading: loading, open: open);
  return HubSection(
    id: 'pets',
    icon: Symbols.pets_rounded,
    name: _name,
    feature: loading ? null : _feature(summary, today),
    cookie: cookie,
    pill: pill,
    facts: [
      HubQuickFact(value: cookie.value ?? unknownValue, label: cookie.label),
      HubQuickFact(
        value: pill.value ?? unknownValue,
        label: pill.caption ?? pill.label,
      ),
    ],
    onTap: open,
  );
}

HubFeature _feature(PetSummary? summary, DateTime today) {
  if (summary == null) {
    return const HubFeature(
      label: _nextVisit,
      value: unknownValue,
      semanticLabel: '$_name, $_nextVisit: $unknownValueSpoken',
    );
  }
  final badge = summary.pets == 0 ? 'Per iniziare' : null;
  final value = switch (summary.nextVisitDate) {
    final date? => _visitText(date, summary.nextVisitTime, today),
    null => 'Nessuna',
  };
  return HubFeature(
    label: _nextVisit,
    value: value,
    badge: badge,
    semanticLabel: [
      _name,
      ?badge,
      '$_nextVisit: ${value.toLowerCase()}',
    ].join(', '),
  );
}

/// "Oggi, 10:30", "Domani", "18 gennaio"; the time only when it is close,
/// the year only when it is almost a year away.
String _visitText(DateTime date, String? time, DateTime today) =>
    switch (daysBetween(today, date)) {
      0 => ['Oggi', ?time].join(', '),
      1 => ['Domani', ?time].join(', '),
      _ => _spokenDay(date, today),
    };

/// "18 gennaio", with the year when it is almost a year away.
String _spokenDay(DateTime date, DateTime today) => needsYear(date, today)
    ? formatItalianDate(date)
    : formatItalianDayInYear(date, date);

HubCookie _cookie(
  PetSummary? summary, {
  required bool loading,
  required void Function() open,
}) {
  if (summary == null) {
    return HubCookie(
      value: loading ? null : unknownValue,
      label: _toDo,
      semanticLabel:
          '$_name, $_toDo: ${loading ? 'caricamento' : unknownValueSpoken}',
      onTap: open,
    );
  }
  final count = summary.toDo;
  return HubCookie(
    value: count > 99 ? '99+' : '$count',
    label: _toDo,
    semanticLabel: '$_name, $count ${count == 1 ? 'cosa' : 'cose'} $_toDo',
    onTap: open,
  );
}

HubPill _pill(
  PetSummary? summary,
  DateTime today, {
  required bool loading,
  required void Function() open,
}) {
  const spoken = '$_name, prossimo promemoria';
  if (summary == null) {
    return HubPill(
      label: _next,
      value: loading ? null : unknownValue,
      semanticLabel: '$spoken: ${loading ? 'caricamento' : unknownValueSpoken}',
      onTap: loading ? null : open,
    );
  }
  final date = summary.nextReminderDate;
  if (date == null) {
    return HubPill(
      label: _next,
      value: 'Nessuno',
      semanticLabel: '$spoken: nessuno',
      onTap: open,
    );
  }
  final far = needsYear(date, today);
  return HubPill(
    label: _next,
    value: far ? dayMonthYear(date) : dayMonth(date),
    caption: summary.nextReminderName,
    semanticLabel:
        '$spoken: ${summary.nextReminderName}, '
        '${_spokenDay(date, today)}',
    onTap: open,
  );
}
