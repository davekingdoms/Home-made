import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:homemade/core/push/push_messaging.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/core/system/system_settings.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/device/device_repository.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/summary/summary_repository.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:homemade/features/hub/hub_repository.dart';
import 'package:homemade/features/hub/sky/hub_weather.dart';
import 'package:homemade/features/hub/sky/sun.dart';
import 'package:homemade/features/location/city_list.dart';
import 'package:homemade/features/location/location_access.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/notifications/app_release.dart';
import 'package:homemade/features/pets/pet.dart';
import 'package:homemade/features/pets/pets_repository.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/profile_photo/profile_photo_repository.dart';
import 'package:homemade/features/settings/account_settings_repository.dart';
import 'package:homemade/features/settings/household_settings_repository.dart';
import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:homemade/features/settings/preferences_repository.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/casa_colors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// An account that has done every step.
const readyAccount = AccountStatus(
  hasProfile: true,
  noticeVersion: privacyNoticeVersion,
  hasMember: true,
);

/// An account at its first access: no profile, no notice read.
const newAccount = AccountStatus(
  hasProfile: false,
  noticeVersion: null,
  hasMember: false,
);

/// An account past first access, without a household: A7 is next.
const noHouseholdAccount = AccountStatus(
  hasProfile: true,
  noticeVersion: privacyNoticeVersion,
  hasMember: false,
  displayName: 'Anna Maria',
);

/// A demo account that has done every step.
const demoAccount = AccountStatus(
  hasProfile: true,
  noticeVersion: privacyNoticeVersion,
  hasMember: true,
  isDemo: true,
);

/// An account with its profile and an older notice.
const oldNoticeAccount = AccountStatus(
  hasProfile: true,
  noticeVersion: 'p0',
  hasMember: true,
);

/// A request that never got an answer.
const offline = SocketException('no network');

/// An answer of Supabase with an error.
const serverError = PostgrestException(message: 'refused', code: '42501');

/// A choice of A11 saved on a device: "Salta", on an invented day.
final skippedLocation = LocationChoice.skipped(
  savedAt: DateTime.utc(2031, 3, 1, 9),
);

/// A choice of A11 saved on a device: a city of [testCities], on an
/// invented day. With it "Cielo e meteo" is on.
final testCityChoice = LocationChoice.city(
  const ChosenCity(
    id: 1001,
    name: 'Cittaprova',
    detail: 'Regione di prova · Italia',
    latitude: 45.46,
    longitude: 9.19,
  ),
  savedAt: DateTime.utc(2031, 3, 1, 9),
);

/// [LocalStore] in memory. Like [readyAccount] for the account, by default
/// it is a device past A11, with `location` saved, or else
/// [skippedLocation] (the sky of the hub is the clear night);
/// `locationChosen` false gives a device that never went through A11.
class MemoryLocalStore implements LocalStore {
  new({bool locationChosen = true, LocationChoice? location}) {
    if (locationChosen) {
      values[StartupGate.locationChoiceKey] = jsonEncode(
        (location ?? skippedLocation).toJson(),
      );
    }
  }

  final values = <String, String>{};

  /// When set, [read] of the choice of A11 throws it.
  Exception? locationReadError;

  /// When set, [write] of the choice of A11 throws it.
  Exception? locationWriteError;

  /// The choice of A11 saved, if any.
  LocationChoice? get locationChoice {
    final saved = values[StartupGate.locationChoiceKey];
    return saved == null ? null : LocationChoice.fromJson(jsonDecode(saved));
  }

  @override
  Future<String?> read(String key) async {
    if (key == StartupGate.locationChoiceKey) {
      if (locationReadError case final error?) throw error;
    }
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (key == StartupGate.locationChoiceKey) {
      if (locationWriteError case final error?) throw error;
    }
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<void> clear() async => values.clear();
}

/// A save of the first access, as [FakeAccountRepository] received it.
typedef FirstAccessSave = ({
  String userId,
  String? displayName,
  String? avatarUrl,
  ProfilePhotoSource avatarSource,
  String? avatarPath,
  String noticeVersion,
  bool isDemo,
});

/// [AccountRepository] in memory.
class FakeAccountRepository implements AccountRepository {
  new({this.status = readyAccount});

  /// What [readStatus] returns.
  AccountStatus status;

  /// When set, [readStatus] throws it.
  Exception? readError;

  /// When set, [readStatus] waits for it.
  Completer<void>? readGate;

  /// When set, [saveFirstAccess] throws it.
  Exception? saveError;

  /// When set, [saveFirstAccess] waits for it.
  Completer<void>? saveGate;

  /// When set, [deleteDemoAccount] throws it.
  Exception? deleteError;

  /// When set, [deleteDemoAccount] waits for it.
  Completer<void>? deleteGate;

