import 'package:homemade/features/settings/paypal_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// [PaypalRepository] on `profiles.paypal_me` and `paypal_emails`, under
/// the policies of the signed-in user.
class SupabasePaypalRepository implements PaypalRepository {
  const new(this._client);

  final SupabaseClient _client;

  /// Postgres code of a unique index violated.
  static const _uniqueViolation = '23505';

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw StateError('no signed-in user');
    return id;
  }

  @override
  Future<PaypalProfile> read() async {
    final userId = _userId;
    final (profile, rows) = await (
      _client
          .from('profiles')
          .select('paypal_me')
          .eq('id', userId)
          .maybeSingle()
          .retry(enabled: false),
      _client
          .from('paypal_emails')
          .select('id, email, source')
          .eq('user_id', userId)
          .order('email')
          .retry(enabled: false),
    ).wait;
    final emails = [
      for (final row in rows)
        if (row case {
          'id': final String id,
          'email': final String email,
          'source': final String source,
        })
          PaypalEmail(id: id, email: email, linked: source == 'linked_account'),
    ]..sort((a, b) => (a.linked ? 0 : 1).compareTo(b.linked ? 0 : 1));
    return (paypalMe: profile?['paypal_me'] as String?, emails: emails);
  }

  @override
  Future<void> setPaypalMe(String? name) async {
    await _client
        .from('profiles')
        .update({'paypal_me': name})
        .eq('id', _userId)
        .retry(enabled: false);
  }

  @override
  Future<PaypalEmailRefusal?> addEmail(String email) async {
    try {
      await _client
          .from('paypal_emails')
          .insert({'user_id': _userId, 'email': email, 'source': 'manual'})
          .retry(enabled: false);
      return null;
    } on PostgrestException catch (error) {
      if (error.code == _uniqueViolation) return PaypalEmailRefusal.taken;
      rethrow;
    }
  }

  @override
  Future<void> removeEmail(String id) async {
    await _client
        .from('paypal_emails')
        .delete()
        .eq('id', id)
        .eq('source', 'manual')
        .retry(enabled: false);
  }
}
