import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_logos.g.dart';

/// The logos of the banks, read once for the whole app.
@Riverpod(keepAlive: true)
BankLogos bankLogos(Ref ref) {
  final logos = BankLogos(ref.watch(bankLinkRepositoryProvider));
  ref.onDispose(logos.dispose);
  return logos;
}

/// The logos of the banks by name, from `eb-banks`: `bank_connections` has
/// none. Read at most once while the app runs, or taken from the list of H4.
class BankLogos extends ChangeNotifier {
  new(this._repository);

  final BankLinkRepository _repository;

  Map<String, Uri?>? _logos;
  Future<void>? _loading;

  /// The logo of the bank [name], or null: unknown, none, or not read yet.
  Uri? of(String name) => _logos?[name];

  /// Keeps the logos of [banks], as H4 read them.
  void remember(List<LinkableBank> banks) {
    _logos = {for (final bank in banks) bank.name: bank.logo};
    notifyListeners();
  }

  /// Reads the logos, unless they are known or on their way. A failure
  /// leaves the initials, and the next call tries again.
  void load() {
    if (_logos != null || _loading != null) return;
    _loading = _repository
        .listBanks()
        .then(remember)
        .catchError((Object error) {
          developer.log(
            'read logos failed: ${bankLinkErrorCode(error)}',
            name: 'banks',
          );
        })
        .whenComplete(() => _loading = null);
    unawaited(_loading);
  }
}
