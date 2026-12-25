import 'package:flutter/foundation.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'account_status.g.dart';

/// Version of the privacy notice the app asks to read (A3).
///
/// `p2` is the second provisional notice, for the trials among the members
/// of the household: it adds the own photo and the notifications. A new
/// version shows A3 again, with the checkbox only.
const privacyNoticeVersion = 'p2';

/// Path of the privacy notice on the Pages site.
const privacyNoticePath = '/privacy/';

/// What the server knows about the signed-in account, for the startup steps
/// (`docs/spec/accesso.md`, section 1). The device keeps the last one read
/// for each account, to start offline.
@immutable
class AccountStatus {
  const new({
    required this.hasProfile,
    required this.noticeVersion,
    required this.hasMember,
    this.isDemo = false,
    this.displayName,
  });

  /// Reads what [toJson] wrote; null when [json] is not a status.
  static AccountStatus? fromJson(Object? json) {
    if (json case {
      'hasProfile': final bool hasProfile,
      'noticeVersion': final String? noticeVersion,
      'hasMember': final bool hasMember,
    }) {
      return AccountStatus(
        hasProfile: hasProfile,
        noticeVersion: noticeVersion,
        hasMember: hasMember,
        // The states saved before the demo accounts have no flag.
        isDemo: switch (json) {
          {'isDemo': true} => true,
          _ => false,
        },
        // The states saved before the greeting of A7 have no name.
        displayName: switch (json) {
          {'displayName': final String name} => name,
          _ => null,
        },
      );
    }
    return null;
  }

  /// Whether the account has its profile (name and photo).
  final bool hasProfile;

  /// Version of the privacy notice read, or null.
  final String? noticeVersion;

  /// Whether the account is an active member of a household.
  final bool hasMember;

  /// Whether the profile is of a demo account, which can delete itself
  /// (`docs/spec/accesso.md`, section 12).
  final bool isDemo;

  /// Display name of the profile, for the greeting of A7; null without a
  /// profile, and in the states saved before it.
  final String? displayName;

  /// Whether the current version of the privacy notice is read.
  bool get noticeRead => noticeVersion == privacyNoticeVersion;

  AccountStatus copyWith({
    bool? hasProfile,
    String? noticeVersion,
    bool? hasMember,
    bool? isDemo,
    String? displayName,
  }) => AccountStatus(
    hasProfile: hasProfile ?? this.hasProfile,
    noticeVersion: noticeVersion ?? this.noticeVersion,
    hasMember: hasMember ?? this.hasMember,
    isDemo: isDemo ?? this.isDemo,
    displayName: displayName ?? this.displayName,
  );

  Map<String, Object?> toJson() => {
    'hasProfile': hasProfile,
    'noticeVersion': noticeVersion,
    'hasMember': hasMember,
    'isDemo': isDemo,
    'displayName': displayName,
  };

  @override
  bool operator ==(Object other) =>
      other is AccountStatus &&
      other.hasProfile == hasProfile &&
      other.noticeVersion == noticeVersion &&
      other.hasMember == hasMember &&
      other.isDemo == isDemo &&
      other.displayName == displayName;

  @override
  int get hashCode =>
      Object.hash(hasProfile, noticeVersion, hasMember, isDemo, displayName);
}

/// Reads and writes the account of the signed-in user on Supabase: its
/// profile, its settings and whether it is a member of a household.
abstract interface class AccountRepository {
  /// What the server knows about the account [userId].
  ///
  /// It throws when Supabase cannot be reached or answers with an error.
  Future<AccountStatus> readStatus(String userId);

  /// Saves the first access (A3) of [userId]: the profile, when
  /// [displayName] is given, then the version of the notice read at
  /// [readAt]. With [isDemo] the profile is created as a demo account. The
  /// profile shows [avatarSource]: with `upload` the file at [avatarPath],
  /// already uploaded.
  ///
  /// It throws when Supabase cannot be reached or answers with an error.
  Future<void> saveFirstAccess({
    required String userId,
    required String noticeVersion,
    required DateTime readAt,
    String? displayName,
    String? avatarUrl,
    ProfilePhotoSource avatarSource = ProfilePhotoSource.google,
    String? avatarPath,
    bool isDemo = false,
  });

  /// Deletes the demo account of the signed-in user, with its photos, the
  /// households
  /// left without members and all their data.
  ///
  /// It throws when Supabase cannot be reached or answers with an error.
  Future<void> deleteDemoAccount();
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
AccountRepository accountRepository(Ref ref) =>
    throw StateError('accountRepositoryProvider must be overridden at startup');