  int reads = 0;
  int deletions = 0;
  final saves = <FirstAccessSave>[];

  @override
  Future<AccountStatus> readStatus(String userId) async {
    reads++;
    await readGate?.future;
    final error = readError;
    if (error != null) throw error;
    return status;
  }

  @override
  Future<void> saveFirstAccess({
    required String userId,
    required String noticeVersion,
    required DateTime readAt,
    String? displayName,
    String? avatarUrl,
    ProfilePhotoSource avatarSource = ProfilePhotoSource.google,
    String? avatarPath,
    bool isDemo = false,
  }) async {
    await saveGate?.future;
    final error = saveError;
    if (error != null) throw error;
    saves.add((
      userId: userId,
      displayName: displayName,
      avatarUrl: avatarUrl,
      avatarSource: avatarSource,
      avatarPath: avatarPath,
      noticeVersion: noticeVersion,
      isDemo: isDemo,
    ));
  }

  @override
  Future<void> deleteDemoAccount() async {
    await deleteGate?.future;
    final error = deleteError;
    if (error != null) throw error;
    deletions++;
  }
}

/// A call to `create_household`, as [FakeHouseholdRepository] received it.
typedef HouseholdCreation = ({
  String id,
  String name,
  DateTime startDate,
  int? cashOpeningCents,
});

/// A call to `invite_preview` or `redeem_invite`, as
/// [FakeHouseholdRepository] received it.
typedef InviteCall = ({
  String? code,
  String? token,
  int? cashOpeningCents,
  DateTime? startDate,
});

/// An invented token of a link: 43 characters of base64url.
const inventedToken = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdE';

/// Another one, for a second invite.
final String otherInventedToken = 'Z' * 43;

/// "Casa di prova" of Anna and Bruno, started on 1 March 2031.
final testPreview = InvitePreview(
  householdName: 'Casa di prova',
  inviterName: 'Anna Rossi',
  memberNames: const ['Anna Rossi', 'Bruno'],
  householdStartDate: DateTime(2031, 3),
);

/// [HouseholdRepository] in memory. Each call is recorded, also the ones
/// that fail.
class FakeHouseholdRepository implements HouseholdRepository {
  /// When set, [createHousehold] throws it.
  Exception? error;

  /// When set, [createHousehold] waits for it.
  Completer<void>? gate;

  /// What [createHousehold] received, in order.
  final calls = <HouseholdCreation>[];

  /// Name of the household of the signed-in user, for A9.
  String householdName = 'Casa di prova';

  /// Open invites of the household, the latest first.
  List<OpenInvite> openInvites = const [];

  /// When set, [readInviteContext] throws it.
  Exception? contextError;

  int contextReads = 0;

  /// What [createInvite] returns, in order; then invented ones.
  final createdInvites = <({String token, String code})>[
    (token: inventedToken, code: 'K7QMX2PA'),
    (token: otherInventedToken, code: 'P4RW9HTC'),
  ];

  /// Expiry of the invites [createInvite] makes, invented: 7 days after an
  /// invented today.
  DateTime createdExpiresAt = DateTime(2031, 3, 22, 10, 30);

  /// When set, [createInvite] throws it.
  Exception? inviteError;

  /// When set, [createInvite] waits for it.
  Completer<void>? inviteGate;

  /// Labels [createInvite] received, in order.
  final inviteLabels = <String?>[];

  /// What [previewInvite] returns; with [previewThrows] set it throws that.
  InvitePreviewResult previewResult = (preview: testPreview, error: null);
  Exception? previewThrows;

  /// When set, [previewInvite] waits for it.
  Completer<void>? previewGate;

  final previews = <InviteCall>[];

  /// What [redeemInvite] returns; with [redeemThrows] set it throws that.
  InviteError? redeemResult;
  Exception? redeemThrows;

  /// When set, [redeemInvite] waits for it.
  Completer<void>? redeemGate;

  final redeems = <InviteCall>[];

  /// Ids [revokeInvite] received, in order.
  final revoked = <String>[];

  /// When set, [revokeInvite] throws it.
  Exception? revokeError;

  /// When set, [revokeInvite] waits for it.
  Completer<void>? revokeGate;

  @override
  Future<void> createHousehold({
    required String id,
    required String name,
    required DateTime startDate,
    int? cashOpeningCents,
  }) async {
    calls.add((
      id: id,
      name: name,
      startDate: startDate,
      cashOpeningCents: cashOpeningCents,
    ));
    await gate?.future;
    final error = this.error;
    if (error != null) throw error;
  }

  @override
  Future<InviteContext> readInviteContext() async {
    contextReads++;
    final error = contextError;
    if (error != null) throw error;
    return (householdName: householdName, openInvites: openInvites);
  }

