import 'package:flutter/foundation.dart';
import 'package:homemade/core/config/app_config.dart';
import 'package:homemade/core/config/app_flavor.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_link_return.g.dart';

/// The return links of the bank link of this build: its Pages site and its
/// flavor.
@Riverpod(keepAlive: true)
BankLinkReturns bankLinkReturns(Ref ref) => BankLinkReturns(
  pagesBaseUrl: ref.watch(appConfigProvider).pagesBaseUrl,
  flavor: AppFlavor.current,
);

/// Path of Collega banca (H4), where the return link leads.
const bankLinkPath = '/finance/accounts/link';

/// Path of the Enable Banking application (H6).
const credentialsPath = '/finance/accounts/credentials';

/// How a bank link ended, as the return page hands it to the app
/// (`docs/spec/conti.md`, H4.5).
enum BankLinkOutcomeKind {
  /// `esito=ok`.
  linked,

  /// `esito=annullato`.
  cancelled,

  /// `esito=errore`.
  failed,

  /// A missing, unknown or malformed outcome.
  unknown,
}

/// Codes of the return page that the app knows.
const bankLinkReturnCodes = {
  'link_cancelled',
  'link_expired',
  'link_rejected',
  'link_no_accounts',
  'link_failed',
};

/// The outcome of a bank link: its kind and, unless it went well, its code.
@immutable
class BankLinkOutcome {
  const new(this.kind, {this.code});

  /// No outcome could be read.
  static const unknown = BankLinkOutcome(BankLinkOutcomeKind.unknown);

  final BankLinkOutcomeKind kind;

  /// One of [bankLinkReturnCodes], or null.
  final String? code;

  @override
  bool operator ==(Object other) =>
      other is BankLinkOutcome && other.kind == kind && other.code == code;

  @override
  int get hashCode => Object.hash(kind, code);

  @override
  String toString() => 'BankLinkOutcome(${kind.name}, $code)';
}

/// The return links of the bank link (`docs/spec/navigazione.md`, section
/// 2): the button of the return page on Pages opens the app of its flavor
/// on `/bank-link/app/` (`prod`) or `/dev/bank-link/app/` (`dev`), with
/// `esito` and `codice` only.
class BankLinkReturns {
  const new({required this.pagesBaseUrl, required this.flavor});

  /// Address of the Pages site, without the final `/` (`PAGES_BASE_URL`).
  final String pagesBaseUrl;

  /// Flavor of the build; null, as in the tests, is the real app.
  final String? flavor;

  /// Path of the return of [flavor], without the final `/`.
  String get path =>
      flavor == AppFlavor.dev ? '/dev/bank-link/app' : '/bank-link/app';

  /// Whether [uri] is the return path, as the link brings it to the router:
  /// the whole address, with or without the final `/`, or its path only.
  bool matches(Uri uri) {
    if (uri.hasScheme || uri.hasAuthority) {
      final base = Uri.tryParse(pagesBaseUrl);
      if (base == null || uri.scheme != 'https' || uri.host != base.host) {
        return false;
      }
    }
    return uri.path == path || uri.path == '$path/';
  }

  /// The outcome in the query of [uri], read strictly: at most `esito` and
  /// `codice`, once each, with values the app knows; anything else is
  /// [BankLinkOutcome.unknown].
  BankLinkOutcome read(Uri uri) {
    final params = uri.queryParametersAll;
    if (params.keys.any((key) => key != 'esito' && key != 'codice')) {
      return BankLinkOutcome.unknown;
    }
    if (params.values.any((values) => values.length != 1)) {
      return BankLinkOutcome.unknown;
    }
    final outcome = params['esito']?.single;
    final code = params['codice']?.single;
    if (code != null && !bankLinkReturnCodes.contains(code)) {
      return BankLinkOutcome.unknown;
    }
    return switch ((outcome, code)) {
      ('ok', null) => const BankLinkOutcome(BankLinkOutcomeKind.linked),
      ('annullato', 'link_cancelled' || null) => const BankLinkOutcome(
        BankLinkOutcomeKind.cancelled,
        code: 'link_cancelled',
      ),
      ('errore', final String code) when code != 'link_cancelled' =>
        BankLinkOutcome(BankLinkOutcomeKind.failed, code: code),
      // The page drops a code it does not know.
      ('errore', null) => const BankLinkOutcome(BankLinkOutcomeKind.failed),
      _ => BankLinkOutcome.unknown,
    };
  }
}
