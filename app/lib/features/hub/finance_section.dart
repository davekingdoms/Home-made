import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/hub_feature_card.dart';
import 'package:homemade/design/hub_section_card.dart';
import 'package:homemade/design/hub_sections.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/hub/hub_controller.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/theme/app_colors.dart';
import 'package:material_symbols_icons/symbols.dart';

/// A value that is not known.
const unknownValue = '—';

/// How the screen reader says [unknownValue].
const unknownValueSpoken = 'nessun dato';

const _toClassify = 'da classificare';
const _financeName = 'Finanze';

/// The sections of the hub, in their fixed order (Finanze, Dispensa,
/// Documenti, Animali): only the ones that are built, today Finanze, and
/// [pets] with its feature in development on.
///
/// [open] opens the screen with that code; [today] names the month while
/// there are no numbers.
List<HubSection> availableHubSections(
  HubState state, {
  required DateTime today,
  required AppColors colors,
  required void Function(String code) open,
  HubSection? pets,
}) => [_finance(state, today: today, colors: colors, open: open), ?pets];

HubSection _finance(
  HubState state, {
  required DateTime today,
  required AppColors colors,
  required void Function(String code) open,
}) {
  final loading = state.freshness == HubFreshness.loading;
  final data = state.data;
  final cookie = _cookie(data, loading: loading, onTap: () => open('D1'));
  final pill = _pill(data, loading: loading, colors: colors, open: open);
  return HubSection(
    id: 'finance',
    icon: Symbols.account_balance_wallet_rounded,
    name: _financeName,
    feature: loading ? null : _feature(data, today),
    cookie: cookie,
    pill: pill,
    facts: [
      HubQuickFact(value: cookie.value ?? unknownValue, label: cookie.label),
      HubQuickFact(
        value: pill.value ?? unknownValue,
        label: pill.caption ?? pill.label,
      ),
    ],
    onTap: () => open('C1'),
  );
}

HubFeature _feature(HubData? data, DateTime today) {
  if (data == null) {
    final label = _spendingLabel(today);
    return HubFeature(
      label: label,
      value: unknownValue,
      semanticLabel: '$_financeName, $label: $unknownValueSpoken',
    );
  }
  final badge = data.hasBank ? null : 'Per iniziare';
  final spokenBadge = badge == null ? '' : ', $badge';
  if (data.beforeStart) {
    final date = formatItalianDayInYear(data.householdStartDate, data.today);
    return HubFeature(
      label: 'La casa parte il',
      value: date,
      badge: badge,
      semanticLabel: '$_financeName$spokenBadge, la casa parte il $date',
    );
  }
  final label = _spendingLabel(data.today);
  final value = Money(data.spendingByMonth.last).format();
  return HubFeature(
    label: label,
    value: value,
    badge: badge,
    bars: data.spendingByMonth,
    semanticLabel: '$_financeName$spokenBadge, $label: $value',
  );
}

String _spendingLabel(DateTime day) => 'Le tue spese di ${italianMonth(day)}';

HubCookie _cookie(
  HubData? data, {
  required bool loading,
  required void Function() onTap,
}) {
  if (loading) {
    return HubCookie(
      value: null,
      label: _toClassify,
      semanticLabel: 'Da classificare: caricamento',
      onTap: onTap,
    );
  }
  if (data == null || data.beforeStart) {
    return HubCookie(
      value: unknownValue,
      label: _toClassify,
      semanticLabel: data == null
          ? 'Da classificare: $unknownValueSpoken'
          : 'Da classificare: nessun dato prima della data di inizio',
      onTap: onTap,
    );
  }
  final count = data.unclassified;
  final noun = count == 1 ? 'transazione' : 'transazioni';
  return HubCookie(
    value: count > 99 ? '99+' : '$count',
    label: _toClassify,
    semanticLabel: '$count $noun $_toClassify',
    onTap: onTap,
  );
}

HubPill _pill(
  HubData? data, {
  required bool loading,
  required AppColors colors,
  required void Function(String code) open,
}) {
  if (loading) {
    // Which one it is depends on the members, not known yet.
    return const HubPill(
      label: '',
      value: null,
      semanticLabel: 'Il tuo saldo: caricamento',
    );
  }
  if (data == null) {
    return HubPill(
      label: 'Il tuo saldo',
      value: unknownValue,
      semanticLabel: 'Il tuo saldo: $unknownValueSpoken',
      onTap: () => open('C2'),
    );
  }
  final alone = data.alone;
  final label = alone ? 'I tuoi conti' : 'Il tuo saldo';
  void onTap() => open(alone ? 'H1' : 'C2');
  HubPill unknown(String caption) => HubPill(
    label: label,
    value: unknownValue,
    caption: caption,
    semanticLabel: '$label: $unknownValueSpoken, $caption',
    onTap: onTap,
  );

  if (data.beforeStart) {
    final date = formatItalianDayInYear(data.householdStartDate, data.today);
    return unknown('dal $date');
  }
  if (alone) {
    const caption = 'saldo';
    if (!data.hasBank && !data.cashSet) return unknown(caption);
    return HubPill(
      label: label,
      value: Money(data.accountsTotalCents!).format(),
      caption: caption,
      onTap: onTap,
    );
  }
  final net = Money(data.netBalanceCents!);
  final payments = data.paymentsToMake;
  return HubPill(
    label: label,
    value: net.format(sign: MoneySign.always),
    // With three members or more the plan can ask for more payments
    // (A410-7).
    caption: net.isZero
        ? 'In pari'
        : net.isNegative
        ? payments > 1
              ? 'Devi · $payments pagamenti'
              : 'Devi'
        : 'Ti devono',
    valueColor: net.isZero
        ? null
        : net.isNegative
        ? colors.debito
        : colors.credito,
    onTap: onTap,
  );
}

/// Text of the chip of the header; null when the numbers are up to date, or
/// on their way.
String? hubStatusText(HubState state) => switch (state.freshness) {
  HubFreshness.loading || HubFreshness.fresh => null,
  HubFreshness.notUpdated => 'Non aggiornato',
  HubFreshness.offline => 'Offline · dati delle ${_time(state.readAt!)}',
};

String _time(DateTime time) =>
    '${time.hour}:${time.minute.toString().padLeft(2, '0')}';

const _weekdays = ['Lun', 'Mar', 'Mer', 'Gio', 'Ven', 'Sab', 'Dom'];

/// [date] as the header of the hub writes it: "Sab 21 nov".
String formatHubDate(DateTime date) =>
    '${_weekdays[date.weekday - 1]} ${date.day} '
    '${italianMonth(date).substring(0, 3)}';