  /// Revokes [id]: it leaves [openInvites], as the next read shows.
  @override
  Future<void> revokeInvite(String id) async {
    revoked.add(id);
    await revokeGate?.future;
    final error = revokeError;
    if (error != null) throw error;
    openInvites = [
      for (final invite in openInvites)
        if (invite.id != id) invite,
    ];
  }

  @override
  Future<CreatedInvite> createInvite({String? label}) async {
    inviteLabels.add(label);
    await inviteGate?.future;
    final error = inviteError;
    if (error != null) throw error;
    final index = inviteLabels.length - 1;
    final made = index < createdInvites.length
        ? createdInvites[index]
        : (token: inventedToken, code: 'ABCD2345');
    final number = (index + 1).toString().padLeft(2, '0');
    final id = '00000000-0000-4000-8000-0000000000$number';
    // Open on the server from now on, as the next read shows.
    openInvites = [
      OpenInvite(
        id: id,
        label: label,
        expiresAt: createdExpiresAt,
        createdAt: createdExpiresAt.subtract(const Duration(days: 7)),
      ),
      ...openInvites,
    ];
    return CreatedInvite(
      id: id,
      token: made.token,
      code: made.code,
      label: label,
    );
  }

  @override
  Future<InvitePreviewResult> previewInvite({
    String? code,
    String? token,
  }) async {
    previews.add((
      code: code,
      token: token,
      cashOpeningCents: null,
      startDate: null,
    ));
    await previewGate?.future;
    final error = previewThrows;
    if (error != null) throw error;
    return previewResult;
  }

  @override
  Future<InviteError?> redeemInvite({
    String? code,
    String? token,
    int? cashOpeningCents,
    DateTime? startDate,
  }) async {
    redeems.add((
      code: code,
      token: token,
      cashOpeningCents: cashOpeningCents,
      startDate: startDate,
    ));
    await redeemGate?.future;
    final error = redeemThrows;
    if (error != null) throw error;
    return redeemResult;
  }
}

/// The hub of a household of two on an invented day: Anna owes something.
final hubToday = DateTime(2031, 12, 6);

/// Numbers of the hub, invented. By default Anna and Bruno, some months
/// after the start, with a bank.
HubData hubData({
  DateTime? today,
  DateTime? startDate,
  int activeMembers = 2,
  String? avatarUrl,
  int unclassified = 8,
  List<int> spendingByMonth = const [
    112600,
    143700,
    95100,
    170900,
    128100,
    155330,
  ],
  bool hasBank = true,
  bool cashSet = true,
  int accountsTotalCents = 564215,
  int netBalanceCents = -4730,
  List<BankProblem> bankProblems = const [],
}) => HubData(
  today: today ?? hubToday,
  householdName: 'Casa Esempio',
  householdStartDate: startDate ?? DateTime(2031, 3),
  memberStartDate: startDate ?? DateTime(2031, 3),
  activeMembers: activeMembers,
  displayName: 'Anna',
  avatarUrl: avatarUrl,
  unclassified: unclassified,
  spendingByMonth: spendingByMonth,
  hasBank: hasBank,
  cashSet: cashSet,
  accountsTotalCents: activeMembers < 2 ? accountsTotalCents : null,
  netBalanceCents: activeMembers < 2 ? null : netBalanceCents,
  bankProblems: bankProblems,
);

/// Invented problems with invented banks.
const syncFailed = BankProblem(
  kind: BankProblemKind.syncFailed,
  bankName: 'Banca Esempio',
);
const consentExpired = BankProblem(
  kind: BankProblemKind.consentExpired,
  bankName: 'Banca Esempio',
);
const consentExpiring = BankProblem(
  kind: BankProblemKind.consentExpiring,
  bankName: 'Banca Prova',
  daysLeft: 5,
);

/// [HubRepository] in memory.
class FakeHubRepository implements HubRepository {
  new([HubData? data]) : data = data ?? hubData();

  /// What [readHub] returns.
  HubData data;

  /// When set, [readHub] throws it.
  Exception? error;

  /// When set, [readHub] waits for it.
  Completer<void>? gate;

  /// The times asked, in order.
  final reads = <DateTime>[];

