import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/account_parts.dart';
import 'package:homemade/features/finance/cache/finance_cache.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/household/household_dates.dart';

// What Quote predefinite (I5) reads from the cache of the finances: the
// versions of the default shares as percentages of the active members
// (`docs/spec/impostazioni.md`, I5). The weights stay on the server: here
// they only become the percentages shown, in tenths of a percent, and
// back.

/// A whole: 100% in tenths of a percent.
const fullTenths = 1000;

/// The active members, the own one first, then in the order they joined.
List<CachedMember> shareMembers(FinanceSnapshot snapshot) {
  final members = [
    for (final member in snapshot.members.values)
      if (member.active) member,
  ];
  int rank(CachedMember member) => member.id == snapshot.memberId ? 0 : 1;
  return members..sort((a, b) {
    final own = rank(a).compareTo(rank(b));
    if (own != 0) return own;
    final joined = a.joinedAt.compareTo(b.joinedAt);
    return joined != 0 ? joined : a.id.compareTo(b.id);
  });
}

/// [weight] as written by Postgres (`numeric(12, 4)`), in ten-thousandths;
/// null when it is not a number.
BigInt? _scaled(String weight) {
  final match = RegExp(r'^(\d+)(?:\.(\d{0,4})\d*)?$').firstMatch(weight);
  if (match == null) return null;
  final decimals = (match.group(2) ?? '').padRight(4, '0');
  return BigInt.parse('${match.group(1)}$decimals');
}

/// Whether [weights] give the same weight to every one of [members], and
/// none to anybody else.
bool equalWeights(Map<String, String> weights, List<String> members) {
  if (members.isEmpty) return false;
  final values = {for (final id in members) _scaled(weights[id] ?? '0')};
  return values.length == 1 &&
      values.single != null &&
      values.single! > BigInt.zero;
}

/// The percentage of each of [members], in tenths, when they share equally:
/// "33,3%" each for three.
int equalTenths(int members) =>
    members == 0 ? 0 : (fullTenths / members).round();

/// The percentages of [members] from [weights], in tenths, summing to 100%
/// with the largest remainders; a member without a weight has 0. With
/// equal weights each has [equalTenths], as the board shows them.
Map<String, int> percentTenths(
  Map<String, String> weights,
  List<String> members,
) {
  if (equalWeights(weights, members)) {
    return {for (final id in members) id: equalTenths(members.length)};
  }
  final scaled = {
    for (final id in members) id: _scaled(weights[id] ?? '0') ?? BigInt.zero,
  };
  final total = scaled.values.fold(BigInt.zero, (a, b) => a + b);
  if (total == BigInt.zero) return {for (final id in members) id: 0};
  final whole = BigInt.from(fullTenths);
  final tenths = <String, int>{};
  final remainders = <String, BigInt>{};
  for (final id in members) {
    final exact = scaled[id]! * whole;
    tenths[id] = (exact ~/ total).toInt();
    remainders[id] = exact.remainder(total);
  }
  var missing = fullTenths - tenths.values.fold(0, (a, b) => a + b);
  final order = [...members]
    ..sort((a, b) => remainders[b]!.compareTo(remainders[a]!));
  for (final id in order) {
    if (missing <= 0) break;
    tenths[id] = tenths[id]! + 1;
    missing--;
  }
  return tenths;
}

/// "33,3": tenths of a percent with one decimal, as the fields show them.
String formatTenths(int tenths) => '${tenths ~/ 10},${(tenths % 10).abs()}';

/// "50%", "33,3%": without the decimal when it is zero, as the history and
/// I1 show them.
String compactPercent(int tenths) =>
    tenths % 10 == 0 ? '${tenths ~/ 10}%' : '${formatTenths(tenths)}%';

/// What is written in a field of a share, in tenths: "60", "33,3", "33.3";
/// null when it is not a percentage from 0 to 100 with one decimal at most.
int? parseTenths(String text) {
  final match = RegExp(r'^\s*(\d{1,3})(?:[.,](\d)?)?\s*$').firstMatch(text);
  if (match == null) return null;
  final tenths =
      int.parse(match.group(1)!) * 10 + int.parse(match.group(2) ?? '0');
  return tenths > fullTenths ? null : tenths;
}

