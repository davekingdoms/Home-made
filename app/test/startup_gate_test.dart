import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/core/remote/remote_failure.dart';
import 'package:homemade/features/auth/auth_repository.dart';
import 'package:homemade/features/auth/device_lock.dart';
import 'package:homemade/features/device/device_registry.dart';
import 'package:homemade/features/household/invite_link.dart';
import 'package:homemade/features/household/pending_invite.dart';
import 'package:homemade/features/location/location_choice.dart';
import 'package:homemade/features/profile_photo/profile_photo.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/features/startup/startup_state.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fakes.dart';

/// A second invented account.
const bruno = SessionUser(id: 'user-bruno', name: 'Bruno');

/// The gate with fakes around it.
class _Harness {
  new({
    bool signedIn = true,
    AccountStatus account = readyAccount,
    bool secure = false,
    bool locationChosen = true,
    this.latestNews = 0,
  }) : auth = FakeAuthRepository(signedIn: signedIn),
       accounts = FakeAccountRepository(status: account),
       lock = FakeDeviceLock(secure: secure),
       store = MemoryLocalStore(locationChosen: locationChosen);

  /// Number of the newest news of the app.
  final int latestNews;

  final FakeAuthRepository auth;
  final FakeAccountRepository accounts;
  final FakeDeviceLock lock;
  final devices = FakeDeviceRepository();
  final MemoryLocalStore store;
  final clock = FakeClock();

  /// Time of the device, for the age of the pending invite.
  DateTime now = DateTime(2031, 3, 15, 10);

  late final registry = DeviceRegistry(remote: devices, store: store);

  StartupGate start() {
    final gate = StartupGate(
      auth: auth,
      accounts: accounts,
      store: store,
      devices: registry,
      lock: lock,
      latestNews: latestNews,
      clock: clock.call,
      now: () => now,
    );
    addTearDown(gate.dispose);
    return gate;
  }

  /// Saves an invite opened [age] ago as pending on the device.
  void saveInvite({Duration age = Duration.zero}) =>
      store.values[StartupGate.pendingInviteKey] = jsonEncode(
        PendingInvite.fromLink(_link, now.subtract(age)).toJson(),
      );

  /// The pending invite saved on the device, if any.
  PendingInvite? get savedInvite {
    final saved = store.values[StartupGate.pendingInviteKey];
    return saved == null ? null : PendingInvite.fromJson(jsonDecode(saved));
  }

  /// Saves [status] as the last state read for Anna.
  void saveState(AccountStatus status) =>
      store.values[StartupGate.storeKey(anna.id)] = jsonEncode(status.toJson());

  /// The state saved for Anna, if any.
  AccountStatus? get savedState {
    final saved = store.values[StartupGate.storeKey(anna.id)];
    return saved == null ? null : AccountStatus.fromJson(jsonDecode(saved));
  }
}

/// The link of an invented invite.
const _link = InviteLinkData(token: inventedToken, code: 'K7QMX2PA');