  @override
  Future<HubData> readHub(DateTime now) async {
    reads.add(now);
    await gate?.future;
    final error = this.error;
    if (error != null) throw error;
    return data;
  }
}

/// Invented members of the Summary: Anna is the own one.
const memberAnna = SummaryMember(id: 'member-anna', active: true, name: 'Anna');
const memberBruno = SummaryMember(
  id: 'member-bruno',
  active: true,
  name: 'Bruno',
  paypalMe: 'BrunoProva',
);
const memberCarla = SummaryMember(
  id: 'member-carla',
  active: true,
  name: 'Carla',
);

/// Invented numbers of the Summary: with Anna and Bruno, Anna owes Bruno
/// 47,30 €.
SummaryData summaryData({
  DateTime? today,
  DateTime? startDate,
  List<SummaryMember> members = const [memberAnna, memberBruno],
  Map<String, int>? balances,
  List<SummarySettlement> settlements = const [],
  Map<String, int>? initialBalances = const {},
  int sharedCents = 124050,
  int personalCents = 31280,
  int? incomeCents = 184000,
  SummaryAccounts accounts = const SummaryAccounts(
    totalCents: 564215,
    hasAccounts: true,
    hasBank: true,
    notUpdated: 0,
    cashAccountId: 'account-cash',
    cashOpeningSet: true,
  ),
  int unclassified = 8,
  List<BankProblem> bankProblems = const [],
}) => SummaryData(
  today: today ?? hubToday,
  memberId: memberAnna.id,
  householdStartDate: startDate ?? DateTime(2031, 3),
  memberStartDate: startDate ?? DateTime(2031, 3),
  members: members,
  balances: balances ?? {memberAnna.id: -4730, memberBruno.id: 4730},
  settlements: settlements,
  initialBalances: initialBalances,
  sharedCents: sharedCents,
  personalCents: personalCents,
  incomeCents: incomeCents,
  accounts: accounts,
  unclassified: unclassified,
  bankProblems: bankProblems,
);

/// [SummaryRepository] in memory.
class FakeSummaryRepository implements SummaryRepository {
  new([SummaryData? data]) : data = data ?? summaryData();

  /// What [readSummary] returns.
  SummaryData data;

  /// When set, [readSummary] throws it.
  Exception? error;

  /// The times asked, in order.
  final reads = <DateTime>[];

  @override
  Future<SummaryData> readSummary(DateTime now) async {
    reads.add(now);
    final error = this.error;
    if (error != null) throw error;
    return data;
  }

  /// When set, the next write answers it instead of saving.
  OpResult? refusal;

  /// When set, every write throws it.
  Exception? writeError;

  /// The settlements as saved, by id: the ones of [data] until a write.
  late final Map<String, SummarySettlement> settlements = {
    for (final settlement in data.settlements) settlement.id: settlement,
  };

  /// The calls of the writes, in order, as maps.
  final marks = <Map<String, Object?>>[];
  final updates = <Map<String, Object?>>[];
  final cancels = <Map<String, Object?>>[];
  final initialWrites = <Map<String, int>>[];

  /// The opening balances as saved, by member.
  final initial = <String, InitialBalance>{};

  Future<OpResult?> _refused() async {
    final error = writeError;
    if (error != null) throw error;
    final refusal = this.refusal;
    this.refusal = null;
    return refusal;
  }

  @override
  Future<SummarySettlement?> readSettlement(String id) async {
    final error = this.error;
    if (error != null) throw error;
    return settlements[id];
  }

  @override
  Future<OpResult> markSettlement({
    required String id,
    required String payerId,
    required String payeeId,
    required int cents,
    required DateTime settledOn,
    String? expenseLineId,
  }) async {
    marks.add({
      'id': id,
      'payer': payerId,
      'payee': payeeId,
      'cents': cents,
      'settled_on': settledOn,
      'expense_line_id': expenseLineId,
    });
    if (await _refused() case final refusal?) return refusal;
    settlements[id] = SummarySettlement(
      id: id,
      payerId: payerId,
      payeeId: payeeId,
      cents: cents,
      settledOn: settledOn,
      linked: false,
      expenseLineId: expenseLineId,
    );
    return const OpResult(status: 'ok', version: 1);
  }

  @override
  Future<OpResult> updateSettlement({
    required String id,
    required int version,
    required int cents,
    required DateTime settledOn,
    String? expenseLineId,
  }) async {
    updates.add({
      'id': id,
      'version': version,
      'cents': cents,
      'settled_on': settledOn,
      'expense_line_id': expenseLineId,
    });
    if (await _refused() case final refusal?) return refusal;
    final saved = settlements[id];
    if (saved == null || saved.version != version) {
      return const OpResult(status: 'conflict');
    }
    if (saved.linked &&
        (cents != saved.cents || settledOn != saved.settledOn)) {
      return const OpResult(status: 'error', error: 'settlement_linked');
    }
    settlements[id] = SummarySettlement(
      id: id,
      payerId: saved.payerId,
      payeeId: saved.payeeId,
      cents: cents,
      settledOn: settledOn,
      linked: saved.linked,
      version: version + 1,
      expenseLineId: expenseLineId,
    );
    return OpResult(status: 'ok', version: version + 1);
  }

