import 'package:flutter/foundation.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_link_flow.g.dart';

/// How long a link request lasts on the server: after it, the waiting of
/// H4 ends as `link_expired` (`docs/spec/conti.md`, H4.3).
const bankLinkTimeout = Duration(minutes: 30);

/// The bank link under way, for the whole app: the return link may come
/// when H4 is not on screen, or after Android closed the app.
@Riverpod(keepAlive: true)
BankLinkFlow bankLinkFlow(Ref ref) {
  final flow = BankLinkFlow();
  ref.onDispose(flow.dispose);
  return flow;
}

/// The steps of H4 that outlive the screen: the bank chosen and when the
/// browser opened (step 3), then the outcome (step 4).
class BankLinkFlow extends ChangeNotifier {
  /// The bank whose page is open in the browser; null before step 3.
  LinkableBank? get bank => _bank;
  LinkableBank? _bank;

  /// When the browser opened, on the device's clock.
  DateTime? get startedAt => _startedAt;
  DateTime? _startedAt;

  /// The outcome to show; null until it arrives.
  BankLinkOutcome? get outcome => _outcome;
  BankLinkOutcome? _outcome;

  /// The consent of the own connection to [bank] when the browser opened,
  /// if there was one: a renewal is done once it changes.
  OwnConnection? get previous => _previous;
  OwnConnection? _previous;

  /// Whether the browser is open on a bank and no outcome arrived.
  bool get waiting => _startedAt != null && _outcome == null;

  /// Step 3: the browser opened on [bank] at [now]; [previous] is the own
  /// connection to it, if any.
  void started(LinkableBank bank, DateTime now, {OwnConnection? previous}) {
    _bank = bank;
    _startedAt = now;
    _previous = previous;
    _outcome = null;
    notifyListeners();
  }

  /// The return link, or the check on the return to the foreground,
  /// brought [outcome]. It counts also without a link under way: Android
  /// may have closed the app meanwhile.
  void finish(BankLinkOutcome outcome) {
    _outcome = outcome;
    notifyListeners();
  }

  /// Back to step 1: "Annulla", "Fine", "Chiudi".
  void reset() {
    if (_bank == null && _startedAt == null && _outcome == null) return;
    _bank = null;
    _startedAt = null;
    _previous = null;
    _outcome = null;
    notifyListeners();
  }
}
