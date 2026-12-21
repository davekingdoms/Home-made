import 'package:flutter/foundation.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'household_settings_repository.g.dart';

/// Places of a household: active members and open invites together
/// (`max_household_members()`).
const maxHouseholdMembers = 8;

/// Longest name of a household (`households_name_length`).
const maxHouseholdNameLength = 80;

/// An active member of the household, as Casa e membri (I4) shows it.
@immutable
class HouseholdMember {
  const new({
    required this.id,
    required this.name,
    required this.startDate,
    required this.joinedAt,
    required this.own,
    this.avatarUrl,
  });

  final String id;

  /// The display name; null when the profile cannot be read.
  final String? name;
  final String? avatarUrl;

  /// Start date of the member, a local date at midnight.
  final DateTime startDate;
  final DateTime joinedAt;

  /// Whether it is the member of the signed-in user.
  final bool own;
}

/// What Casa e membri (I4) shows: the household, its active members (the
/// own one first, then in the order they joined) and its open invites (the
/// latest first).
@immutable
class HouseholdSettings {
  const new({
    required this.householdId,
    required this.name,
    required this.startDate,
    required this.members,
    required this.openInvites,
  });

  final String householdId;
  final String name;

  /// Start date of the household, a local date at midnight.
  final DateTime startDate;
  final List<HouseholdMember> members;
  final List<OpenInvite> openInvites;

  /// Whether active members and open invites take every place.
  bool get full => members.length + openInvites.length >= maxHouseholdMembers;
}

/// What the settings of the household read and change: Casa e membri (I4)
/// and Quote predefinite (I5). The invites are revoked with
/// [HouseholdRepository.revokeInvite], as in A9.
abstract interface class HouseholdSettingsRepository {
  /// The household of the signed-in user with its members and open
  /// invites.
  ///
  /// It throws when Supabase cannot be reached or answers with an error.
  Future<HouseholdSettings> read();

  /// Renames the household [householdId] to [name]: 1 to 80 characters,
  /// without the spaces around it. Any active member may.
  Future<void> rename(String householdId, String name);

  /// Saves a version of the default shares valid from [validFrom], with
  /// [weights] by member id, each greater than zero (`set_default_shares`);
  /// a version on the same day is replaced.
  Future<void> setDefaultShares({
    required DateTime validFrom,
    required Map<String, String> weights,
  });
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
HouseholdSettingsRepository householdSettingsRepository(Ref ref) =>
    throw StateError(
      'householdSettingsRepositoryProvider must be overridden at startup',
    );

/// The last reading of [HouseholdSettingsRepository.read]: I4 reads it
/// again each time it opens, and shows the last one meanwhile, also when
/// the new reading fails.
@Riverpod(keepAlive: true)
Future<HouseholdSettings> householdSettings(Ref ref) =>
    ref.watch(householdSettingsRepositoryProvider).read();

/// The own member first, then in the order they joined.
int compareMembers(HouseholdMember a, HouseholdMember b) {
  if (a.own != b.own) return a.own ? -1 : 1;
  final joined = a.joinedAt.compareTo(b.joinedAt);
  return joined != 0 ? joined : a.id.compareTo(b.id);
}