/// Lets the reads of the fakes complete.
Future<void> flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('the first missing step', () {
    test('without a session is sign-in', () async {
      final gate = _Harness(signedIn: false).start();
      await flush();

      expect(gate.value, const StartupState.signIn());
      expect(gate.value.sessionLost, isFalse);
    });

    test('with a session is unknown until the account is read', () async {
      final harness = _Harness()..accounts.readGate = Completer<void>();
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.checking());

      harness.accounts.readGate!.complete();
      await flush();
      expect(gate.value, const StartupState.hub());
    });

    test('without user_settings is the whole first access', () async {
      final gate = _Harness(account: newAccount).start();
      await flush();

      expect(gate.value, const StartupState.welcome(noticeOnly: false));
    });

    test('with another version of the notice is the checkbox only', () async {
      final gate = _Harness(account: oldNoticeAccount).start();
      await flush();

      expect(gate.value, const StartupState.welcome(noticeOnly: true));
    });

    test('with every step done is the hub, and the state is saved', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(harness.savedState, readyAccount);
    });

    test('without a household is A7', () async {
      final gate = _Harness(account: noHouseholdAccount).start();
      await flush();

      expect(gate.value, const StartupState.household());
    });

    test('with a household is the hub', () async {
      final gate = _Harness(
        account: noHouseholdAccount.copyWith(hasMember: true),
      ).start();
      await flush();

      expect(gate.value, const StartupState.hub());
    });
  });

  group('offline', () {
    test('uses the state saved on the device', () async {
      final harness = _Harness()
        ..accounts.readError = offline
        ..saveState(readyAccount);
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.hub());
    });

    test('also when the saved state asks for the notice', () async {
      final harness = _Harness()
        ..accounts.readError = offline
        ..saveState(oldNoticeAccount);
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.welcome(noticeOnly: true));
    });

    test('without a saved state is unavailable, until a retry', () async {
      final harness = _Harness()..accounts.readError = offline;
      final gate = harness.start();
      await flush();

      expect(
        gate.value,
        const StartupState.unavailable(RemoteFailure.connection),
      );

      harness.accounts.readError = null;
      gate.retry();
      await flush();
      expect(gate.value, const StartupState.hub());
      expect(harness.accounts.reads, 2);
    });

    test('tells an error of Supabase apart from a missing network', () async {
      final harness = _Harness()..accounts.readError = serverError;
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.unavailable(RemoteFailure.server));
    });

    test('with a saved state without a household is A7', () async {
      final harness = _Harness()
        ..accounts.readError = offline
        ..saveState(noHouseholdAccount);
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.household());
      expect(gate.displayName, 'Anna Maria');
    });

    test('ignores the state saved for another account', () async {
      final harness = _Harness()..accounts.readError = offline;
      harness.store.values[StartupGate.storeKey(bruno.id)] = jsonEncode(
        readyAccount.toJson(),
      );
      final gate = harness.start();
      await flush();

      expect(gate.value.step, StartupStep.unavailable);
    });
  });

  group('a change of session while the app is open', () {
    test('a sign-in reads the account and registers the device', () async {
      final harness = _Harness(signedIn: false);
      final gate = harness.start();
      await flush();
      expect(gate.value.step, StartupStep.signIn);

      harness.auth.openSession();
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(harness.devices.rows.values, [anna.id]);
    });

    test('a lost session leads to sign-in, saying so', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();

      harness.auth.loseSession();
      await flush();

      expect(gate.value, const StartupState.signIn(SignInArrival.sessionLost));
      expect(gate.value.sessionLost, isTrue);
    });

    test(
      '"Esci" leads to sign-in, without saying the session expired',
      () async {
        final harness = _Harness();
        final gate = harness.start();
        await flush();

        await gate.signOut();
        await flush();

        expect(gate.value, const StartupState.signIn(SignInArrival.signedOut));
        expect(gate.value.sessionLost, isFalse);
      },
    );

    test('another account reads its own state', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();
      harness.auth.loseSession();
      await flush();

      harness.accounts.status = newAccount;
      harness.auth.openSession(bruno);
      await flush();

      expect(gate.value, const StartupState.welcome(noticeOnly: false));
      expect(harness.store.values, contains(StartupGate.storeKey(bruno.id)));
    });

    test('a late read of a closed session is ignored', () async {
      final harness = _Harness()..accounts.readGate = Completer<void>();
      final gate = harness.start();
      await flush();

      harness.auth.loseSession();
      harness.accounts.readGate!.complete();
      await flush();

      expect(gate.value.step, StartupStep.signIn);
    });
  });

  group('a start without a session', () {
    test('after "Esci" says nothing', () async {
      final harness = _Harness();
      final first = harness.start();
      await flush();
      await first.signOut();

      // The app starts again.
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.signIn());
    });

    test('after a session lost while the app was closed says so', () async {
      final harness = _Harness(signedIn: false);
      // The device is still registered: the last session ended without
      // "Esci".
      await harness.registry.sync(anna.id);
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.signIn(SignInArrival.sessionLost));
    });
  });

  group('first access', () {
    test('saves the profile and the notice, then moves on', () async {
      final harness = _Harness(account: newAccount);
      final gate = harness.start();
      await flush();

      await gate.saveFirstAccess(displayName: 'Anna');

      expect(harness.accounts.saves.single, (
        userId: anna.id,
        displayName: 'Anna',
        avatarUrl: null,
        avatarSource: ProfilePhotoSource.google,
        avatarPath: null,
        noticeVersion: privacyNoticeVersion,
        isDemo: false,
      ));
      // No household yet: A7 is next.
      expect(gate.value, const StartupState.household());
      expect(harness.savedState?.noticeRead, isTrue);
      expect(harness.savedState?.hasProfile, isTrue);
      expect(harness.savedState?.displayName, 'Anna');
      expect(gate.displayName, 'Anna');
    });

    test('with the checkbox only saves only the notice', () async {
      final harness = _Harness(account: oldNoticeAccount);
      final gate = harness.start();
      await flush();

      await gate.saveFirstAccess();

      expect(harness.accounts.saves.single.displayName, isNull);
      expect(gate.value, const StartupState.hub());
    });

    test('stays when the save fails', () async {
      final harness = _Harness(account: newAccount)
        ..accounts.saveError = offline;
      final gate = harness.start();
      await flush();

      await expectLater(
        gate.saveFirstAccess(displayName: 'Anna'),
        throwsA(offline),
      );
      expect(gate.value, const StartupState.welcome(noticeOnly: false));
    });
  });

  group('the household', () {
    test('once created, A9 comes next, then the hub', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();
      expect(gate.value, const StartupState.household());

      await gate.householdCreated();

      expect(gate.value, const StartupState.invite());
      expect(harness.savedState?.hasMember, isTrue);
      // No read: the answer of create_household is enough.
      expect(harness.accounts.reads, 1);

      gate.inviteDone();
      expect(gate.value, const StartupState.hub());
    });

    test('A9 is kept only in memory: a cold start goes to the hub', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();
      await gate.householdCreated();
      expect(gate.value, const StartupState.invite());

      harness.accounts.status = noHouseholdAccount.copyWith(hasMember: true);
      final again = harness.start();
      await flush();

      expect(again.value, const StartupState.hub());
    });

    test('A9 goes with the session', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();
      await gate.householdCreated();

      harness.auth.loseSession();
      harness.accounts.status = noHouseholdAccount.copyWith(hasMember: true);
      harness.auth.openSession();
      await flush();

      expect(gate.value, const StartupState.hub());
    });

    test('once joined, the gate moves on to the hub, and saves it', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();
      expect(gate.value, const StartupState.household());

      await gate.householdJoined();

      expect(gate.value, const StartupState.hub());
      expect(harness.savedState?.hasMember, isTrue);
      expect(harness.savedState?.displayName, 'Anna Maria');
      // No read: the answer of create_household is enough.
      expect(harness.accounts.reads, 1);
    });

    test('after already_member, the state is read again', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();

      harness.accounts.status = noHouseholdAccount.copyWith(hasMember: true);
      await gate.householdJoined(reread: true);

      expect(harness.accounts.reads, 2);
      expect(gate.value, const StartupState.hub());
      expect(harness.savedState?.hasMember, isTrue);
    });

    test('after already_member, a failed read still moves on', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();

      harness.accounts.readError = offline;
      await gate.householdJoined(reread: true);

      expect(gate.value, const StartupState.hub());
      expect(harness.savedState?.hasMember, isTrue);
    });
  });

  group('the pending invite', () {
    test('a link without a household opens A10, and is saved', () async {
      final harness = _Harness(account: noHouseholdAccount);
      final gate = harness.start();
      await flush();
      var notified = 0;
      gate
        ..addListener(() => notified++)
        ..receiveInvite(_link);

      // The router reads the new step at once; the listeners hear later.
      expect(gate.value, const StartupState.household(joining: true));
      expect(notified, 0);
      await flush();
      expect(notified, 1);
      expect(gate.pendingInvite?.token, inventedToken);
      expect(gate.pendingInvite?.code, 'K7QMX2PA');
      expect(harness.savedInvite, gate.pendingInvite);
    });

    test('one saved on the device opens A10 at the start', () async {
      final harness = _Harness(account: noHouseholdAccount)..saveInvite();
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.household(joining: true));
      expect(gate.pendingInvite?.code, 'K7QMX2PA');
    });

    test('a link before the sign-in waits for A2 and A3, then A10', () async {
      final harness = _Harness(signedIn: false, account: newAccount);
      final gate = harness.start();
      await flush();

      gate.receiveInvite(_link);
      await flush();
      expect(gate.value, const StartupState.signIn());

      harness.auth.openSession();
      await flush();
      expect(gate.value, const StartupState.welcome(noticeOnly: false));

      await gate.saveFirstAccess(displayName: 'Carla');
      expect(gate.value, const StartupState.household(joining: true));
    });

    test('goes after the join', () async {
      final harness = _Harness(account: noHouseholdAccount)..saveInvite();
      final gate = harness.start();
      await flush();

      await gate.householdJoined();
      await flush();

      expect(gate.pendingInvite, isNull);
      expect(harness.savedInvite, isNull);
      expect(gate.value, const StartupState.hub());
      expect(gate.notice.value, isNull);
    });

    test('goes after already_member too, without a notice', () async {
      final harness = _Harness(account: noHouseholdAccount)..saveInvite();
      final gate = harness.start();
      await flush();

      harness.accounts.status = noHouseholdAccount.copyWith(hasMember: true);
      await gate.householdJoined(reread: true);
      await flush();

      expect(gate.pendingInvite, isNull);
      expect(gate.notice.value, isNull);
    });

    test('goes with the back from A10 to A7', () async {
      final harness = _Harness(account: noHouseholdAccount)..saveInvite();
      final gate = harness.start();
      await flush();

      await gate.forgetInvite();

      expect(gate.value, const StartupState.household());
      expect(harness.savedInvite, isNull);
    });

    test('goes after seven days', () async {
      final harness = _Harness(account: noHouseholdAccount)
        ..saveInvite(age: PendingInvite.lifetime);
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.household());
      expect(gate.pendingInvite, isNull);
      expect(harness.savedInvite, isNull);
    });

    test('a day younger, it stays', () async {
      final harness = _Harness(account: noHouseholdAccount)
        ..saveInvite(age: PendingInvite.lifetime - const Duration(days: 1));
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.household(joining: true));
    });

    test('"Esci" keeps it, as a value of the device', () async {
      final harness = _Harness(account: noHouseholdAccount)..saveInvite();
      final gate = harness.start();
      await flush();

      await gate.signOut();

      expect(harness.savedInvite, isNotNull);
    });

    test('the deletion of a demo account forgets it', () async {
      final harness = _Harness(
        account: noHouseholdAccount.copyWith(isDemo: true),
      )..saveInvite();
      final gate = harness.start();
      await flush();

      await gate.deleteDemoAccount();

      expect(harness.savedInvite, isNull);
      expect(gate.pendingInvite, isNull);
    });

    test('with a household it is not kept, and the hub says so', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();

      gate.receiveInvite(_link);
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(gate.pendingInvite, isNull);
      expect(harness.savedInvite, isNull);
      expect(gate.notice.value, StartupNotice.alreadyInHousehold);

      gate.clearNotice();
      expect(gate.notice.value, isNull);
    });

    test('a saved one meets an account with a household: it goes, and the '
        'hub says so', () async {
      final harness = _Harness()..saveInvite();
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(harness.savedInvite, isNull);
      expect(gate.notice.value, StartupNotice.alreadyInHousehold);
    });
  });

  group('the location step', () {
    /// A city of the invented list, chosen on the day of [harness].
    LocationChoice cityChoice(_Harness harness) => LocationChoice.city(
      const ChosenCity(
        id: 1001,
        name: 'Cittaprova',
        detail: 'Regione di prova · Italia',
        latitude: 45.46,
        longitude: 9.19,
      ),
      savedAt: harness.now,
    );

    test('with a household and no choice on the device is A11', () async {
      final gate = _Harness(locationChosen: false).start();
      await flush();

      expect(gate.value, const StartupState.location());
    });

    test('with a choice on the device is the hub', () async {
      final at = DateTime(2031, 3, 15);
      for (final choice in [
        LocationChoice.device(savedAt: at),
        LocationChoice.skipped(savedAt: at),
        cityChoice(_Harness()),
      ]) {
        final harness = _Harness(locationChosen: false);
        harness.store.values[StartupGate.locationChoiceKey] = jsonEncode(
          choice.toJson(),
        );
        final gate = harness.start();
        await flush();

        expect(gate.value, const StartupState.hub(), reason: '$choice');
      }
    });

    test('a choice ends it: saved on the device, then the hub', () async {
      final harness = _Harness(locationChosen: false);
      final gate = harness.start();
      await flush();

      final choice = cityChoice(harness);
      await gate.chooseLocation(choice);

      expect(gate.value, const StartupState.hub());
      expect(harness.store.locationChoice, choice);
    });

    test('after A9 ("Più tardi") comes A11, then the hub', () async {
      final harness = _Harness(
        account: noHouseholdAccount,
        locationChosen: false,
      );
      final gate = harness.start();
      await flush();
      await gate.householdCreated();
      expect(gate.value, const StartupState.invite());

      gate.inviteDone();
      expect(gate.value, const StartupState.location());

      await gate.chooseLocation(LocationChoice.skipped(savedAt: harness.now));
      expect(gate.value, const StartupState.hub());
    });

    test('after "Entra" of A10 comes A11, then the hub', () async {
      final harness = _Harness(
        account: noHouseholdAccount,
        locationChosen: false,
      )..saveInvite();
      final gate = harness.start();
      await flush();
      expect(gate.value, const StartupState.household(joining: true));

      await gate.householdJoined();
      expect(gate.value, const StartupState.location());

      await gate.chooseLocation(LocationChoice.device(savedAt: harness.now));
      expect(gate.value, const StartupState.hub());
    });

    test('a second device of the account goes from sign-in to A11', () async {
      final harness = _Harness(signedIn: false, locationChosen: false);
      final gate = harness.start();
      await flush();
      expect(gate.value, const StartupState.signIn());

      harness.auth.openSession();
      await flush();

      // Profile and household are there: no A3 nor A7.
      expect(gate.value, const StartupState.location());
    });

    test('"Esci" keeps the choice: the next sign-in opens the hub', () async {
      final harness = _Harness(locationChosen: false);
      final gate = harness.start();
      await flush();
      await gate.chooseLocation(LocationChoice.skipped(savedAt: harness.now));

      await gate.signOut();
      expect(harness.store.locationChoice, isNotNull);

      harness.auth.openSession();
      await flush();
      expect(gate.value, const StartupState.hub());
    });

    test('"Elimina account demo" deletes it: A11 comes again', () async {
      final harness = _Harness(account: demoAccount);
      final gate = harness.start();
      await flush();
      expect(gate.value, const StartupState.hub());

      await gate.deleteDemoAccount();
      expect(harness.store.locationChoice, isNull);

      harness.auth.openSession();
      await flush();
      expect(gate.value, const StartupState.location());
    });

    test('a read that fails leaves the step missing', () async {
      final harness = _Harness()..store.locationReadError = Exception('read');
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.location());
    });

    test('a write that fails ends the step for this run only', () async {
      final harness = _Harness(locationChosen: false)
        ..store.locationWriteError = Exception('write');
      final gate = harness.start();
      await flush();

      await gate.chooseLocation(LocationChoice.skipped(savedAt: harness.now));
      expect(gate.value, const StartupState.hub());
      expect(harness.store.locationChoice, isNull);

      // The next start asks again.
      final again = harness.start();
      await flush();
      expect(again.value, const StartupState.location());
    });

    test('a saved value of another version leaves the step missing', () async {
      final harness = _Harness(locationChosen: false);
      harness.store.values[StartupGate.locationChoiceKey] =
          '{"v":99,"kind":"skipped","savedAt":"2031-03-01T09:00:00.000Z"}';
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.location());
    });

    test('the return to the foreground during A11 does not lock', () async {
      final harness = _Harness(secure: true, locationChosen: false);
      final gate = harness.start();
      await flush();
      harness.lock.answer(UnlockResult.unlocked);
      await flush();
      expect(gate.value, const StartupState.location());

      gate.handleHide();
      harness.clock.advance(const Duration(minutes: 20));
      gate.handleResume();
      await flush();

      expect(gate.value.locked, isFalse);
    });

    test('a cold start with a session locks above A11', () async {
      final gate = _Harness(secure: true, locationChosen: false).start();
      await flush();

      expect(gate.value, const StartupState.location().withLock(locked: true));
    });
  });

  group('the saved choice of the location', () {
    const city = ChosenCity(
      id: 1003,
      name: 'Cittaprova Alta in Val di Prova',
      detail: 'Altra regione di prova · Italia',
      latitude: 46.5,
      longitude: 11.35,
    );

    test('reads what it writes, in its three forms', () {
      final at = DateTime.utc(2031, 3, 15, 10);
      for (final choice in [
        LocationChoice.device(savedAt: at),
        LocationChoice.skipped(savedAt: at),
        LocationChoice.city(city, savedAt: at),
      ]) {
        final json = jsonDecode(jsonEncode(choice.toJson())) as Map;
        expect(LocationChoice.fromJson(json), choice);
        expect(json['v'], LocationChoice.version);
      }
    });

    test('the permission keeps no coordinates', () {
      final json = LocationChoice.device(savedAt: DateTime.utc(2031)).toJson();
      expect(json.keys, unorderedEquals(['v', 'kind', 'savedAt']));
    });

    test('never shows the city in a log', () {
      final choice = LocationChoice.city(city, savedAt: DateTime.utc(2031));
      expect('$choice', 'LocationChoice(city)');
      expect('$city', 'ChosenCity()');
    });

    test('rejects what is not a choice', () {
      const at = '2031-03-01T09:00:00.000Z';
      for (final json in [
        null,
        'skipped',
        {'kind': 'skipped', 'savedAt': at},
        {'v': 1, 'kind': 'other', 'savedAt': at},
        {'v': 1, 'kind': 'city', 'savedAt': at},
        {'v': 1, 'kind': 'skipped', 'savedAt': 'yesterday'},
      ]) {
        expect(LocationChoice.fromJson(json), isNull, reason: '$json');
      }
    });
  });

  group('"Esci"', () {
    test('deletes the device and the saved state, then signs out', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();
      expect(harness.devices.rows, hasLength(1));
      harness.store.values['device.location'] = 'kept';

      await gate.signOut();

      expect(harness.devices.rows, isEmpty);
      // The choice of A11 is a value of the device: it stays too.
      expect(harness.store.values, {
        'device.location': 'kept',
        StartupGate.locationChoiceKey: jsonEncode(skippedLocation.toJson()),
      });
      expect(harness.auth.signOuts, 1);
    });

    test('signs out also when the device cannot be deleted', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();
      harness.devices.error = offline;

      await gate.signOut();

      expect(harness.store.values, isNot(contains(DeviceRegistry.storeKey)));
      expect(harness.auth.signOuts, 1);
      expect(gate.value.step, StartupStep.signIn);
    });

    test('keeps the choice of a demo account not yet used', () async {
      final harness = _Harness(account: newAccount);
      harness.store.values[StartupGate.demoChoiceKey] = 'true';
      final gate = harness.start();
      await flush();

      await gate.signOut();

      expect(harness.store.values, {
        StartupGate.demoChoiceKey: 'true',
        StartupGate.locationChoiceKey: jsonEncode(skippedLocation.toJson()),
      });
    });
  });

  group('demo accounts', () {
    test('the choice of A2 makes A3 create a demo profile', () async {
      final harness = _Harness(account: newAccount);
      final gate = harness.start();
      await gate.chooseDemo(demo: true);
      expect(await gate.demoChosen(), isTrue);
      harness.auth.loseSession();
      harness.auth.openSession();
      await flush();

      expect(
        gate.value,
        const StartupState.welcome(noticeOnly: false, demo: true),
      );

      await gate.saveFirstAccess(displayName: 'Anna');

      expect(harness.accounts.saves.single.isDemo, isTrue);
      expect(await gate.demoChosen(), isFalse);
      expect(gate.isDemo, isTrue);
      expect(harness.savedState?.isDemo, isTrue);
    });

    test('with a profile the choice goes, without effect', () async {
      final harness = _Harness(account: oldNoticeAccount);
      harness.store.values[StartupGate.demoChoiceKey] = 'true';
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.welcome(noticeOnly: true));
      expect(await gate.demoChosen(), isFalse);

      await gate.saveFirstAccess();
      expect(harness.accounts.saves.single.isDemo, isFalse);
      expect(gate.isDemo, isFalse);
    });

    test('the account says whether it is demo', () async {
      final gate = _Harness(account: demoAccount).start();
      await flush();

      expect(gate.isDemo, isTrue);
    });

    test('the deletion empties the device and signs out in silence', () async {
      final harness = _Harness(account: demoAccount);
      final gate = harness.start();
      await flush();
      harness.store.values['device.location'] = 'asked';

      await gate.deleteDemoAccount();
      await flush();

      expect(harness.accounts.deletions, 1);
      expect(harness.store.values, isEmpty);
      expect(harness.devices.rows, hasLength(1));
      expect(harness.auth.signOuts, 1);
      expect(gate.value, const StartupState.signIn(SignInArrival.signedOut));
    });

    test('a failed deletion changes nothing and throws', () async {
      final harness = _Harness(account: demoAccount)
        ..accounts.deleteError = offline;
      final gate = harness.start();
      await flush();
      final before = Map.of(harness.store.values);

      await expectLater(gate.deleteDemoAccount(), throwsA(offline));

      expect(harness.store.values, before);
      expect(harness.auth.signOuts, 0);
      expect(gate.value, const StartupState.hub());
    });

    test(
      'a session the client closes during the deletion is no lost session',
      () async {
        final harness = _Harness(account: demoAccount)
          ..accounts.deleteGate = Completer<void>();
        final gate = harness.start();
        await flush();

        final deletion = gate.deleteDemoAccount();
        await flush();
        // The account is gone on the server: the client closes the session
        // before the answer arrives.
        harness.auth.loseSession();
        await flush();
        expect(gate.value, const StartupState.signIn(SignInArrival.signedOut));

        harness.accounts.deleteGate!.complete();
        await deletion;
        await flush();

        expect(harness.accounts.deletions, 1);
        expect(harness.store.values, isEmpty);
        expect(gate.value, const StartupState.signIn(SignInArrival.signedOut));
        expect(gate.value.sessionLost, isFalse);
      },
    );

    test('after a failed deletion, a lost session says so', () async {
      final harness = _Harness(account: demoAccount)
        ..accounts.deleteError = serverError;
      final gate = harness.start();
      await flush();

      await expectLater(gate.deleteDemoAccount(), throwsA(serverError));
      expect(gate.value, const StartupState.hub());

      harness.auth.loseSession();
      await flush();

      expect(gate.value, const StartupState.signIn(SignInArrival.sessionLost));
    });
  });

  group('the saved state', () {
    test('keeps the flag of a demo account', () {
      expect(AccountStatus.fromJson(demoAccount.toJson()), demoAccount);
    });

    test('saved before the demo accounts reads as a real account', () {
      expect(
        AccountStatus.fromJson({
          'hasProfile': true,
          'noticeVersion': privacyNoticeVersion,
          'hasMember': true,
        }),
        readyAccount,
      );
    });

    test('keeps the display name', () {
      expect(
        AccountStatus.fromJson(noHouseholdAccount.toJson()),
        noHouseholdAccount,
      );
    });

    test('saved before the greeting of A7 reads without a name', () {
      final status = AccountStatus.fromJson({
        'hasProfile': true,
        'noticeVersion': privacyNoticeVersion,
        'hasMember': false,
        'isDemo': false,
      });
      expect(status?.displayName, isNull);
      expect(status?.hasMember, isFalse);
    });
  });

  group('the lock', () {
    /// The app hidden for [duration], then back in the foreground.
    void away(_Harness harness, StartupGate gate, Duration duration) {
      gate.handleHide();
      harness.clock.advance(duration);
      gate.handleResume();
    }

    /// A gate on the hub, unlocked after its cold start.
    Future<StartupGate> unlockedOnHub(_Harness harness) async {
      final gate = harness.start();
      await flush();
      harness.lock.answer(UnlockResult.unlocked);
      await flush();
      expect(gate.value, const StartupState.hub());
      return gate;
    }

    test('covers a cold start with a session and asks to unlock', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.hub().withLock(locked: true));
      expect(harness.lock.requests, 1);
      expect(harness.lock.requestOpen, isTrue);
    });

    test('runs alongside the read of the account', () async {
      final harness = _Harness(secure: true, account: oldNoticeAccount)
        ..accounts.readGate = Completer<void>();
      final gate = harness.start();
      await flush();

      expect(gate.value, const StartupState.checking().withLock(locked: true));
      expect(harness.lock.requestOpen, isTrue);

      harness.lock.answer(UnlockResult.unlocked);
      await flush();
      expect(gate.value, const StartupState.checking());

      harness.accounts.readGate!.complete();
      await flush();
      expect(gate.value, const StartupState.welcome(noticeOnly: true));
    });

    test('shows no step before the check of the screen lock', () async {
      final harness = _Harness(secure: true)
        ..lock.checkGate = Completer<void>();
      final gate = harness.start();
      await flush();

      expect(harness.accounts.reads, 1);
      expect(gate.value, const StartupState.checking());

      harness.lock.checkGate!.complete();
      await flush();
      expect(gate.value, const StartupState.hub().withLock(locked: true));
    });

    test('never comes without a secure screen lock', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();
      away(harness, gate, const Duration(minutes: 20));
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(harness.lock.checks, 2);
      expect(harness.lock.requests, 0);
    });

    test('never comes with the sign-in of this run', () async {
      final harness = _Harness(signedIn: false, secure: true);
      final gate = harness.start();
      await flush();

      harness.auth.openSession();
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(harness.lock.requests, 0);
    });

    test(
      'comes after 15 minutes hidden on the hub, after a sign-in too',
      () async {
        final harness = _Harness(signedIn: false, secure: true);
        final gate = harness.start();
        await flush();
        harness.auth.openSession();
        await flush();

        away(
          harness,
          gate,
          StartupGate.defaultLockAfter - const Duration(seconds: 1),
        );
        await flush();
        expect(gate.value.locked, isFalse);

        away(harness, gate, StartupGate.defaultLockAfter);
        await flush();
        expect(gate.value, const StartupState.hub().withLock(locked: true));
        expect(harness.lock.requests, 1);
      },
    );

    test('comes at once with "Subito", and the choice is saved', () async {
      final harness = _Harness(secure: true);
      final gate = await unlockedOnHub(harness);

      await gate.chooseLockAfter(Duration.zero);
      expect(gate.lockAfter, Duration.zero);
      expect(harness.store.values[StartupGate.lockAfterKey], '0');

      away(harness, gate, const Duration(seconds: 1));
      await flush();
      expect(gate.value, const StartupState.hub().withLock(locked: true));
    });

    test('reads the choice saved on the device', () async {
      final harness = _Harness(secure: true);
      harness.store.values[StartupGate.lockAfterKey] = '60';
      final gate = await unlockedOnHub(harness);
      expect(gate.lockAfter, const Duration(minutes: 1));

      away(harness, gate, const Duration(seconds: 59));
      await flush();
      expect(gate.value.locked, isFalse);

      away(harness, gate, const Duration(minutes: 1));
      await flush();
      expect(gate.value.locked, isTrue);
    });

    test('ignores a saved value that is not a choice', () async {
      final harness = _Harness(secure: true);
      harness.store.values[StartupGate.lockAfterKey] = '42';
      final gate = await unlockedOnHub(harness);
      expect(gate.lockAfter, StartupGate.defaultLockAfter);
    });

    test('counts each time hidden on its own', () async {
      final harness = _Harness(secure: true);
      final gate = await unlockedOnHub(harness);

      away(harness, gate, const Duration(seconds: 30));
      away(harness, gate, const Duration(seconds: 30));
      await flush();

      expect(gate.value.locked, isFalse);
    });

    test('does not come on the steps before the hub', () async {
      final harness = _Harness(
        signedIn: false,
        secure: true,
        account: newAccount,
      );
      final gate = harness.start();
      await flush();
      harness.auth.openSession();
      await flush();
      expect(gate.value.step, StartupStep.welcome);

      away(harness, gate, const Duration(minutes: 20));
      await flush();

      expect(gate.value.locked, isFalse);
      expect(harness.lock.requests, 0);
    });

    test('does not come when the app was only inactive', () async {
      final harness = _Harness(secure: true);
      final gate = await unlockedOnHub(harness);

      harness.clock.advance(const Duration(minutes: 20));
      gate.handleResume();
      await flush();

      expect(gate.value.locked, isFalse);
    });

    test('ignores the changes of the app during a request', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();
      expect(harness.lock.requests, 1);

      // The screen of the PIN hides the app.
      away(harness, gate, const Duration(minutes: 20));
      await flush();
      expect(harness.lock.requests, 1);

      harness.lock.answer(UnlockResult.unlocked);
      await flush();
      expect(gate.value.locked, isFalse);

      gate.handleResume();
      await flush();
      expect(gate.value.locked, isFalse);
    });

    test('goes when the request succeeds', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      expect(gate.unlocking.value, isTrue);
      harness.lock.answer(UnlockResult.unlocked);
      await flush();

      expect(gate.value, const StartupState.hub());
      expect(gate.unlocking.value, isFalse);
    });

    test('opens one request at a time', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      unawaited(gate.unlock());
      await flush();

      expect(harness.lock.requests, 1);
    });

    test('stays when the user cancels, until the next return', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      harness.lock.answer(UnlockResult.cancelled);
      await flush();
      expect(gate.value.locked, isTrue);
      expect(gate.unlocking.value, isFalse);
      expect(harness.lock.requestOpen, isFalse);

      // The notification shade: no return from the background.
      gate.handleResume();
      await flush();
      expect(harness.lock.requests, 1);

      // "Sblocca".
      unawaited(gate.unlock());
      await flush();
      expect(harness.lock.requests, 2);
      harness.lock.answer(UnlockResult.cancelled);
      await flush();

      away(harness, gate, const Duration(seconds: 5));
      await flush();
      expect(harness.lock.requests, 3);
      expect(harness.lock.requestOpen, isTrue);
    });

    test('stays on any other failure, without a new request', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      harness.lock.answer(UnlockResult.failed);
      await flush();

      expect(gate.value.locked, isTrue);
      expect(harness.lock.requests, 1);
    });

    test('asks again on the return when the system stopped the request '
        'as the app left', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      gate.handleHide();
      harness.lock.answer(UnlockResult.failed);
      await flush();
      expect(harness.lock.requests, 1);

      gate.handleResume();
      await flush();
      expect(harness.lock.requests, 2);
    });

    test(
      'does not ask again after a cancel from the screen of the PIN',
      () async {
        final harness = _Harness(secure: true);
        final gate = harness.start();
        await flush();

        gate.handleHide();
        harness.lock.answer(UnlockResult.cancelled);
        await flush();
        gate.handleResume();
        await flush();

        expect(harness.lock.requests, 1);
        expect(gate.value.locked, isTrue);
      },
    );

    test('goes when the screen lock was removed', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      harness.lock.answer(UnlockResult.noCredentials);
      await flush();

      expect(gate.value, const StartupState.hub());
    });

    test('reads the screen lock at every return', () async {
      final harness = _Harness();
      final gate = harness.start();
      await flush();
      expect(gate.value.locked, isFalse);

      harness.lock.secure = true;
      away(harness, gate, const Duration(minutes: 20));
      await flush();
      expect(gate.value.locked, isTrue);
      harness.lock.answer(UnlockResult.unlocked);
      await flush();

      harness.lock.secure = false;
      away(harness, gate, const Duration(minutes: 20));
      await flush();
      expect(gate.value.locked, isFalse);
      expect(harness.lock.checks, 3);
    });

    test('goes with "Esci", to sign-in without a message', () async {
      final harness = _Harness(secure: true);
      final gate = harness.start();
      await flush();

      await gate.signOut();
      await flush();

      expect(gate.value, const StartupState.signIn(SignInArrival.signedOut));
    });

    test(
      'goes when the session is lost, to sign-in with the message',
      () async {
        final harness = _Harness(secure: true);
        final gate = harness.start();
        await flush();

        harness.auth.loseSession();
        await flush();
        expect(
          gate.value,
          const StartupState.signIn(SignInArrival.sessionLost),
        );

        // A request that ends later changes nothing.
        harness.lock.answer(UnlockResult.unlocked);
        await flush();
        expect(
          gate.value,
          const StartupState.signIn(SignInArrival.sessionLost),
        );
      },
    );
  });

  group('the switch "Cielo e meteo"', () {
    final at = DateTime(2031, 3, 15);
    const city = ChosenCity(
      id: 1001,
      name: 'Cittaprova',
      detail: 'Regione di prova · Italia',
      latitude: 45.46,
      longitude: 9.19,
    );

    test('is on with a position or a city, off after "Salta"', () async {
      for (final (choice, on) in [
        (LocationChoice.device(savedAt: at), true),
        (LocationChoice.city(city, savedAt: at), true),
        (LocationChoice.skipped(savedAt: at), false),
      ]) {
        final harness = _Harness(locationChosen: false);
        harness.store.values[StartupGate.locationChoiceKey] = jsonEncode(
          choice.toJson(),
        );
        final gate = harness.start();
        await flush();

        expect(gate.skyOn, on, reason: '$choice');
        expect(gate.locationChoice, choice);
      }
    });

    test('off is saved on the device and read again', () async {
      final harness = _Harness(locationChosen: false);
      harness.store.values[StartupGate.locationChoiceKey] = jsonEncode(
        LocationChoice.device(savedAt: at).toJson(),
      );
      final gate = harness.start();
      await flush();
      var changes = 0;
      gate.addListener(() => changes++);

      await gate.chooseSky(on: false);
      expect(gate.skyOn, isFalse);
      expect(changes, 1);
      expect(harness.store.values[StartupGate.skyKey], 'off');

      final again = harness.start();
      await flush();
      expect(again.skyOn, isFalse);

      await again.chooseSky(on: true);
      expect(again.skyOn, isTrue);
      expect(harness.store.values, isNot(contains(StartupGate.skyKey)));
    });

    test('on without a place changes nothing', () async {
      final gate = _Harness().start();
      await flush();
      var changes = 0;
      gate.addListener(() => changes++);

      await gate.chooseSky(on: true);
      expect(gate.skyOn, isFalse);
      expect(changes, 0);
    });

    test('a place chosen again turns it on', () async {
      final harness = _Harness(locationChosen: false);
      harness.store.values[StartupGate.locationChoiceKey] = jsonEncode(
        LocationChoice.device(savedAt: at).toJson(),
      );
      final gate = harness.start();
      await flush();
      await gate.chooseSky(on: false);

      await gate.chooseLocation(LocationChoice.city(city, savedAt: at));
      expect(gate.skyOn, isTrue);
      expect(harness.store.values, isNot(contains(StartupGate.skyKey)));
    });

    test('"Nessuna" turns it off', () async {
      final harness = _Harness(locationChosen: false);
      harness.store.values[StartupGate.locationChoiceKey] = jsonEncode(
        LocationChoice.device(savedAt: at).toJson(),
      );
      final gate = harness.start();
      await flush();

      await gate.chooseLocation(LocationChoice.skipped(savedAt: at));
      expect(gate.skyOn, isFalse);
    });
  });

  group('the news of an update', () {
    test('come after the location', () async {
      final gate = _Harness(latestNews: 2, locationChosen: false).start();
      await flush();
      expect(gate.value, const StartupState.location());

      await gate.chooseLocation(skippedLocation);
      expect(gate.value, const StartupState.news());

      await gate.newsRead();
      expect(gate.value, const StartupState.hub());
    });

    test('lock again on the return, as the hub does', () async {
      final harness = _Harness(latestNews: 1, secure: true);
      final gate = harness.start();
      await flush();
      harness.lock.answer(UnlockResult.unlocked);
      await flush();
      expect(gate.value, const StartupState.news());

      gate.handleHide();
      harness.clock.advance(StartupGate.defaultLockAfter);
      gate.handleResume();
      await flush();
      expect(gate.value.locked, isTrue);
    });

    test('do not come back after the deletion of a demo account', () async {
      final harness = _Harness(latestNews: 2);
      final gate = harness.start();
      await flush();
      await gate.newsRead();

      await gate.deleteDemoAccount();
      expect(harness.store.values, {StartupGate.newsSeenKey: '2'});
    });

    test('stay until they are read, then never show again', () async {
      final harness = _Harness(latestNews: 2);
      harness.store.values[StartupGate.newsSeenKey] = '1';
      final gate = harness.start();
      await flush();
      expect(gate.newsSeen, 1);
      expect(gate.value, const StartupState.news());

      harness.auth.loseSession();
      harness.auth.openSession();
      await flush();
      expect(gate.value, const StartupState.news());

      await gate.newsRead();
      harness.auth.loseSession();
      harness.auth.openSession();
      await flush();
      expect(gate.value, const StartupState.hub());
    });
  });
}
