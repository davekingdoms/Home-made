import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:homemade/features/device/supabase_device_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/supabase_analysis_repository.dart';
import 'package:homemade/features/finance/summary/supabase_summary_repository.dart';
import 'package:homemade/features/household/household_repository.dart';
import 'package:homemade/features/household/supabase_household_repository.dart';
import 'package:homemade/features/hub/bank_problems.dart';
import 'package:homemade/features/hub/supabase_hub_repository.dart';
import 'package:homemade/features/notifications/supabase_app_release_repository.dart';
import 'package:homemade/features/settings/supabase_preferences_repository.dart';
import 'package:homemade/features/startup/account_status.dart';
import 'package:homemade/features/startup/supabase_account_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/bank_fakes.dart';

/// Invented ids.
const _userId = '00000000-0000-4000-8000-00000000a001';
const _deviceId = '00000000-0000-4000-8000-00000000d001';
const _householdId = '00000000-0000-4000-8000-00000000c001';

/// A Supabase client whose requests [handler] answers, with no network.
/// The requests are collected in [requests].
SupabaseClient _client(
  List<http.Request> requests,
  Future<http.Response> Function(http.Request request) handler,
) {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'placeholder',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      requests.add(request);
      final response = await handler(request);
      // The client reads the request back from the response.
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        headers: response.headers,
        request: request,
      );
    }),
  );
  addTearDown(client.dispose);
  return client;
}

