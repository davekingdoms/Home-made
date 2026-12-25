import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/settings/household_settings_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [HouseholdSettingsRepository] on the tables the members read
/// (`households`, `members` with their `profiles`, `invites` without the
/// hash of the token), on the name of the household, which the active
/// members may update, and on `set_default_shares`.
class SupabaseHouseholdSettingsRepository
    implements HouseholdSettingsRepository {
  const new(this._client, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SupabaseClient _client;

  /// Time of the device, for the invites still open.
  final DateTime Function() _now;

  @override
  Future<HouseholdSettings> read() async {
    final results = await Future.wait<Object?>([
      _client.rpc<Object?>('current_member_id').retry(enabled: false),
      _client
          .from('households')
          .select('id, name, start_date')
          .maybeSingle()
          .retry(enabled: false),
      _client
          .from('members')
          .select(
            'id, start_date, joined_at, '
            'profile:profiles!members_user_id_fkey'
            '(display_name, $profilePhotoColumns)',
          )
          .isFilter('left_at', null)
          .retry(enabled: false),
      _client
          .from('invites')
          .select('id, label, expires_at, created_at')
          .isFilter('used_at', null)
          .isFilter('revoked_at', null)
          .gt('expires_at', _now().toUtc().toIso8601String())
          .order('created_at', ascending: false)
          .retry(enabled: false),
    ]);
    final [ownId, household, members, invites] = results;
    final (id, name, startDate) = switch (household) {
      {
        'id': final String id,
        'name': final String name,
        'start_date': final String start,
      } =>
        (id, name, dateOnly(DateTime.parse(start))),
      _ => throw StateError('no household for the signed-in user'),
    };
    final list = [
      for (final row in members! as List<Object?>)
        if (row case {
          'id': final String id,
          'start_date': final String start,
          'joined_at': final String joined,
        })
          HouseholdMember(
            id: id,
            name: switch (row) {
              {'profile': {'display_name': final String name}} => name,
              _ => null,
            },
            avatarUrl: switch (row) {
              {'profile': final Map<Object?, Object?> profile} =>
                profilePhotoUrl(profile),
              _ => null,
            },
            startDate: dateOnly(DateTime.parse(start)),
            joinedAt: DateTime.parse(joined),
            own: id == ownId,
          ),
    ]..sort(compareMembers);
    return HouseholdSettings(
      householdId: id,
      name: name,
      startDate: startDate,
      members: list,
      openInvites: [
        for (final row in invites! as List<Object?>)
          if (row case {
            'id': final String id,
            'label': final String? label,
            'expires_at': final String expiresAt,
            'created_at': final String createdAt,
          })
            OpenInvite(
              id: id,
              label: label,
              expiresAt: DateTime.parse(expiresAt).toLocal(),
              createdAt: DateTime.parse(createdAt).toLocal(),
            ),
      ],
    );
  }

  @override
  Future<void> rename(String householdId, String name) => _client
      .from('households')
      .update({'name': name.trim()})
      .eq('id', householdId);

  @override
  Future<void> setDefaultShares({
    required DateTime validFrom,
    required Map<String, String> weights,
  }) => _client.rpc<Object?>(
    'set_default_shares',
    params: {
      'valid_from': isoDate(validFrom),
      'weights': [
        for (final MapEntry(:key, :value) in weights.entries)
          {'member_id': key, 'weight': value},
      ],
    },
  );
}
