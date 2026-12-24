import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/core/storage/local_store.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/device/device_registry.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/household/invite_link.dart';
import 'package:homemade/features/household/pending_invite.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/news/news.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/settings/preferences_store.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/features/startup/startup_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'startup_gate.g.dart';

/// The one place that decides the first step missing at startup
/// (`docs/spec/accesso.md`, section 1): session (A2), privacy notice (A3),
/// household (A7, or A10 with a pending invite), A9 right after "Crea",
/// location (A11), the news of an update, then the hub; and whether the
/// unlock (A1) covers the app, above the steps (section 2).
///
/// It follows the session of [AuthRepository]; with a session it reads the
/// account from Supabase and saves it on the device for that account, so an
/// offline start uses the last state saved. The router reads only the step
/// of [value]; the app covers itself with A1 while [StartupState.locked].
///
/// The lock comes at a cold start with a saved session and when the app
/// returns to the hub after [lockAfter] hidden (I9); never with the sign-in
/// itself, during a request to unlock, or on a device without a secure
/// screen lock. The clock is monotonic, never the time of the system.
class StartupGate extends ChangeNotifier
    implements ValueListenable<StartupState> {
  new({
    required this._auth,
    required this._accounts,
    required this._store,
    required this._devices,
    required this._lock,
    this._preferences,
    this._eraseFinances,
    this._latestNews = 0,
    DateTime Function()? now,
    Duration Function()? clock,
  }) : _now = now ?? DateTime.now,
       _clock = clock ?? _stopwatch() {
    _inviteRead = _readPendingInvite();
    _locationRead = _readLocationChoice();
    _newsStoreRead = _readNewsSeen(updated: _auth.hasSession.value);
    unawaited(_readLockAfter());
    _auth.hasSession.addListener(_onSessionChanged);
    _starting = true;
    _onSessionChanged();
    _starting = false;
  }

  /// The choices of "Blocco automatico" (I9): time hidden after which the
  /// app locks again on its return.
  static const List<Duration> lockChoices = [
    Duration.zero,
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  /// "Blocco automatico" before any choice: 15 minutes.
  static const defaultLockAfter = Duration(minutes: 15);

  /// Key of the choice of "Blocco automatico" in the [LocalStore], in
  /// seconds: a value of the device, not of the account, so "Esci" keeps it.
  static const lockAfterKey = 'security.lockAfter';

  /// Longest wait for the state of the account: then the start goes on with
  /// the state saved on the device.
  static const readTimeout = Duration(seconds: 8);

  /// Key of the saved state of the account [userId] in the [LocalStore].
  static String storeKey(String userId) => 'startup.account.$userId';

  /// Key of the choice of "Modalità demo" (A2) in the [LocalStore]: a value
  /// of the device, kept until the profile of a new account uses it.
  static const demoChoiceKey = 'auth.demo';

  /// Key of the pending invite in the [LocalStore]: a value of the device,
  /// not of the account, so "Esci" keeps it.
  static const pendingInviteKey = 'household.invite';

  /// Key of the choice of the location (A11) in the [LocalStore]: a value of
  /// the device, not of the account, so "Esci" keeps it.
  static const locationChoiceKey = 'location.choice';

  /// Key of the switch "Cielo e meteo" of I3 on this device: `off` when it
  /// was turned off, nothing otherwise.
  static const skyKey = 'sky.enabled';

  /// Key of the number of the last news seen in the [LocalStore]: a value
  /// of the device, not of the account, so "Esci" keeps it.
  static const newsSeenKey = 'news.seen';

  final AuthRepository _auth;
  final AccountRepository _accounts;
  final LocalStore _store;
  final DeviceRegistry _devices;
  final DeviceLock _lock;

  /// The preferences of the account, read with its state.
  final PreferencesStore? _preferences;

  /// Erases the cache of the finances of an account, by its id: "Esci" and
  /// the deletion of the account. It never throws.
  final Future<void> Function(String userId)? _eraseFinances;

  /// Number of the newest news of this version of the app; 0 without any.
  final int _latestNews;

  final DateTime Function() _now;

  /// Monotonic time, for the time hidden.
  final Duration Function() _clock;

  /// The first missing step, without the lock.
  StartupState _step = const StartupState.checking();

  /// Whether A1 covers the app.
  bool _locked = false;

  StartupState _state = const StartupState.checking();

  /// True while the constructor reads the session restored at startup.
  bool _starting = false;

  final _unlocking = ValueNotifier<bool>(false);

  /// Time hidden after which the app locks again on its return, as chosen
  /// in I9 on this device.
  Duration get lockAfter => _lockAfter;
  Duration _lockAfter = defaultLockAfter;

  /// Whether [lockAfter] was chosen in this run: a late read of the saved
  /// choice does not undo it.
  bool _lockAfterChanged = false;

  /// Whether the app is hidden: between [handleHide] and [handleResume].
  bool _hidden = false;

  /// When the app was hidden, by the clock; null while it shows, and when it
  /// was hidden during a request to unlock, which hides it itself.
  Duration? _hiddenSince;

  /// Whether the request ended while the app was hidden, without the user
  /// closing it: the system stopped it when the app left the screen, so it
  /// starts again on the return.
  bool _askOnReturn = false;

  /// Account of the open session, null without one.
  String? _userId;

  /// Last state of the account, read or saved.
  AccountStatus? _status;

  /// Whether the profile A3 creates is of a demo account: the choice of A2,
  /// read for an account without a profile.
  bool _demoChosen = false;

  /// True while "Esci" runs: the session ends because the user asked.
  bool _signingOut = false;

  /// The invite opened from its link on this device, until it is used or
  /// forgotten.
  PendingInvite? _pendingInvite;

  /// The read of the pending invite saved on the device, started with the
  /// gate: the household step waits for it.
  late final Future<void> _inviteRead;

  /// Whether the pending invite changed in this run: the saved one, read
  /// late, does not replace it.
  bool _inviteChanged = false;

  /// Whether A9 is the next step, after "Crea" of A8. Only in memory: A9
  /// can be skipped, and a cold start never shows it.
  bool _inviting = false;

  /// The choice of A11 on this device; null while the location step is
  /// missing.
  LocationChoice? _locationChoice;

  /// The choice of A11, or of "Posizione" in I3, on this device.
  LocationChoice? get locationChoice => _locationChoice;

  /// Whether the switch "Cielo e meteo" of I3 was turned off on this device.
  bool _skyOff = false;

  /// Whether the switch changed before the read of the device ended.
  bool _skyChanged = false;

  /// Whether the hub shows the sky of the real hour and the weather
  /// (`docs/spec/stile.md`, section 9.4): on with a position or a city,
  /// unless the switch of I3 was turned off; off after "Salta" or "Nessuna".
  bool get skyOn {
    final kind = _locationChoice?.kind;
    return !_skyOff &&
        (kind == LocationChoiceKind.device || kind == LocationChoiceKind.city);
  }

  /// The read of the choice saved on the device, started with the gate: the
  /// first step waits for it.
  late final Future<void> _locationRead;

  /// Whether the choice changed in this run: the saved one, read late, does
  /// not replace it.
  bool _locationChanged = false;

  /// Number of the last news seen on this device; the news above it are the
  /// step after the location.
  int get newsSeen => _newsSeen;
  late int _newsSeen = _latestNews;

  /// The read of the last news seen, started with the gate: the first step
  /// waits for it.
  late final Future<void> _newsStoreRead;

  final _notice = ValueNotifier<StartupNotice?>(null);

  /// Grows at every session change and every read: an older read that
  /// completes late is ignored.
  int _generation = 0;

  @override
  StartupState get value => _state;

  /// Whether the request of the system is open: "Sblocca" waits for it.
  ValueListenable<bool> get unlocking => _unlocking;

  /// Whether the signed-in account is a demo account, as its profile says.
  bool get isDemo => _status?.isDemo ?? false;

  /// Display name of the profile of the signed-in account, for the greeting
  /// of A7; null when it is not known.
  String? get displayName => _status?.displayName;

  /// The invite opened from its link on this device, which A10 shows; null
  /// without one.
  PendingInvite? get pendingInvite => _pendingInvite;

  /// What the hub has to tell the user once, such as an invite opened by an
  /// account already in a household; null when there is nothing.
  ValueListenable<StartupNotice?> get notice => _notice;

  /// The hub told [notice]: it goes.
  void clearNotice() => _notice.value = null;

  /// The choice of "Modalità demo" saved on this device (A2).
  Future<bool> demoChosen() async {
    try {
      return await _store.read(demoChoiceKey) != null;
    } on Object catch (error) {
      _log('read demo choice', error);
      return false;
    }
  }

  /// Saves the choice of "Modalità demo" (A2), or forgets it.
  Future<void> chooseDemo({required bool demo}) async {
    try {
      if (demo) {
        await _store.write(demoChoiceKey, 'true');
      } else {
        await _store.remove(demoChoiceKey);
      }
    } on Object catch (error) {
      _log('save demo choice', error);
    }
  }

  /// Reads the state of the account again, after it was unavailable.
  void retry() {
    final userId = _userId;
    if (userId == null) return;
    unawaited(_load(userId, ++_generation));
  }

  /// Saves the first access (A3) of the signed-in user, then moves to the
  /// next step. With [displayName] it creates or updates the profile too,
  /// as a demo account if A2 chose so, and the choice goes; without it, it
  /// saves only the version of the notice read.
  ///
  /// It throws when the save fails: A3 tells the user and stays.
  Future<void> saveFirstAccess({
    String? displayName,
    String? avatarUrl,
    ProfilePhotoSource avatarSource = ProfilePhotoSource.google,
    String? avatarPath,
  }) async {
    final userId = _userId;
    final status = _status;
    if (userId == null || status == null) return;
    final demo = displayName != null && _demoChosen;
    await _accounts.saveFirstAccess(
      userId: userId,
      displayName: displayName,
      avatarUrl: avatarUrl,
      avatarSource: avatarSource,
      avatarPath: avatarPath,
      noticeVersion: privacyNoticeVersion,
      readAt: _now(),
      isDemo: demo,
    );
    if (userId != _userId) return;
    if (displayName != null) {
      _demoChosen = false;
      await chooseDemo(demo: false);
    }
    final saved = status.copyWith(
      hasProfile: status.hasProfile || displayName != null,
      noticeVersion: privacyNoticeVersion,
      isDemo: status.isDemo || demo,
      displayName: displayName,
    );
    _status = saved;
    await _save(userId, saved);
    _set(_stepFor(saved));
  }

  /// "Crea" of A8 made the household: the state says that the account is a
  /// member, is saved on the device, and the next step is A9, kept only in
  /// memory until [inviteDone]. It never throws.
  Future<void> householdCreated() async {
    if (_userId == null || _status == null) return;
    _inviting = true;
    await householdJoined();
  }

  /// The signed-in account is now a member of a household (A10, "Entra"; A8
  /// after `already_member`): the pending invite goes, the state says so, is
  /// saved on the device and the gate moves on to the next step, or to the
  /// screen asked for.
  ///
  /// With [reread], after `already_member` (a household made, or an invite
  /// used, on another device), the state is read again from Supabase. If
  /// the read fails the answer of the server stands: the account is a
  /// member. It never throws.
  Future<void> householdJoined({bool reread = false}) async {
    final userId = _userId;
    final status = _status;
    if (userId == null || status == null) return;
    await _dropPendingInvite();
    var joined = status.copyWith(hasMember: true);
    if (reread) {
      try {
        joined = await _accounts.readStatus(userId).timeout(readTimeout);
      } on Object catch (error) {
        _log('read', error);
      }
    }
    if (userId != _userId) return;
    _status = joined;
    await _save(userId, joined);
    _set(_stepFor(joined));
  }

  /// A9 is closed ("Più tardi", "Continua" or back): the startup moves on to
  /// the next step, or to the screen asked for.
  void inviteDone() {
    final status = _status;
    if (!_inviting || status == null) return;
    _inviting = false;
    _set(_stepFor(status));
  }

  /// An invite link reached the router (`docs/spec/navigazione.md`, section
  /// 2). Without a household it becomes the pending invite, which opens A10
  /// once the account is known; an account already in a household does not
  /// keep it, and the hub says so.
  ///
  /// The router calls it while it works out where to go: the state is
  /// already new when it returns, so that the router reads it, and its
  /// listeners hear of it a moment later.
  void receiveInvite(InviteLinkData link) {
    final status = _status;
    if (status != null && status.hasMember) {
      _notifyLater(StartupNotice.alreadyInHousehold);
      return;
    }
    _pendingInvite = PendingInvite.fromLink(link, _now());
    _inviteChanged = true;
    unawaited(_savePendingInvite());
    if (_userId == null || status == null) return;
    _set(_stepFor(status), later: true);
  }

  /// Back from A10 to A7: the pending invite goes, and the household step
  /// shows A7 again. It never throws.
  Future<void> forgetInvite() async {
    await _dropPendingInvite();
    final status = _status;
    if (status != null) _set(_stepFor(status));
  }

  /// A11 ended with [choice]: the location step is done, and the gate moves
  /// on to the hub, or to the screen asked for. The choice is saved on the
  /// device; if the save fails it holds in memory for this run, so the user
  /// goes on, and A11 comes back at the next start. It never throws.
  Future<void> chooseLocation(LocationChoice choice) async {
    _locationChoice = choice;
    _locationChanged = true;
    // A place chosen again turns the sky on.
    final skyChanged = _skyOff && choice.kind != LocationChoiceKind.skipped;
    if (skyChanged) {
      _skyOff = false;
      _skyChanged = true;
    }
    try {
      await _store.write(locationChoiceKey, jsonEncode(choice.toJson()));
      if (skyChanged) await _store.remove(skyKey);
    } on Object catch (error) {
      _log('save location', error);
    }
    final status = _status;
    if (status != null) _set(_stepFor(status));
    notifyListeners();
  }

  /// The news of the update were read ("Continua" or back): they do not come
  /// back, and the gate moves on to the hub, or to the screen asked for. If
  /// the save fails they show again at the next start. It never throws.
  Future<void> newsRead() async {
    _newsSeen = _latestNews;
    final status = _status;
    if (status != null) _set(_stepFor(status));
    await _saveNewsSeen();
  }

  /// Turns the switch "Cielo e meteo" of I3 on or off on this device. On
  /// needs a position or a city: without one it changes nothing. It never
  /// throws.
  Future<void> chooseSky({required bool on}) async {
    final kind = _locationChoice?.kind;
    if (on &&
        kind != LocationChoiceKind.device &&
        kind != LocationChoiceKind.city) {
      return;
    }
    _skyOff = !on;
    _skyChanged = true;
    notifyListeners();
    try {
      if (on) {
        await _store.remove(skyKey);
      } else {
        await _store.write(skyKey, 'off');
      }
    } on Object catch (error) {
      _log('save sky', error);
    }
  }

  /// "Blocco automatico" (I9) is now [after], one of [lockChoices]: it holds
  /// at once and is saved on the device; a failed save holds for this run.
  /// It never throws.
  Future<void> chooseLockAfter(Duration after) async {
    _lockAfter = after;
    _lockAfterChanged = true;
    notifyListeners();
    try {
      await _store.write(lockAfterKey, '${after.inSeconds}');
    } on Object catch (error) {
      _log('save lock', error);
    }
  }

  /// "Esci": deletes the row of the device (without waiting long for the
  /// network), forgets the device id, the state of the account and the
  /// cache of its finances on this installation, then closes the session.
  /// It never throws.
  Future<void> signOut() async {
    final userId = _userId;
    _signingOut = true;
    try {
      await _devices.forget();
      if (userId != null) {
        await _store.remove(storeKey(userId));
        await _eraseFinances?.call(userId);
      }
      await _auth.signOut();
    } finally {
      _signingOut = false;
    }
  }

  /// "Elimina account demo" (I2): deletes the account on the server, then
  /// leaves it as "Esci" does, and forgets every value of the device, so the
  /// first start runs again in full. The row of the device went with the
  /// account: only its local id goes here.
  ///
  /// It throws when the deletion fails: I2 tells the user and stays.
  Future<void> deleteDemoAccount() async {
    final userId = _userId;
    // Marked before the call: once the account is gone the client may close
    // the session by itself, and that is no lost session. A failure clears
    // the mark again, so a session lost later still says so.
    _signingOut = true;
    try {
      await _accounts.deleteDemoAccount();
      await _devices.forget(deleteRow: false);
      if (userId != null) await _eraseFinances?.call(userId);
      try {
        await _store.clear();
      } on Object catch (error) {
        _log('clear', error);
      }
      // Without it the next start would look like an update.
      await _saveNewsSeen();
      _demoChosen = false;
      _pendingInvite = null;
      _inviteChanged = true;
      _locationChoice = null;
      _locationChanged = true;
      _skyOff = false;
      _skyChanged = true;
      _lockAfter = defaultLockAfter;
      _lockAfterChanged = true;
      await _auth.signOut();
    } finally {
      _signingOut = false;
    }
  }

  /// Asks the system to unlock, when A1 covers the app and no request is
  /// open. A1 calls it with "Sblocca"; the gate itself when A1 appears and
  /// when the app returns with A1 on screen.
  ///
  /// Unlocked, or no screen lock any more: A1 goes. Closed by the user, or
  /// any other failure: A1 stays, without a message (the system shows its
  /// own), and no request starts by itself until the next return.
  Future<void> unlock() async {
    if (!_locked || _unlocking.value) return;
    _unlocking.value = true;
    try {
      final result = await _lock.unlock();
      if (!_locked) return;
      switch (result) {
        case UnlockResult.unlocked:
        case UnlockResult.noCredentials:
          _setLocked(false);
        case UnlockResult.cancelled:
          break;
        case UnlockResult.failed:
          if (_hidden) _askOnReturn = true;
      }
    } finally {
      _unlocking.value = false;
    }
  }

  /// The app is hidden (another app, the home screen, the screen off). The
  /// changes that a request to unlock causes, such as the screen of the PIN,
  /// do not count.
  void handleHide() {
    _hidden = true;
    if (_unlocking.value) return;
    _hiddenSince = _clock();
  }

  /// The app is back in the foreground. After [lockAfter] hidden on the hub
  /// (or on the news before it),
  /// on a device with a secure screen lock, A1 covers it; with A1 already
  /// on screen, the request of the system starts again.
  void handleResume() {
    final userId = _userId;
    if (userId != null) unawaited(_devices.sync(userId));
    final hiddenSince = _hiddenSince;
    final askAgain = _askOnReturn;
    _hidden = false;
    _hiddenSince = null;
    _askOnReturn = false;
    if (_unlocking.value) return;
    if (_locked) {
      if (hiddenSince != null || askAgain) unawaited(unlock());
      return;
    }
    if (hiddenSince == null || userId == null) return;
    if (_step.step != StartupStep.hub && _step.step != StartupStep.news) return;
    if (_clock() - hiddenSince < lockAfter) return;
    unawaited(_lockIfSecure(_generation));
  }

  @override
  void dispose() {
    _disposed = true;
    _auth.hasSession.removeListener(_onSessionChanged);
    _unlocking.dispose();
    _notice.dispose();
    super.dispose();
  }

  bool _disposed = false;

  void _onSessionChanged() {
    final generation = ++_generation;
    final user = _auth.hasSession.value ? _auth.currentUser : null;
    if (user == null) {
      final hadSession = _userId != null;
      _userId = null;
      _status = null;
      _locked = false;
      _inviting = false;
      _preferences?.forget();
      if (_signingOut) {
        _set(const StartupState.signIn(SignInArrival.signedOut));
      } else if (hadSession) {
        _set(const StartupState.signIn(SignInArrival.sessionLost));
      } else {
        _set(const StartupState.signIn());
        unawaited(_checkLostSession(generation));
      }
      return;
    }
    if (user.id == _userId) return;
    _userId = user.id;
    _status = null;
    _inviting = false;
    // A sign-in of this run never locks; a session restored at startup does
    // after the check of the screen lock, in [_load].
    _locked = false;
    unawaited(_devices.sync(user.id));
    unawaited(_load(user.id, generation, restored: _starting));
  }

  /// Covers the app with A1 if the device has a secure screen lock and the
  /// session of [generation] is still open, then asks to unlock.
  Future<void> _lockIfSecure(int generation) async {
    if (!await _lock.isSecure()) return;
    if (generation != _generation || _userId == null || _locked) return;
    _setLocked(true);
    unawaited(unlock());
  }

  /// At a start without a session: a device id still saved means that the
  /// last session ended without "Esci", which deletes it.
  Future<void> _checkLostSession(int generation) async {
    final identity = await _devices.identity();
    if (identity == null || generation != _generation) return;
    _set(const StartupState.signIn(SignInArrival.sessionLost));
  }

  /// Reads the state of the account, and its preferences alongside. For the
  /// session [restored] at startup
  /// the check of the screen lock runs alongside: A1 covers the app as soon
  /// as the device says it has one, and the first step shows only once the
  /// check is done, so that no other screen shows before A1.
  Future<void> _load(
    String userId,
    int generation, {
    bool restored = false,
  }) async {
    _set(const StartupState.checking());
    final lockCheck = restored
        ? _lockIfSecure(generation)
        : Future<void>.value();
    final preferences = _preferences?.load(userId);
    AccountStatus? status;
    var failure = RemoteFailure.connection;
    try {
      status = await _accounts.readStatus(userId).timeout(readTimeout);
    } on Object catch (error) {
      failure = RemoteFailure.of(error);
      _log('read', error);
    }
    if (status != null) {
      await _save(userId, status);
    } else {
      status = await _saved(userId);
    }
    final demo = await _demoFor(status);
    await _inviteRead;
    await _locationRead;
    await _newsStoreRead;
    await lockCheck;
    await preferences;
    if (generation != _generation) return;
    if (status == null) {
      _set(StartupState.unavailable(failure));
      return;
    }
    _status = status;
    _demoChosen = demo;
    _set(_stepFor(status));
  }

  /// Whether the choice of A2 applies to the account in [status]: only to a
  /// new one. With a profile already there the choice goes, without effect.
  Future<bool> _demoFor(AccountStatus? status) async {
    if (status == null) return false;
    if (status.hasProfile) {
      await chooseDemo(demo: false);
      return false;
    }
    return await demoChosen();
  }

  /// The first step missing for an account in [status].
  ///
  /// A pending invite older than [PendingInvite.lifetime] goes; one that
  /// meets an account already in a household goes too, and the hub says
  /// so.
  StartupState _stepFor(AccountStatus status) {
    final invite = _pendingInvite;
    if (invite != null && invite.expiredAt(_now())) {
      unawaited(_dropPendingInvite());
    }
    if (!status.noticeRead) {
      return StartupState.welcome(
        noticeOnly: status.hasProfile,
        demo: !status.hasProfile && _demoChosen,
      );
    }
    if (!_householdDone(status)) {
      return StartupState.household(joining: _pendingInvite != null);
    }
    if (_pendingInvite != null) {
      unawaited(_dropPendingInvite());
      _notifyLater(StartupNotice.alreadyInHousehold);
    }
    if (_inviting) return const StartupState.invite();
    if (!_locationDone) return const StartupState.location();
    if (_newsSeen < _latestNews) return const StartupState.news();
    return const StartupState.hub();
  }

  /// Household (A7, or A10 with a pending invite): done once the account is
  /// an active member of a household.
  bool _householdDone(AccountStatus status) => status.hasMember;

  /// Location (A11), asked once per device: done once a choice is there
  /// (permission granted, a city, or "Salta").
  bool get _locationDone => _locationChoice != null;

  /// The choice of A11 saved on the device, read once with the gate. A read
  /// that fails leaves the step missing: A11 shows again, with no harm. One
  /// that changed in the meantime stays.
  Future<void> _readLockAfter() async {
    Duration? saved;
    try {
      final seconds = int.tryParse(await _store.read(lockAfterKey) ?? '');
      for (final choice in lockChoices) {
        if (choice.inSeconds == seconds) saved = choice;
      }
    } on Object catch (error) {
      _log('read lock', error);
    }
    if (saved == null || _lockAfterChanged || _disposed) return;
    _lockAfter = saved;
    notifyListeners();
  }

  Future<void> _readLocationChoice() async {
    LocationChoice? saved;
    try {
      final json = await _store.read(locationChoiceKey);
      saved = json == null ? null : LocationChoice.fromJson(jsonDecode(json));
    } on Object catch (error) {
      _log('read location', error);
    }
    if (!_locationChanged) _locationChoice = saved;
    try {
      final off = await _store.read(skyKey) == 'off';
      if (!_locationChanged && !_skyChanged && off) {
        _skyOff = true;
      }
    } on Object catch (error) {
      _log('read sky', error);
    }
  }

  Future<AccountStatus?> _saved(String userId) async {
    try {
      final saved = await _store.read(storeKey(userId));
      return saved == null ? null : AccountStatus.fromJson(jsonDecode(saved));
    } on Object catch (error) {
      _log('read saved', error);
      return null;
    }
  }

  Future<void> _save(String userId, AccountStatus status) async {
    try {
      await _store.write(storeKey(userId), jsonEncode(status.toJson()));
    } on Object catch (error) {
      _log('save', error);
    }
  }

  /// The pending invite saved on the device, read once with the gate. One
  /// that changed in the meantime stays.
  Future<void> _readPendingInvite() async {
    PendingInvite? saved;
    try {
      final json = await _store.read(pendingInviteKey);
      saved = json == null ? null : PendingInvite.fromJson(jsonDecode(json));
    } on Object catch (error) {
      _log('read invite', error);
    }
    if (!_inviteChanged) _pendingInvite = saved;
  }

  /// The number of the last news seen on this device, read once with the
  /// gate. Never saved, the app is [updated] from a version without news if
  /// it starts with a session: every news shows. Otherwise it is a new
  /// installation, which has nothing to be told. A read that fails shows
  /// nothing.
  Future<void> _readNewsSeen({required bool updated}) async {
    if (_latestNews == 0) return;
    try {
      final saved = await _store.read(newsSeenKey);
      if (saved == null && updated) {
        _newsSeen = 0;
        return;
      }
      final seen = saved == null ? null : int.tryParse(saved);
      if (seen != null) {
        _newsSeen = seen;
        return;
      }
    } on Object catch (error) {
      _log('read news', error);
      return;
    }
    await _saveNewsSeen();
  }

  Future<void> _saveNewsSeen() async {
    if (_latestNews == 0) return;
    try {
      await _store.write(newsSeenKey, '$_newsSeen');
    } on Object catch (error) {
      _log('save news', error);
    }
  }

  Future<void> _savePendingInvite() async {
    final invite = _pendingInvite;
    if (invite == null) return;
    try {
      await _store.write(pendingInviteKey, jsonEncode(invite.toJson()));
    } on Object catch (error) {
      _log('save invite', error);
    }
  }

  /// Forgets the pending invite, on the device too.
  Future<void> _dropPendingInvite() async {
    _pendingInvite = null;
    _inviteChanged = true;
    try {
      await _store.remove(pendingInviteKey);
    } on Object catch (error) {
      _log('forget invite', error);
    }
  }

  /// Tells [notice] to the hub, after the current work of the router.
  void _notifyLater(StartupNotice notice) => scheduleMicrotask(() {
    if (!_disposed) _notice.value = notice;
  });

  /// Sets [step]; with [later], the listeners hear of it after the current
  /// work, as when the router itself asks.
  void _set(StartupState step, {bool later = false}) {
    _step = step;
    _publish(later: later);
  }

  void _setLocked(bool locked) {
    _locked = locked;
    _publish();
  }

  void _publish({bool later = false}) {
    final state = _step.withLock(locked: _locked);
    if (state == _state) return;
    _state = state;
    if (later) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  /// A monotonic clock: the time since the gate was born.
  static Duration Function() _stopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  static void _log(String step, Object error) => developer.log(
    'startup $step failed: ${remoteErrorCode(error)}',
    name: 'startup',
  );
}

/// The startup gate of the app. It follows the app as it hides and comes
/// back to the foreground: the lock and the device registry need it.
@Riverpod(keepAlive: true)
StartupGate startupGate(Ref ref) {
  final news = ref.watch(newsProvider);
  final gate = StartupGate(
    auth: ref.watch(authRepositoryProvider),
    accounts: ref.watch(accountRepositoryProvider),
    store: ref.watch(localStoreProvider),
    devices: ref.watch(deviceRegistryProvider),
    lock: ref.watch(deviceLockProvider),
    preferences: ref.watch(preferencesStoreProvider),
    eraseFinances: (userId) =>
        ref.read(financeControllerProvider.notifier).erase(userId),
    latestNews: news.isEmpty ? 0 : news.first.number,
    clock: ref.watch(monotonicClockProvider),
  );
  final lifecycle = AppLifecycleListener(
    onHide: gate.handleHide,
    onResume: gate.handleResume,
  );
  ref.onDispose(() {
    lifecycle.dispose();
    gate.dispose();
  });
  return gate;
}

/// Monotonic time since the app started, for the time spent hidden: never
/// the time of the system, which the user can change. Tests override it.
@Riverpod(keepAlive: true)
Duration Function() monotonicClock(Ref ref) {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}