http.Response _json(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// The error PostgREST sends for a unique violation, with invented values.
http.Response get _duplicate => _json({
  'code': '23505',
  'details': 'Key already exists.',
  'hint': null,
  'message': 'duplicate key value violates unique constraint',
}, 409);

void main() {
  test('the latest version of the app, with or without its page', () async {
    Object? url = 'https://example.com/app';
    final repository = SupabaseAppReleaseRepository(
      _client(
        [],
        (_) async => _json([
          {'build': 1010, 'name': '1.1.0', 'url': url},
        ]),
      ),
    );
    expect(
      (await repository.readLatest())?.url,
      Uri.https('example.com', 'app'),
    );
    url = null;
    final release = await repository.readLatest();
    expect(release?.name, '1.1.0');
    expect(release?.url, isNull);
  });

  group('devices', () {
    test('inserts the row of the device without asking it back', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => http.Response('', 201));

      await SupabaseDeviceRepository(client)
          .insert(id: _deviceId, userId: _userId, platform: 'android');

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/devices');
      // Without return=representation PostgREST sends no row back.
      expect(
        request.headers['Prefer'] ?? '',
        isNot(contains('return=representation')),
      );
      expect(jsonDecode(request.body), {
        'id': _deviceId,
        'user_id': _userId,
        'platform': 'android',
      });
    });

    test('takes a 23505 as a row already saved', () async {
      final client = _client([], (_) async => _duplicate);

      await expectLater(
        SupabaseDeviceRepository(client)
            .insert(id: _deviceId, userId: _userId, platform: 'android'),
        completes,
      );
    });

    test('throws any other error', () async {
      final client = _client(
        [],
        (_) async => _json({'code': '42501', 'message': 'denied'}, 403),
      );

      await expectLater(
        SupabaseDeviceRepository(client)
            .insert(id: _deviceId, userId: _userId, platform: 'android'),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('deletes and touches only the row of the device', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => http.Response('', 204));
      final repository = SupabaseDeviceRepository(client);

      await repository.touch(_deviceId, DateTime.utc(2030, 3, 1, 9));
      await repository.delete(_deviceId);

      final [touch, delete] = requests;
      expect(touch.method, 'PATCH');
      expect(touch.url.queryParameters, {'id': 'eq.$_deviceId'});
      expect(jsonDecode(touch.body), {
        'last_seen_at': '2030-03-01T09:00:00.000Z',
      });
      expect(delete.method, 'DELETE');
      expect(delete.url.queryParameters, {'id': 'eq.$_deviceId'});
    });
  });

  group('account', () {
    test('reads profile, settings and membership', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (request) async {
        return switch (request.url.path) {
          // maybeSingle on a GET reads a list of at most one row.
          '/rest/v1/profiles' => _json([
            {'id': _userId},
          ]),
          '/rest/v1/user_settings' => _json([
            {'privacy_notice_version': 'p1'},
          ]),
          '/rest/v1/rpc/current_member_id' => _json(
            '00000000-0000-4000-8000-00000000e001',
          ),
          _ => http.Response('', 404),
        };
      });

      final status = await SupabaseAccountRepository(client)
          .readStatus(_userId);

      expect(
        status,
        const AccountStatus(
          hasProfile: true,
          noticeVersion: 'p1',
          hasMember: true,
        ),
      );
      final profile = requests.firstWhere(
        (request) => request.url.path == '/rest/v1/profiles',
      );
      expect(profile.url.queryParameters['id'], 'eq.$_userId');
    });

    test('reads the flag of a demo account', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (request) async {
        return switch (request.url.path) {
          '/rest/v1/profiles' => _json([
            {'id': _userId, 'is_demo': true},
          ]),
          '/rest/v1/user_settings' => _json([
            {'privacy_notice_version': 'p1'},
          ]),
          _ => _json(null),
        };
      });

      final status = await SupabaseAccountRepository(client)
          .readStatus(_userId);

      expect(status.isDemo, isTrue);
      final profile = requests.firstWhere(
        (request) => request.url.path == '/rest/v1/profiles',
      );
      expect(profile.url.queryParameters['select'], contains('is_demo'));
    });

    test('reads the display name of the profile', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (request) async {
        return switch (request.url.path) {
          '/rest/v1/profiles' => _json([
            {'id': _userId, 'is_demo': false, 'display_name': 'Anna Maria'},
          ]),
          _ => _json(null),
        };
      });

      final status = await SupabaseAccountRepository(client)
          .readStatus(_userId);

      expect(status.displayName, 'Anna Maria');
      final profile = requests.firstWhere(
        (request) => request.url.path == '/rest/v1/profiles',
      );
      expect(profile.url.queryParameters['select'], contains('display_name'));
    });

    test('reads a new account as one without anything', () async {
      final client = _client([], (request) async {
        if (request.url.path.startsWith('/rest/v1/rpc/')) return _json(null);
        // maybeSingle on a GET: no row.
        return _json(<Object>[]);
      });

      final status = await SupabaseAccountRepository(client)
          .readStatus(_userId);

      expect(
        status,
        const AccountStatus(
          hasProfile: false,
          noticeVersion: null,
          hasMember: false,
        ),
      );
    });

    test('saves the profile before the notice, as upserts', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => http.Response('', 201));

      await SupabaseAccountRepository(client).saveFirstAccess(
        userId: _userId,
        displayName: 'Anna',
        avatarUrl: 'https://example.com/anna.png',
        noticeVersion: 'p1',
        readAt: DateTime.utc(2030, 3, 1, 9),
      );

      final [profile, settings, files] = requests;
      // The photos of the tries before it.
      expect(files.url.path, '/storage/v1/object/list/avatars');
      expect(profile.url.path, '/rest/v1/profiles');
      expect(
        profile.headers['Prefer'],
        contains('resolution=merge-duplicates'),
      );
      expect(jsonDecode(profile.body), {
        'id': _userId,
        'display_name': 'Anna',
        'avatar_url': 'https://example.com/anna.png',
        'avatar_source': 'google',
        'avatar_path': null,
      });
      expect(settings.url.path, '/rest/v1/user_settings');
      expect(jsonDecode(settings.body), {
        'user_id': _userId,
        'privacy_notice_version': 'p1',
        'privacy_notice_read_at': '2030-03-01T09:00:00.000Z',
      });
    });

    test('creates the profile of a demo account with its flag', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => http.Response('', 201));

      await SupabaseAccountRepository(client).saveFirstAccess(
        userId: _userId,
        displayName: 'Anna',
        noticeVersion: 'p1',
        readAt: DateTime.utc(2030, 3, 1, 9),
        isDemo: true,
      );

      expect(jsonDecode(requests.first.body), {
        'id': _userId,
        'display_name': 'Anna',
        'avatar_url': null,
        'avatar_source': 'google',
        'avatar_path': null,
        'is_demo': true,
      });
    });

    test('with the checkbox only saves only the notice', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => http.Response('', 201));

      await SupabaseAccountRepository(client).saveFirstAccess(
        userId: _userId,
        noticeVersion: 'p1',
        readAt: DateTime.utc(2030, 3, 1, 9),
      );

      expect(requests.single.url.path, '/rest/v1/user_settings');
    });

    test('deletes the demo account with its function', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => http.Response('', 204));

      await SupabaseAccountRepository(client).deleteDemoAccount();

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/delete_my_demo_account');
    });

    test('throws when the deletion is refused', () async {
      final client = _client(
        [],
        (_) async => _json({'code': 'P0001', 'message': 'not_demo'}, 400),
      );

      await expectLater(
        SupabaseAccountRepository(client).deleteDemoAccount(),
        throwsA(isA<PostgrestException>()),
      );
    });
  });

  group('household', () {
    test('creates it with its function, with the id of the device', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => _json(_householdId));

      await SupabaseHouseholdRepository(client).createHousehold(
        id: _householdId,
        name: 'Casa di prova',
        startDate: DateTime(2031, 3, 15),
        cashOpeningCents: 1250,
      );

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/create_household');
      expect(jsonDecode(request.body), {
        'id': _householdId,
        'name': 'Casa di prova',
        'start_date': '2031-03-15',
        'cash_opening_cents': 1250,
      });
    });

    test('sends no cash as null', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) async => _json(_householdId));

      await SupabaseHouseholdRepository(client).createHousehold(
        id: _householdId,
        name: 'Casa di prova',
        startDate: DateTime(2031, 3),
      );

      expect(
        jsonDecode(requests.single.body),
        containsPair('cash_opening_cents', null),
      );
    });

    test('throws the key of the error of the function', () async {
      final client = _client(
        [],
        (_) async =>
            _json({'code': 'P0001', 'message': 'start_date_out_of_range'}, 400),
      );

      Object? thrown;
      try {
        await SupabaseHouseholdRepository(client).createHousehold(
          id: _householdId,
          name: 'Casa di prova',
          startDate: DateTime(2031, 3),
        );
      } on Object catch (error) {
        thrown = error;
      }
      expect(
        CreateHouseholdError.of(thrown!),
        CreateHouseholdError.startDateOutOfRange,
      );
    });
  });

  group('invites', () {
    /// An invented token, of the length of a real one.
    const token = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdE';

    test('reads the name and the open invites, never the hash', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (request) async {
        if (request.url.path == '/rest/v1/households') {
          return _json({'name': 'Casa di prova'});
        }
        return _json([
          {
            'id': 'invite-2',
            'label': null,
            'expires_at': '2031-03-20T09:00:00+00:00',
            'created_at': '2031-03-13T09:00:00+00:00',
          },
          {
            'id': 'invite-1',
            'label': 'Bruno',
            'expires_at': '2031-03-18T09:00:00+00:00',
            'created_at': '2031-03-11T09:00:00+00:00',
          },
        ]);
      });

      final context = await SupabaseHouseholdRepository(
        client,
        now: () => DateTime.utc(2031, 3, 15, 10),
      ).readInviteContext();

      expect(context.householdName, 'Casa di prova');
      expect(context.openInvites.map((invite) => invite.label), [
        null,
        'Bruno',
      ]);
      expect(
        context.openInvites.first.expiresAt,
        DateTime.utc(2031, 3, 20, 9).toLocal(),
      );
      final invites = requests.singleWhere(
        (request) => request.url.path == '/rest/v1/invites',
      );
      final query = invites.url.queryParameters;
      expect(query['select'], 'id,label,expires_at,created_at');
      expect(query['used_at'], 'is.null');
      expect(query['revoked_at'], 'is.null');
      expect(query['expires_at'], 'gt.2031-03-15T10:00:00.000Z');
      expect(query['order'], 'created_at.desc.nullslast');
    });

    test('creates an invite with its label', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) async => _json([
          {'invite_id': 'invite-1', 'token': token, 'code': 'K7QMX2PA'},
        ]),
      );

      final invite = await SupabaseHouseholdRepository(client)
          .createInvite(label: 'Bruno');

      expect(requests.single.url.path, '/rest/v1/rpc/create_invite');
      expect(jsonDecode(requests.single.body), {'label': 'Bruno'});
      expect(invite.id, 'invite-1');
      expect(invite.token, token);
      expect(invite.code, 'K7QMX2PA');
      expect(invite.label, 'Bruno');
    });

    test('throws the key of the error of create_invite', () async {
      final client = _client(
        [],
        (_) async => _json({'code': 'P0001', 'message': 'household_full'}, 400),
      );

      Object? thrown;
      try {
        await SupabaseHouseholdRepository(client).createInvite();
      } on Object catch (error) {
        thrown = error;
      }
      expect(CreateInviteError.of(thrown!), CreateInviteError.householdFull);
    });

    test(
      'revokes only the row of the invite, at the time of the server',
      () async {
        final requests = <http.Request>[];
        final client = _client(requests, (_) async => http.Response('', 204));

        await SupabaseHouseholdRepository(client).revokeInvite('invite-1');

        final request = requests.single;
        expect(request.method, 'PATCH');
        expect(request.url.path, '/rest/v1/invites');
        expect(request.url.queryParameters, {'id': 'eq.invite-1'});
        // "now" for Postgres: never the time of the device.
        expect(jsonDecode(request.body), {'revoked_at': 'now'});
      },
    );

    test('says when another member revoked the invite first', () async {
      final client = _client(
        [],
        (_) async => _json({'code': 'P0001', 'message': 'invite_revoked'}, 400),
      );

      Object? thrown;
      try {
        await SupabaseHouseholdRepository(client).revokeInvite('invite-1');
      } on Object catch (error) {
        thrown = error;
      }
      expect(isInviteRevokedAlready(thrown!), isTrue);
      expect(
        isInviteRevokedAlready(
          const PostgrestException(message: 'refused', code: '42501'),
        ),
        isFalse,
      );
    });

    test('reads the preview, with the start date of the household', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) async => _json([
          {
            'error': null,
            'household_name': 'Casa di prova',
            'inviter_name': 'Anna',
            'member_names': ['Anna', 'Bruno'],
            'household_start_date': '2031-03-01',
          },
        ]),
      );

      final result = await SupabaseHouseholdRepository(client)
          .previewInvite(code: 'K7QMX2PA');

      expect(requests.single.url.path, '/rest/v1/rpc/invite_preview');
      expect(jsonDecode(requests.single.body), {
        'code': 'K7QMX2PA',
        'token': null,
      });
      expect(result.error, isNull);
      expect(result.preview?.householdName, 'Casa di prova');
      expect(result.preview?.inviterName, 'Anna');
      expect(result.preview?.memberNames, ['Anna', 'Bruno']);
      expect(result.preview?.householdStartDate, DateTime(2031, 3));
    });

    test('gives the error of the preview, without raising it', () async {
      final client = _client(
        [],
        (_) async => _json([
          {
            'error': 'invite_expired',
            'household_name': null,
            'inviter_name': null,
            'member_names': null,
            'household_start_date': null,
          },
        ]),
      );

      final result = await SupabaseHouseholdRepository(client)
          .previewInvite(token: token);

      expect(result.preview, isNull);
      expect(result.error, InviteError.expired);
    });

    test('an unknown key is an error of its own', () async {
      final client = _client(
        [],
        (_) async => _json([
          {'error': 'boh'},
        ]),
      );

      await expectLater(
        SupabaseHouseholdRepository(client).previewInvite(code: 'K7QMX2PA'),
        throwsA(isA<UnknownInviteError>()),
      );
    });

    test('joins with the token, the date and the cash', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) async => _json([
          {'error': null, 'member_id': 'member-1', 'household_id': 'house-1'},
        ]),
      );

      final error = await SupabaseHouseholdRepository(client).redeemInvite(
        token: token,
        cashOpeningCents: 750,
        startDate: DateTime(2031, 3, 10),
      );

      expect(error, isNull);
      expect(requests.single.url.path, '/rest/v1/rpc/redeem_invite');
      expect(jsonDecode(requests.single.body), {
        'code': null,
        'token': token,
        'cash_opening_cents': 750,
        'start_date': '2031-03-10',
      });
    });

    test('joins a household not started without a date', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) async => _json([
          {'error': null, 'member_id': 'member-1', 'household_id': 'house-1'},
        ]),
      );

      await SupabaseHouseholdRepository(client).redeemInvite(code: 'K7QMX2PA');

      expect(
        jsonDecode(requests.single.body),
        containsPair('start_date', null),
      );
    });

    test('gives the error of the join, without raising it', () async {
      final client = _client(
        [],
        (_) async => _json([
          {
            'error': 'start_date_out_of_range',
            'member_id': null,
            'household_id': null,
          },
        ]),
      );

      expect(
        await SupabaseHouseholdRepository(client)
            .redeemInvite(code: 'K7QMX2PA'),
        InviteError.startDateOutOfRange,
      );
    });
  });

  group('hub', () {
    /// Answers as PostgREST does, with invented values: Anna and, with
    /// [members] 2, Bruno.
    Future<http.Response> Function(http.Request) answers({
      int members = 2,
      List<Object?> accounts = const [
        {'kind': 'cash', 'opening_balance_cents': null},
        {'kind': 'bank', 'opening_balance_cents': null},
      ],
      List<Object?> connections = const [],
      List<Object?> balances = const [
        {'member_id': 'member-2', 'net_cents': 4730},
        {'member_id': 'member-1', 'net_cents': -4730},
      ],
    }) =>
        (request) async => _json(switch (request.url.pathSegments.last) {
          'households' => [
            {'name': 'Casa Esempio', 'start_date': '2031-03-01'},
          ],
          'members' => [
            {
              'id': 'member-1',
              'start_date': '2031-03-15',
              'profile': {'display_name': 'Anna', 'avatar_url': null},
            },
            if (members > 1)
              {
                'id': 'member-2',
                'start_date': '2031-03-01',
                'profile': {'display_name': 'Bruno', 'avatar_url': null},
              },
          ],
          'current_member_id' => 'member-1',
          'unclassified_count' => 8,
          'my_spending_by_month' => [
            for (var month = 1; month <= 6; month++)
              {
                'month': '2031-0$month-01',
                'shared_cents': month * 100,
                'personal_cents': 5,
              },
          ],
          'accounts' => accounts,
          'bank_connections' => connections,
          'my_accounts_total' => 564215,
          'member_balances' => balances,
          final path => throw StateError(path),
        });

    Iterable<String> paths(List<http.Request> requests) =>
        requests.map((request) => request.url.pathSegments.last);

    test('counts the payments of the plan the own member makes', () async {
      final client = _client(
        [],
        answers(
          balances: const [
            {'member_id': 'member-1', 'net_cents': -3000},
            {'member_id': 'member-2', 'net_cents': 2000},
            {'member_id': 'member-3', 'net_cents': 1000},
          ],
        ),
      );

      final data = await SupabaseHubRepository(client)
          .readHub(DateTime(2031, 6, 9));

      expect(data.netBalanceCents, -3000);
      expect(data.paymentsToMake, 2);
    });

    test('reads a household of two with the balances', () async {
      final requests = <http.Request>[];
      final client = _client(requests, answers());

      final data = await SupabaseHubRepository(client)
          .readHub(DateTime(2031, 6, 9));

      expect(data.today, DateTime(2031, 6, 9));
      expect(data.householdName, 'Casa Esempio');
      expect(data.householdStartDate, DateTime(2031, 3));
      expect(data.memberStartDate, DateTime(2031, 3, 15));
      expect(data.activeMembers, 2);
      expect(data.displayName, 'Anna');
      expect(data.avatarUrl, isNull);
      expect(data.unclassified, 8);
      expect(data.spendingByMonth, [105, 205, 305, 405, 505, 605]);
      expect(data.netBalanceCents, -4730);
      expect(data.paymentsToMake, 1);
      expect(data.accountsTotalCents, isNull);
      expect(data.hasBank, isTrue);
      expect(data.cashSet, isFalse);
      expect(paths(requests), isNot(contains('my_accounts_total')));
      final spending = requests.singleWhere(
        (request) => request.url.path.endsWith('my_spending_by_month'),
      );
      expect(jsonDecode(spending.body), {'today': '2031-06-09', 'months': 6});
      final byTable = {
        for (final request in requests)
          request.url.pathSegments.last: request.url.queryParameters,
      };
      expect(byTable['members'], containsPair('left_at', 'is.null'));
      expect(byTable['accounts'], containsPair('archived_at', 'is.null'));
    });

    test('reads the connections to the banks with a problem', () async {
      final requests = <http.Request>[];
      Map<String, Object?> row(String status, {String? validUntil}) => {
        'id': 'connection-1',
        'aspsp_name': 'Banca Esempio',
        'status': status,
        'valid_until': validUntil,
        'last_sync_at': null,
        'last_success_at': null,
        'last_error': null,
      };
      final client = _client(
        requests,
        answers(
          connections: [
            row('active', validUntil: '2031-09-01T10:00:00+00:00'),
            row('active', validUntil: '2031-06-01T10:00:00+00:00'),
            row('error'),
          ],
        ),
      );

      final data = await SupabaseHubRepository(client)
          .readHub(DateTime(2031, 6, 9, 9, 40));

      expect(data.today, DateTime(2031, 6, 9));
      expect(data.bankProblems.map((problem) => problem.kind), [
        BankProblemKind.consentExpired,
        BankProblemKind.syncFailed,
      ]);
      expect(paths(requests), isNot(contains('sync_runs')));
    });

    test('reads a member alone with the accounts', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        answers(
          members: 1,
          accounts: [
            {'kind': 'cash', 'opening_balance_cents': 0},
            {'kind': 'manual', 'opening_balance_cents': 100},
          ],
        ),
      );

      final data = await SupabaseHubRepository(client)
          .readHub(DateTime(2031, 6, 9));

      expect(data.activeMembers, 1);
      expect(data.accountsTotalCents, 564215);
      expect(data.netBalanceCents, isNull);
      expect(data.hasBank, isFalse);
      expect(data.cashSet, isTrue);
      expect(paths(requests), isNot(contains('member_balances')));
    });

    test('throws the error of any read, without retrying it', () async {
      final requests = <http.Request>[];
      final good = answers();
      final client = _client(
        requests,
        (request) async => request.url.pathSegments.last == 'unclassified_count'
            ? _json({'code': '42501', 'message': 'denied'}, 403)
            : await good(request),
      );

      await expectLater(
        SupabaseHubRepository(client).readHub(DateTime(2031, 6, 9)),
        throwsA(isA<PostgrestException>()),
      );
      expect(
        paths(requests).where((path) => path == 'unclassified_count'),
        hasLength(1),
      );
    });
  });

  group('summary', () {
    Future<http.Response> answers(http.Request request) async => _json(
      switch (request.url.pathSegments.last) {
        'households' => [
          {'start_date': '2031-03-01'},
        ],
        'members' => [
          {
            'id': 'member-1',
            'start_date': '2031-03-01',
            'left_at': null,
            'joined_at': '2031-02-20T10:00:00+00:00',
            'profile': {
              'display_name': 'Anna',
              'avatar_url': null,
              'paypal_me': null,
            },
          },
          {
            'id': 'member-2',
            'start_date': '2031-03-01',
            'left_at': null,
            'joined_at': '2031-02-21T10:00:00+00:00',
            'profile': {
              'display_name': 'Bruno',
              'avatar_url': null,
              'paypal_me': 'BrunoProva',
            },
          },
          {
            'id': 'member-3',
            'start_date': '2031-03-01',
            'left_at': '2031-05-01T10:00:00+00:00',
            'joined_at': '2031-02-22T10:00:00+00:00',
            'profile': null,
          },
        ],
        'current_member_id' => 'member-1',
        'unclassified_count' => 3,
        'my_spending_by_month' => [
          {'month': '2031-06-01', 'shared_cents': 8120, 'personal_cents': 4225},
        ],
        'my_analysis' => {
          'income': {'own_cents': 215000, 'cents': 398000},
        },
        'member_balances' => [
          {'member_id': 'member-1', 'net_cents': -4730},
          {'member_id': 'member-2', 'net_cents': 4000},
          {'member_id': 'member-3', 'net_cents': 730},
        ],
        'settlements' => [
          {
            'id': 'settlement-1',
            'payer_member_id': 'member-1',
            'payee_member_id': 'member-2',
            'amount_cents': 2500,
            'currency': 'EUR',
            'settled_on': '2031-05-18',
            'payer_transaction_id': null,
            'payee_transaction_id': 'transaction-9',
          },
        ],
        'initial_balances' => const <Object?>[],
        final path => throw StateError(path),
      },
    );

    test('reads the balances, the settlements and the spending', () async {
      final requests = <http.Request>[];
      final client = _client(requests, answers);

      final data = await SupabaseSummaryRepository(
        client,
        FakeBankLinkRepository(),
      ).readSummary(DateTime(2031, 6, 9, 9, 40));

      expect(data.today, DateTime(2031, 6, 9));
      expect(data.memberId, 'member-1');
      expect(data.householdStartDate, DateTime(2031, 3));
      expect(data.members.map((member) => member.name), [
        'Anna',
        'Bruno',
        null,
      ]);
      expect(data.members.last.active, isFalse);
      expect(data.member('member-2')?.paypalMe, 'BrunoProva');
      expect(data.balances, {
        'member-1': -4730,
        'member-2': 4000,
        'member-3': 730,
      });
      expect(data.ownPayments, hasLength(2));
      expect(data.settlements.single.linked, isTrue);
      expect(data.settlements.single.settledOn, DateTime(2031, 5, 18));
      expect(data.initialBalances, isNull);
      expect(data.sharedCents, 8120);
      expect(data.personalCents, 4225);
      expect(data.unclassified, 3);
      // The fake has an empty cash account and no bank.
      expect(data.accounts.hasBank, isFalse);
      expect(data.accounts.cashAccountId, 'cash');
      expect(data.accounts.cashOpeningSet, isFalse);
      final spending = requests.singleWhere(
        (request) => request.url.path.endsWith('my_spending_by_month'),
      );
      expect(jsonDecode(spending.body), {'today': '2031-06-09', 'months': 1});
      // The incomes of the whole month, as the Analysis asks them.
      expect(data.incomeCents, 215000);
      final analysis = requests.singleWhere(
        (request) => request.url.path.endsWith('my_analysis'),
      );
      expect(jsonDecode(analysis.body), {
        'from_date': '2031-06-01',
        'to_date': '2031-06-30',
        'today': '2031-06-09',
      });
      final byTable = {
        for (final request in requests)
          request.url.pathSegments.last: request.url.queryParameters,
      };
      expect(byTable['members'], isNot(contains('left_at')));
      expect(byTable['settlements'], containsPair('deleted_at', 'is.null'));
    });
  });

  group('analysis', () {
    final numbers = {
      'whole': {
        'cents': 41200,
        'difference_cents': -900,
        'year_ago_cents': null,
        'year_difference_cents': null,
        'months': [
          {'month': '2031-05-01', 'cents': 30000},
          {'month': '2031-06-01', 'cents': 41200},
        ],
        'categories': [
          {
            'id': 'category-1',
            'name': 'Casa',
            'cents': 41200,
            'difference_cents': 1200,
          },
        ],
      },
      'own': {
        'cents': 20600,
        'difference_cents': null,
        'year_ago_cents': null,
        'year_difference_cents': null,
        'months': const <Object?>[],
        'categories': const <Object?>[],
      },
      'personal': {
        'cents': 25000,
        'difference_cents': null,
        'year_ago_cents': 24000,
        'year_difference_cents': 1000,
        'months': const <Object?>[],
        'categories': const <Object?>[],
      },
      'income': {
        'own_cents': 215000,
        'cents': 398000,
        'partial': true,
        'members': [
          {
            'member_id': 'member-1',
            'cents': 215000,
            'lines': [
              {
                'date': '2031-06-05',
                'counterparty': 'Azienda Prova',
                'category': 'Stipendio',
                'cents': 215000,
              },
            ],
          },
        ],
      },
      'left_cents': 190000,
    };

    Future<http.Response> answers(http.Request request) async =>
        _json(switch (request.url.pathSegments.last) {
          'members' => [
            {
              'id': 'member-1',
              'start_date': '2031-03-01',
              'left_at': null,
              'joined_at': '2031-02-20T10:00:00+00:00',
              'profile': {'display_name': 'Anna'},
            },
            {
              'id': 'member-2',
              'start_date': '2031-03-01',
              'left_at': '2031-05-01T10:00:00+00:00',
              'joined_at': '2031-02-21T10:00:00+00:00',
              'profile': null,
            },
          ],
          'current_member_id' => 'member-1',
          'unclassified_count' => 3,
          'my_open_installments' => [
            {
              'plan_id': 'plan-1',
              'merchant': 'Arredi Esempio',
              'is_owner': true,
              'shared': true,
              'paid': 3,
              'installments_count': 10,
              'left_cents': 63000,
              'own_left_cents': 31500,
              'next_date': '2031-07-05',
              'next_cents': 9000,
              'own_next_cents': 4500,
            },
          ],
          'my_recurring' => [
            {
              'counterparty': 'Luce Esempio',
              'shared': true,
              'cents': 7840,
              'own_cents': 3920,
              'every_months': 2,
              'next_date': '2031-08-03',
              'manual': false,
              'charges': [
                {'date': '2031-06-03', 'cents': 7840, 'own_cents': 3920},
              ],
            },
          ],
          'recurring_choices' => [
            {'counterparty_key': 'palestra prova', 'recurring': false},
          ],
          'my_analysis' => numbers,
          'set_recurring' => null,
          final path => throw StateError(path),
        });

    test('reads the overview, which comes back from its snapshot', () async {
      final requests = <http.Request>[];
      final overview = await SupabaseAnalysisRepository(
        _client(requests, answers),
      ).readOverview(DateTime(2031, 6, 18, 9, 40));
      expect(overview.today, DateTime(2031, 6, 18));
      expect(overview.alone, isTrue);
      expect(overview.choices, {'palestra prova': false});
      expect(overview.isRecurring('Palestra  PROVA'), isFalse);
      expect(overview.isRecurring('luce esempio'), isTrue);
      expect(overview.installments.single.nextDate, DateTime(2031, 7, 5));
      expect(overview.recurring.single.everyMonths, 2);
      expect(overview.unclassified, 3);
      final recurring = requests.singleWhere(
        (request) => request.url.path.endsWith('my_recurring'),
      );
      expect(jsonDecode(recurring.body), {'today': '2031-06-18'});
      final json = overview.toJson();
      expect(
        AnalysisOverview.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, Object?>,
        ).toJson(),
        json,
      );
    });

    test('reads the numbers of a period, which come back from their '
        'snapshot', () async {
      final requests = <http.Request>[];
      final read = await SupabaseAnalysisRepository(_client(requests, answers))
          .readNumbers(
            DateTime(2031, 6),
            DateTime(2031, 6, 30),
            DateTime(2031, 6, 18, 9, 40),
          );
      expect(jsonDecode(requests.single.body), {
        'from_date': '2031-06-01',
        'to_date': '2031-06-30',
        'today': '2031-06-18',
      });
      expect(read.today, DateTime(2031, 6, 18));
      expect(read.whole.differenceCents, -900);
      expect(read.whole.months.last.month, DateTime(2031, 6));
      expect(read.whole.categories.single.name, 'Casa');
      expect(read.personal.yearDifferenceCents, 1000);
      expect(read.income.partial, isTrue);
      expect(read.income.members.single.lines.single.category, 'Stipendio');
      expect(read.leftCents, 190000);
      expect(
        AnalysisNumbers.fromJson(
          jsonDecode(jsonEncode(read.toJson())) as Map<String, Object?>,
        ).toJson(),
        read.toJson(),
      );
    });

    test(
      'saves whether a shop is recurring, or goes back to the rule',
      () async {
        final requests = <http.Request>[];
        final repository = SupabaseAnalysisRepository(
          _client(requests, answers),
        );
        await repository.setRecurring('Luce Esempio', recurring: false);
        await repository.setRecurring('Luce Esempio', recurring: null);
        expect(
          [for (final request in requests) jsonDecode(request.body)],
          [
            {'counterparty': 'Luce Esempio', 'recurring': false},
            {'counterparty': 'Luce Esempio', 'recurring': null},
          ],
        );
      },
    );
  });

  group('preferences', () {
    test('are read from the account and the device', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (request) async => _json(switch (request.url.pathSegments.last) {
          'user_settings' => [
            {
              'preferences': {'hub.labels': 'text'},
              'version': 3,
            },
          ],
          _ => [
            {
              'preferences': {'appearance.theme': 'dark'},
            },
          ],
        }),
      );
      final repository = SupabasePreferencesRepository(client);
      final account = await repository.readAccount(_userId);
      expect(account?.values, {'hub.labels': 'text'});
      expect(account?.version, 3);
      expect(await repository.readDevice(_deviceId), {
        'appearance.theme': 'dark',
      });
      expect(requests.first.url.queryParameters['user_id'], 'eq.$_userId');
      expect(requests.last.url.queryParameters['id'], 'eq.$_deviceId');
    });

    test('are written at the version read only', () async {
      for (final (rows, written) in const [
        (<Object?>[], false),
        (
          [
            {'version': 4},
          ],
          true,
        ),
      ]) {
        final requests = <http.Request>[];
        final client = _client(requests, (_) async => _json(rows));
        expect(
          await SupabasePreferencesRepository(client)
              .writeAccount(_userId, {'hub.labels': 'text'}, version: 3),
          written,
        );
        final request = requests.single;
        expect(request.method, 'PATCH');
        expect(request.url.queryParameters['version'], 'eq.3');
        expect(jsonDecode(request.body), {
          'preferences': {'hub.labels': 'text'},
        });
      }
    });
  });
}
