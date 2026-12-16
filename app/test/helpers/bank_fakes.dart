import 'dart:async';

import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/key_file.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// An error of an Edge Function with [code], as `functions.invoke` throws
/// it.
FunctionException functionError(String code, {int status = 400}) =>
    FunctionException(status: status, details: {'error': code});

/// No answer from an Edge Function.
const noAnswer = FunctionsFetchException();

/// An invented bank, with a consent of 180 days.
LinkableBank testBank(String name, {String country = 'IT'}) => LinkableBank(
  name: name,
  country: country,
  maximumConsentValidity: const Duration(days: 180),
);

/// [BankLinkRepository] in memory, with invented banks and no own
/// connection or application.
class FakeBankLinkRepository implements BankLinkRepository {
  new({
    List<LinkableBank>? banks,
    List<OwnConnection>? connections,
    this.credentials,
    DateTime? memberStartDate,
  }) : banks = banks ?? [testBank('Banca Alfa'), testBank('Banca Beta')],
       connections = connections ?? [],
       memberStartDate = memberStartDate ?? DateTime(2000);

  List<LinkableBank> banks;
  List<OwnConnection> connections;
  EbCredentials? credentials;
  DateTime memberStartDate;

  /// When set, the method with that name throws it.
  final errors = <String, Exception>{};

  /// When set, [listBanks] waits for it.
  Completer<void>? banksGate;

  /// The keys and the ids received by [saveCredentials].
  final savedKeys = <String>[];
  final savedAppIds = <String>[];

  /// What [saveCredentials] returns.
  int connectionsStopped = 0;

  int deletes = 0;

  /// The banks [startLink] was asked for.
  final started = <LinkableBank>[];

  /// The address [startLink] returns.
  Uri bankUrl = Uri.parse('https://banca.example/auth');

  void _maybeThrow(String method) {
    final error = errors[method];
    if (error != null) throw error;
  }

  @override
  Future<AccountsOverview> readOverview() async {
    _maybeThrow('readOverview');
    return AccountsOverview(
      connections: List.of(connections),
      credentials: credentials,
      memberStartDate: memberStartDate,
    );
  }

  @override
  Future<EbCredentials?> readCredentials() async {
    _maybeThrow('readCredentials');
    return credentials;
  }

  @override
  Future<int> saveCredentials({
    required String appId,
    required String privateKey,
  }) async {
    _maybeThrow('saveCredentials');
    savedAppIds.add(appId);
    savedKeys.add(privateKey);
    credentials = EbCredentials(appId: appId, updatedAt: DateTime(2031, 3, 5));
    return connectionsStopped;
  }

  @override
  Future<bool> deleteCredentials() async {
    _maybeThrow('deleteCredentials');
    deletes++;
    final had = credentials != null;
    credentials = null;
    return had;
  }

  /// How many times [listBanks] was asked.
  int bankLists = 0;

  @override
  Future<List<LinkableBank>> listBanks() async {
    bankLists++;
    await banksGate?.future;
    _maybeThrow('listBanks');
    return List.of(banks);
  }

  @override
  Future<Uri> startLink(LinkableBank bank) async {
    _maybeThrow('startLink');
    started.add(bank);
    return bankUrl;
  }
}

/// A PEM block of [kind] with [body], built apart so that no scanner of
/// secrets takes a test for a real key.
String pemOf(String kind, String body) =>
    '-----BEGIN $kind KEY-----\n$body\n-----END $kind KEY-----\n';

/// An invented private key, not a real one.
final String testPem = pemOf(
  'PRI'
      'VATE',
  'AAAAfinta',
);

/// A picker that gives [key], or throws [KeyFileRejected] with [rejected].
KeyFilePicker fakeKeyPicker({PickedKey? key, bool rejected = false}) =>
    () async {
      if (rejected) throw const KeyFileRejected();
      return key ?? PickedKey(fileName: 'chiave.pem', pem: testPem);
    };
