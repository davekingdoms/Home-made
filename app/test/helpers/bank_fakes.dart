import 'dart:async';

import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/key_file.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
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

  /// Every own account; null for the accounts of [connections] and an
  /// empty cash account.
  List<OwnAccount>? accounts;

  /// `my_accounts_total()`; null for the sum of the accounts.
  int? total;
  bool otherMembers = false;
  Map<String, List<String>> connectionNotes = {};

  /// The accounts with their changes.
  List<OwnAccount> get allAccounts => accounts ??= [
    for (final connection in connections)
      for (final account in connection.accounts)
        OwnAccount(
          id: account.id,
          kind: account.kind,
          name: account.name,
          version: 1,
          connectionId: connection.id,
        ),
    const OwnAccount(
      id: 'cash',
      kind: 'cash',
      name: 'Contanti',
      version: 1,
      balance: AccountBalance(currency: 'EUR', type: '', cents: 0),
    ),
  ];

  @override
  Future<AccountsOverview> readOverview() async {
    _maybeThrow('readOverview');
    final all = allAccounts;
    return AccountsOverview(
      connections: List.of(connections),
      credentials: credentials,
      memberStartDate: memberStartDate,
      accounts: List.of(all),
      total:
          total ??
          all
              .where((a) => !a.archived && !a.excludedFromTotal)
              .fold(0, (sum, a) => sum + (a.balance?.cents ?? 0)),
      otherMembers: otherMembers,
      connectionNotes: connectionNotes,
    );
  }

  /// The connections asked to sync, in order.
  final syncs = <String>[];

  /// The run of each connection, by its id; `ok` for the others.
  final runs = <String, SyncRunState>{};

  /// Connections whose sync is already running.
  final skipped = <String>{};

  @override
  Future<List<({String id, String bankName})>> readActiveConnections() async {
    _maybeThrow('readActiveConnections');
    return [
      for (final connection in connections)
        if (connection.status == 'active')
          (id: connection.id, bankName: connection.bankName),
    ];
  }

  @override
  Future<SyncStart> startSync(String connectionId) async {
    _maybeThrow('startSync');
    syncs.add(connectionId);
    return (
      runId: 'run-$connectionId',
      skipped: skipped.contains(connectionId),
    );
  }

  @override
  Future<SyncRunState> readSyncRun(String runId) async {
    _maybeThrow('readSyncRun');
    return runs[runId.substring('run-'.length)] ??
        const SyncRunState(status: 'ok');
  }

  /// The changes asked, in order.
  final changes = <(String, AccountChange)>[];

  /// The accounts deleted, with the version sent.
  final deletedAccounts = <(String, int)>[];

  /// What [deleteManualAccount] answers instead of deleting.
  OpResult? deleteAnswer;

  @override
  Future<OpResult> deleteManualAccount(
    String id, {
    required int version,
  }) async {
    _maybeThrow('deleteManualAccount');
    deletedAccounts.add((id, version));
    if (deleteAnswer case final answer?) return answer;
    accounts = [
      for (final account in allAccounts)
        if (account.id != id) account,
    ];
    return const OpResult(status: 'ok', version: 2);
  }

  @override
  Future<void> updateAccount(String id, AccountChange change) async {
    _maybeThrow('updateAccount');
    changes.add((id, change));
    final all = allAccounts;
    final index = all.indexWhere((account) => account.id == id);
    if (index < 0) return;
    final old = all[index];
    all[index] = OwnAccount(
      id: old.id,
      kind: old.kind,
      name: change.name ?? old.name,
      version: old.version + 1,
      connectionId: old.connectionId,
      identifier: old.identifier,
      cashAccountType: old.cashAccountType,
      currency: old.currency,
      preferredBalanceType: change.defaultBalanceType
          ? null
          : change.preferredBalanceType ?? old.preferredBalanceType,
      excludedFromTotal: change.excludedFromTotal ?? old.excludedFromTotal,
      openingBalanceCents:
          change.openingBalanceCents ?? old.openingBalanceCents,
      archived: change.archived ?? old.archived,
      archivedByServer: old.archivedByServer,
      balance: old.balance,
      balances: old.balances,
      lastRunOk: old.lastRunOk,
      notes: old.notes,
    );
  }

  @override
  Future<String> createManualAccount({
    required String name,
    required ManualAccountType type,
    int? openingBalanceCents,
  }) async {
    _maybeThrow('createManualAccount');
    final id = 'manual-${allAccounts.length}';
    allAccounts.add(
      OwnAccount(
        id: id,
        kind: 'manual',
        name: name,
        version: 1,
        cashAccountType: type.code,
        openingBalanceCents: openingBalanceCents,
        balance: AccountBalance(
          currency: 'EUR',
          type: '',
          cents: openingBalanceCents ?? 0,
        ),
      ),
    );
    return id;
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