/// The weights `set_default_shares` receives for [tenths]: the percentages
/// themselves ("60.5"), without the members at 0, who have no share.
Map<String, String> weightsOf(Map<String, int> tenths) => {
  for (final MapEntry(:key, :value) in tenths.entries)
    if (value > 0) key: '${value ~/ 10}.${value % 10}',
};

/// The weights of "Uguali": 1 for each of [members].
Map<String, String> equalWeightsOf(List<String> members) => {
  for (final id in members) id: '1',
};

/// The latest version of the default shares, or null without one.
ShareSet? latestShareSet(FinanceSnapshot snapshot) {
  ShareSet? latest;
  for (final set in snapshot.shareSets) {
    if (latest == null || set.validFrom.compareTo(latest.validFrom) > 0) {
      latest = set;
    }
  }
  return latest;
}

/// The subtitle of "Quote predefinite" in I1: "50% · 50%", the latest
/// version for the active members, the own one first; null without one.
String? sharesSubtitle(FinanceSnapshot snapshot) {
  final latest = latestShareSet(snapshot);
  if (latest == null) return null;
  final members = [for (final member in shareMembers(snapshot)) member.id];
  final tenths = percentTenths(latest.weights, members);
  return [for (final id in members) compactPercent(tenths[id]!)].join(' · ');
}

/// The days "Valide dal" may take: from [first] to [last], or only
/// [first] when [fixed].
@immutable
class ValidFromRange {
  const new({required this.first, required this.last, required this.fixed});

  final DateTime first;
  final DateTime last;

  /// Whether the date is fixed: the household has not started, so the
  /// shares are valid from its start date.
  final bool fixed;

  /// Whether the household has not started yet: the help says so.
  bool notStarted(DateTime householdStart, DateTime today) =>
      householdStart.isAfter(today);
}

/// "Valide dal" (P11b-7): back from [today] to the start of the latest
/// version, never before the start of the household, never in the future;
/// fixed on that first day when it is after [today].
ValidFromRange validFromRange(FinanceSnapshot snapshot, DateTime today) {
  final day = dateOnly(today);
  var first = dateOnly(DateTime.parse(snapshot.householdStartDate));
  final latest = latestShareSet(snapshot);
  if (latest != null) {
    final from = dateOnly(DateTime.parse(latest.validFrom));
    if (from.isAfter(first)) first = from;
  }
  if (first.isAfter(day)) {
    return ValidFromRange(first: first, last: first, fixed: true);
  }
  return ValidFromRange(first: first, last: day, fixed: false);
}

/// A version of the default shares in the history of I5.
typedef ShareHistoryEntry = ({
  DateTime validFrom,
  List<({String memberId, int tenths})> shares,
});

/// The versions of the default shares, the latest first, each with the
/// percentages of its members (who left too): the active ones first, in
/// the order of [shareMembers], then the others.
List<ShareHistoryEntry> shareHistory(FinanceSnapshot snapshot) {
  final order = [for (final member in shareMembers(snapshot)) member.id];
  int rank(String id) {
    final index = order.indexOf(id);
    return index < 0 ? order.length : index;
  }

  final sets = [...snapshot.shareSets]
    ..sort((a, b) => b.validFrom.compareTo(a.validFrom));
  return [
    for (final set in sets)
      () {
        final members = set.weights.keys.toList()
          ..sort((a, b) {
            final byRank = rank(a).compareTo(rank(b));
            return byRank != 0 ? byRank : a.compareTo(b);
          });
        final tenths = percentTenths(set.weights, members);
        return (
          validFrom: dateOnly(DateTime.parse(set.validFrom)),
          shares: [
            for (final id in members) (memberId: id, tenths: tenths[id]!),
          ],
        );
      }(),
  ];
}

/// "1° gen", with the year when it is not the one of [today]: "1° gen 2032".
String shortDay(DateTime date, DateTime today) =>
    date.year == today.year ? dayMonth(date) : dayMonthYear(date);
