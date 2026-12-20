import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'paypal_repository.g.dart';

/// A PayPal email of the account (`paypal_emails`): from the PayPal account
/// linked, or added by hand.
@immutable
class PaypalEmail {
  const new({required this.id, required this.email, required this.linked});

  final String id;

  /// In lower case, as saved.
  final String email;

  /// "Dal conto collegato": it does not go while the account is linked.
  final bool linked;
}

/// What I13 shows of the account: the PayPal.Me name and the emails.
typedef PaypalProfile = ({String? paypalMe, List<PaypalEmail> emails});

/// Why an email was not added.
enum PaypalEmailRefusal {
  /// "Questa email è già usata da un altro membro della casa.": the email
  /// is unique (`docs/spec/schema.md`, `paypal_emails`).
  taken,
}

/// The PayPal.Me name and the PayPal emails of the signed-in user (I13).
/// Every call throws when Supabase cannot be reached or answers with an
/// error.
abstract interface class PaypalRepository {
  /// The PayPal.Me name (null without one) and the emails, the linked ones
  /// first.
  Future<PaypalProfile> read();

  /// Saves [name] as PayPal.Me; null removes it.
  Future<void> setPaypalMe(String? name);

  /// Adds [email] by hand; a refusal when another account has it.
  Future<PaypalEmailRefusal?> addEmail(String email);

  /// Removes the email [id] added by hand.
  Future<void> removeEmail(String id);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
PaypalRepository paypalRepository(Ref ref) =>
    throw StateError('paypalRepositoryProvider must be overridden at startup');

/// Whether [name] can be a PayPal.Me name: letters and digits only, 20 at
/// most (the rules of PayPal.Me, and `profiles_paypal_me_format`).
bool validPaypalMe(String name) =>
    RegExp(r'^[A-Za-z0-9]{1,20}$').hasMatch(name);

/// A simple check of an email: one "@", something before it, a dot after
/// it, no spaces.
bool validEmail(String email) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