  @override
  Future<OpResult> cancelSettlement({
    required String id,
    required int version,
  }) async {
    cancels.add({'id': id, 'version': version});
    if (await _refused() case final refusal?) return refusal;
    final saved = settlements[id];
    if (saved == null) return const OpResult(status: 'unchanged');
    if (saved.version != version) return const OpResult(status: 'conflict');
    settlements.remove(id);
    return OpResult(status: 'ok', version: version + 1);
  }

  @override
  Future<Map<String, InitialBalance>> readInitialBalances() async {
    final error = this.error;
    if (error != null) throw error;
    return {...initial};
  }

  @override
  Future<OpResult> setInitialBalances(Map<String, int> balances) async {
    initialWrites.add({...balances});
    if (await _refused() case final refusal?) return refusal;
    if (balances.values.fold(0, (sum, cents) => sum + cents) != 0) {
      return const OpResult(
        status: 'error',
        error: 'initial_balance_not_zero_sum',
      );
    }
    for (final member in data.activeMembers) {
      if (member.startDate != null &&
          member.startDate != data.householdStartDate) {
        continue;
      }
      initial[member.id] = (
        cents: balances[member.id] ?? 0,
        version: (initial[member.id]?.version ?? 0) + 1,
      );
    }
    return const OpResult(status: 'ok');
  }
}

/// An error of `create_household` with the key [key], as PostgREST sends
/// it.
PostgrestException householdError(String key) =>
    PostgrestException(message: key, code: 'P0001');

/// [DeviceRepository] in memory: the rows of `devices`, by id.
class FakeDeviceRepository implements DeviceRepository {
  /// User of each row, by device id.
  final rows = <String, String>{};

  /// Devices whose `last_seen_at` moved, in order.
  final touches = <String>[];

  /// Push address of each device, by id; null once removed.
  final addresses = <String, String?>{};

  int inserts = 0;

  /// When set, every call throws it.
  Exception? error;

  /// When set, [insert] waits for it.
  Completer<void>? insertGate;

  @override
  Future<void> insert({
    required String id,
    required String userId,
    required String platform,
  }) async {
    inserts++;
    await insertGate?.future;
    final error = this.error;
    if (error != null) throw error;
    rows[id] = userId;
  }

  @override
  Future<void> touch(String id, DateTime at) async {
    final error = this.error;
    if (error != null) throw error;
    touches.add(id);
  }

  @override
  Future<void> setAddress(String id, String? address) async {
    final error = this.error;
    if (error != null) throw error;
    addresses[id] = address;
  }

  @override
  Future<void> delete(String id) async {
    final error = this.error;
    if (error != null) throw error;
    rows.remove(id);
  }
}

/// [PushMessaging] in memory. Not [configured] it is a build without the
/// Firebase configuration.
class FakePushMessaging implements PushMessaging {
  new({
    this.configured = true,
    this.isAllowed = true,
    this.allowsWhenAsked = true,
    this.link,
  });

  /// What [start] answers.
  final bool configured;

  bool isAllowed;

  /// Whether Android can still ask; otherwise [askPermission] is blocked.
  bool canAsk = true;

  /// Whether [unregister] reaches Firebase.
  bool online = true;

  /// The answer of the user to [askPermission].
  bool allowsWhenAsked;

  /// What [initialLink] answers.
  final String? link;

  /// How many times the permission was asked, and the registration
  /// ended.
  int asked = 0;
  int unregistered = 0;

  String address = 'address-1';

  final registered = StreamController<String>.broadcast();
  final opened = StreamController<String>.broadcast();
  final arrived = StreamController<void>.broadcast();

  @override
  Future<bool> start() async => configured;

  @override
  Future<PushPermission> permission() async => isAllowed
      ? PushPermission.allowed
      : canAsk
      ? PushPermission.denied
      : PushPermission.blocked;

  @override
  Future<PushPermission> askPermission() {
    asked++;
    if (canAsk && allowsWhenAsked) isAllowed = true;
    return permission();
  }

  @override
  Future<void> register() async => registered.add(address);

  @override
  Stream<String> get addresses => registered.stream;

  @override
  Future<bool> unregister() async {
    if (online) unregistered++;
    return online;
  }

  @override
  Future<String?> initialLink() async => link;

  @override
  Stream<String> get openedLinks => opened.stream;

  @override
  Stream<void> get received => arrived.stream;
}

/// [AppReleaseRepository] in memory.
class FakeAppReleaseRepository implements AppReleaseRepository {
  new([this.latest]);

  AppRelease? latest;

  /// When set, every read throws it.
  Exception? error;

