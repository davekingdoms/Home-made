import 'package:homemade/features/finance/cache/finance_database.dart';

/// The default name of every PayPal account (`docs/spec/schema.md`,
/// section 4).
const paypalName = 'PayPal';

/// The name shown of the account [id], wherever an account appears (row,
/// E1, E6, the chip Conti, the transfers, E5): its `display_name`, except
/// a PayPal account with the default name "PayPal" when the owner has more
/// than one PayPal account not archived: "PayPal (email)". A name chosen by
/// the user always wins. Null when [accounts] does not have it.
String? accountName(Map<String, CachedAccount> accounts, String? id) {
  final account = accounts[id];
  if (account == null) return null;
  return accountLabel(accounts.values, account);
}

/// The name shown of [account], among the own [accounts].
String accountLabel(Iterable<CachedAccount> accounts, CachedAccount account) {
  final email = account.identifier;
  if (account.kind != 'paypal' ||
      account.displayName != paypalName ||
      email == null) {
    return account.displayName;
  }
  final paypals = accounts
      .where((other) => other.kind == 'paypal' && !other.archived)
      .length;
  return paypals > 1 ? '$paypalName ($email)' : account.displayName;
}