  @override
  Future<AppRelease?> readLatest() async {
    final error = this.error;
    if (error != null) throw error;
    return latest;
  }
}

/// [DeviceLock] in memory. A request stays open until [answer], unless
/// [unlocks] says that it ends at once.
class FakeDeviceLock implements DeviceLock {
  new({this.secure = false, this.unlocks = false, this.checkFails = false});

  /// Whether the device has a secure screen lock.
  bool secure;

  /// Whether each request ends at once, unlocked.
  final bool unlocks;

  /// Whether the check fails, which counts as no screen lock.
  bool checkFails;

  /// When set, [isSecure] waits for it.
  Completer<void>? checkGate;

  /// Calls to [isSecure] and to [unlock].
  int checks = 0;
  int requests = 0;

  Completer<UnlockResult>? _open;

  /// Whether a request of the system is open.
  bool get requestOpen => _open != null;

  @override
  Future<bool> isSecure() async {
    checks++;
    await checkGate?.future;
    return secure && !checkFails;
  }

  @override
  Future<UnlockResult> unlock() {
    requests++;
    if (unlocks) return Future.syncValue(UnlockResult.unlocked);
    final open = Completer<UnlockResult>();
    _open = open;
    return open.future;
  }

  /// Ends the open request with [result].
  void answer(UnlockResult result) {
    final open = _open;
    if (open == null) throw StateError('no request is open');
    _open = null;
    open.complete(result);
  }
}

/// [SystemSettings] that counts what it opened.
class FakeSystemSettings implements SystemSettings {
  new({this.version = '1.0.0', this.build = 1, this.recentsSupported = true});

  int opened = 0;

  /// How many times the settings of the notifications opened.
  int notificationsOpened = 0;

  /// What [appVersion] answers.
  String? version;

  /// What [appBuild] answers.
  int? build;

  /// What [canHideRecents] answers.
  bool recentsSupported;

  /// The choices sent with [setHideRecents], in order.
  final hideRecents = <bool>[];

  @override
  Future<void> openSecuritySettings() async => opened++;

  /// The channels added with [setNotificationChannel], by id.
  final channels = <String, String>{};

  /// How many times [setNotificationChannel] took one away.
  int channelsRemoved = 0;

  @override
  Future<void> openNotificationSettings() async => notificationsOpened++;

  @override
  Future<void> setNotificationChannel(
    String id,
    String name, {
    required bool on,
  }) async {
    if (on) {
      channels[id] = name;
    } else {
      channelsRemoved++;
      channels.remove(id);
    }
  }

  @override
  Future<int?> appBuild() async => build;

  @override
  Future<String?> appVersion() async => version;

  @override
  Future<bool> canHideRecents() async => recentsSupported;

  @override
  Future<void> setHideRecents({required bool hide}) async =>
      hideRecents.add(hide);
}

/// [PreferencesRepository] in memory: one account and one device.
class FakePreferencesRepository implements PreferencesRepository {
  new({this.account = const {}, this.device = const {}});

  Map<String, Object?> account;
  Map<String, Object?> device;
  int version = 1;

  /// When set, every call throws it.
  Exception? error;

  /// When set, [readAccount] waits for it.
  Completer<void>? readGate;

  /// Writes that find another version, before one that does not.
  int conflicts = 0;

  int reads = 0;

  /// What [writeAccount] wrote, in order.
  final writes = <Map<String, Object?>>[];

  @override
  Future<AccountPreferences?> readAccount(String userId) async {
    reads++;
    final read = (values: account, version: version);
    await readGate?.future;
    if (error case final error?) throw error;
    return read;
  }

  @override
  Future<Map<String, Object?>> readDevice(String deviceId) async {
    if (error case final error?) throw error;
    return device;
  }

  @override
  Future<bool> writeAccount(
    String userId,
    Map<String, Object?> values, {
    required int version,
  }) async {
    if (error case final error?) throw error;
    if (conflicts > 0) {
      conflicts--;
      this.version++;
    }
    if (version != this.version) return false;
    this.version++;
    account = values;
    writes.add(values);
    return true;
  }
}

/// A monotonic clock the tests move by hand.
class FakeClock {
  Duration now = Duration.zero;

  Duration call() => now;

  void advance(Duration duration) => now += duration;
}

/// Invented cities, in order of population: never the real list.
const testCities = [
  City(
    id: 1001,
    name: 'Cittaprova',
    region: 'Regione di prova',
    country: 'Italia',
    latitude: 45.46,
    longitude: 9.19,
  ),
  City(
    id: 1002,
    name: 'Cittaprova Marina',
    region: 'Regione di prova',
    country: 'Italia',
    latitude: 44.1,
    longitude: 12.4,
  ),
  City(
    id: 1003,
    name: 'Cittaprova Alta in Val di Prova',
    region: 'Altra regione di prova',
    country: 'Italia',
    latitude: 46.5,
    longitude: 11.35,
  ),
];

/// [CitySource] with [cities]; it can fail, or wait.
class FakeCitySource implements CitySource {
  new({this.cities = testCities});

  final List<City> cities;

  /// When set, [load] throws it.
  Exception? error;

  /// When set, [load] waits for it.
  Completer<void>? gate;

  /// How many times the list was asked for.
  int loads = 0;

  @override
  Future<CityList> load() async {
    loads++;
    await gate?.future;
    if (error case final error?) throw error;
    return CityList(cities);
  }
}

/// [LocationAccess] that answers [result] after [gate], if set.
class FakeLocationAccess implements LocationAccess {
  new({this.result = LocationAccessResult.granted});

  LocationAccessResult result;

  /// When set, [request] waits for it.
  Completer<void>? gate;

  /// How many times the permission was asked for.
  int requests = 0;

  @override
  Future<LocationAccessResult> request({
    void Function(String code)? onError,
  }) async {
    requests++;
    await gate?.future;
    if (result == LocationAccessResult.failed) onError?.call('test_error');
    return result;
  }

  /// How many times the settings of Android were opened.
  int settingsOpened = 0;

  @override
  Future<void> openSettings() async => settingsOpened++;
}

/// [PaypalRepository] in memory: the PayPal.Me name and the emails.
class FakePaypalRepository implements PaypalRepository {
  new({this.paypalMe, List<PaypalEmail>? emails}) : emails = emails ?? [];

  String? paypalMe;
  final List<PaypalEmail> emails;

  /// Emails of other accounts: adding one is refused.
  final taken = <String>{};

  /// When set, every call throws it.
  Exception? error;

  /// The names saved, in order.
  final savedNames = <String?>[];

  void _check() {
    final error = this.error;
    if (error != null) throw error;
  }

  @override
  Future<PaypalProfile> read() async {
    _check();
    return (paypalMe: paypalMe, emails: [...emails]);
  }

  @override
  Future<void> setPaypalMe(String? name) async {
    _check();
    savedNames.add(name);
    paypalMe = name;
  }

  @override
  Future<PaypalEmailRefusal?> addEmail(String email) async {
    _check();
    if (taken.contains(email)) return PaypalEmailRefusal.taken;
    emails.add(
      PaypalEmail(
        id: 'email-${emails.length + 1}',
        email: email,
        linked: false,
      ),
    );
    return null;
  }

  @override
  Future<void> removeEmail(String id) async {
    _check();
    emails.removeWhere((email) => email.id == id && !email.linked);
  }
}

/// [AccountSettingsRepository] in memory.
class FakeAccountSettingsRepository implements AccountSettingsRepository {
  new({this.notice});

  NoticeRead? notice;

  /// When set, every call throws it.
  Exception? error;

  /// The names saved, in order.
  final savedNames = <String>[];

  @override
  Future<NoticeRead?> readNotice() async {
    if (error case final error?) throw error;
    return notice;
  }

  @override
  Future<void> setDisplayName(String name) async {
    if (error case final error?) throw error;
    savedNames.add(name);
  }
}

/// [ProfilePhotoRepository] in memory.
class FakeProfilePhotoRepository implements ProfilePhotoRepository {
  /// When set, every write throws it.
  Exception? error;

  final uploads = <Uint8List>[];
  final choices = <ProfilePhotoChoice>[];

  /// The files, by path.
  final files = <String, Uint8List>{};

  @override
  Future<String> upload(Uint8List jpeg) async {
    if (error case final error?) throw error;
    uploads.add(jpeg);
    return 'user-anna/${uploads.length}.jpg';
  }

  @override
  Future<void> save(ProfilePhotoChoice choice) async {
    if (error case final error?) throw error;
    choices.add(choice);
  }

  @override
  Future<Uint8List> download(String path) async =>
      files[path] ?? (throw Exception('not found'));
}

/// Invented members of "Casa Esempio": Anna, the own one, and Bruno.
List<HouseholdMember> exampleMembers({int count = 2}) => [
  HouseholdMember(
    id: 'member-anna',
    name: 'Anna',
    startDate: DateTime(2031, 3),
    joinedAt: DateTime(2031, 2, 20),
    own: true,
  ),
  HouseholdMember(
    id: 'member-bruno',
    name: 'Bruno',
    startDate: DateTime(2031, 3),
    joinedAt: DateTime(2031, 2, 21),
    own: false,
  ),
  HouseholdMember(
    id: 'member-carla',
    name: 'Carla',
    startDate: DateTime(2031, 3, 10),
    joinedAt: DateTime(2031, 3, 10),
    own: false,
  ),
].take(count).toList();

/// [HouseholdSettingsRepository] in memory: "Casa Esempio" from 1 March
/// 2031 with [members]; the open invites are those of [invites], when
/// given, so that A9 and I4 agree.
class FakeHouseholdSettingsRepository implements HouseholdSettingsRepository {
  new({
    List<HouseholdMember>? members,
    this.invites,
    this.name = 'Casa Esempio',
  }) : members = members ?? exampleMembers();

  String name;
  List<HouseholdMember> members;
  final FakeHouseholdRepository? invites;

  /// The open invites without [invites].
  List<OpenInvite> openInvites = const [];

  /// When set, [read] throws it.
  Exception? readError;

  /// When set, [rename] and [setDefaultShares] throw it.
  Exception? error;

  int reads = 0;

  /// The names saved, in order.
  final renames = <String>[];

  /// The versions saved, in order.
  final savedShares = <({DateTime validFrom, Map<String, String> weights})>[];

  @override
  Future<HouseholdSettings> read() async {
    reads++;
    if (readError case final error?) throw error;
    return HouseholdSettings(
      householdId: 'household-test',
      name: name,
      startDate: DateTime(2031, 3),
      members: [...members]..sort(compareMembers),
      openInvites: invites?.openInvites ?? openInvites,
    );
  }

  @override
  Future<void> rename(String householdId, String name) async {
    if (error case final error?) throw error;
    renames.add(name);
    this.name = name;
  }

  @override
  Future<void> setDefaultShares({
    required DateTime validFrom,
    required Map<String, String> weights,
  }) async {
    if (error case final error?) throw error;
    savedShares.add((validFrom: validFrom, weights: weights));
  }
}

/// The weather of the sky of the hub: [weather] everywhere, or an error
/// when [fails]. Records the places asked.
class FakeWeatherRepository implements WeatherRepository {
  new({this.weather = CasaWeather.clear, this.fails = false});

  CasaWeather weather;
  bool fails;
  final List<SkyPlace> asked = [];

  @override
  Future<CasaWeather> read(SkyPlace place) async {
    asked.add(place);
    if (fails) throw StateError('no weather');
    return weather;
  }
}

/// In-memory [DevelopmentFeaturesRepository]: the choice of one household.
class FakeDevelopmentFeaturesRepository
    implements DevelopmentFeaturesRepository {
  new([Set<DevelopmentFeature> on = const {}]) : on = {...on};

  /// The features on for the household.
  Set<DevelopmentFeature> on;

  /// When set, every call throws it.
  Exception? error;

  /// When set, [set] waits for it.
  Completer<void>? setGate;

  int reads = 0;

  @override
  Future<Set<DevelopmentFeature>> read() async {
    reads++;
    if (error case final error?) throw error;
    return {...on};
  }

  @override
  Future<void> set(DevelopmentFeature feature, {required bool on}) async {
    await setGate?.future;
    if (error case final error?) throw error;
    if (on) {
      this.on.add(feature);
    } else {
      this.on.remove(feature);
    }
  }
}

/// [PetsRepository] in memory, with the rule of one dog per household of
/// the database: a second dog throws [SecondDogException].
class FakePetsRepository implements PetsRepository {
  new({List<Pet>? pets}) : pets = [...?pets];

  final List<Pet> pets;

  /// When set, [read] throws it.
  Exception? readError;

  /// When set, [add], [update] and [delete] throw it.
  Exception? error;

  int reads = 0;
  int _next = 1;

  @override
  Future<List<Pet>> read() async {
    reads++;
    if (readError case final error?) throw error;
    return [...pets];
  }

  void _checkDog(String? id, PetDraft draft) {
    if (draft.species == PetSpecies.dog &&
        pets.any((pet) => pet.species == PetSpecies.dog && pet.id != id)) {
      throw const SecondDogException();
    }
  }

  @override
  Future<void> add(PetDraft draft) async {
    if (error case final error?) throw error;
    _checkDog(null, draft);
    pets.add(Pet(id: 'pet-${_next++}', draft: draft));
  }

  @override
  Future<void> update(String id, PetDraft draft) async {
    if (error case final error?) throw error;
    _checkDog(id, draft);
    final index = pets.indexWhere((pet) => pet.id == id);
    pets[index] = Pet(id: id, draft: draft, details: pets[index].details);
  }

  @override
  Future<void> updateDetails(
    String id,
    PetDetails details, {
    required PetDetails before,
  }) async {
    if (error case final error?) throw error;
    final index = pets.indexWhere((pet) => pet.id == id);
    pets[index] = Pet(id: id, draft: pets[index].draft, details: details);
  }

  @override
  Future<void> delete(String id) async {
    if (error case final error?) throw error;
    pets.removeWhere((pet) => pet.id == id);
  }
}
