import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/features/finance/accounts/account_name.dart';
import 'package:homemade/features/finance/cache/finance_controller.dart';
import 'package:homemade/features/finance/cache/finance_database.dart';
import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/detail/detail_actions.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/settings/paypal_identity.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// "Non impostato": a PayPal account without a funding account.
const notSet = 'Non impostato';

/// The note of I13 under the accounts.
const paypalFundingNote =
    'Gli addebiti di quel conto verso PayPal diventano giroconti verso '
    'questo PayPal. Vale dalla prossima sincronizzazione, anche per gli '
    'addebiti degli ultimi 45 giorni ancora da classificare.';

/// PayPal (I13): the PayPal.Me name and the PayPal emails
/// ([PaypalIdentitySection]), then for each PayPal account not archived
/// "Addebiti su" with the bank or card account that funds it
/// (`accounts.funding_account_id`), saved at once, only with the network.
class PaypalSettingsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PaypalSettingsScreen> createState() =>
      _PaypalSettingsScreenState();
}

class _PaypalSettingsScreenState extends ConsumerState<PaypalSettingsScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(financeControllerProvider.notifier).refresh());
  }

  Future<void> _choose(CachedAccount paypal) async {
    setState(() => _saving = true);
    await chooseFundingAccount(context, ref, paypal.id);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final finance = ref.watch(financeControllerProvider);
    final snapshot = finance.snapshot;
    final offline =
        !finance.reachable || finance.freshness == FinanceFreshness.offline;
    final accounts = snapshot?.accounts ?? const <String, CachedAccount>{};
    String name(CachedAccount account) =>
        accountLabel(accounts.values, account);
    final paypals = [
      for (final account in accounts.values)
        if (account.kind == 'paypal' && !account.archived) account,
    ]..sort((a, b) => name(a).compareTo(name(b)));
    return SettingsPage(
      title: screenByCode('I13').label,
      children: [
        PaypalIdentitySection(offline: offline),
        if (snapshot == null)
          const Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (paypals.isEmpty)
          const SettingsNote('Nessun PayPal collegato.')
        else ...[
          for (final paypal in paypals) ...[
            SettingsGroupTitle(name(paypal)),
            EntryGroup(
              children: [
                DetailEntry(
                  icon: Symbols.account_balance_rounded,
                  title: 'Addebiti su',
                  value:
                      accountName(accounts, paypal.fundingAccountId) ?? notSet,
                  disabledNote: offline ? needsConnection : null,
                  onTap: offline || _saving
                      ? null
                      : () => unawaited(_choose(paypal)),
                ),
              ],
            ),
          ],
          const SettingsNote(paypalFundingNote),
        ],
      ],
    );
  }
}

/// "Addebiti su" of the PayPal account [paypalId] (I13, H2): the sheet
/// with the own bank and card accounts not archived, then the choice saved
/// at once, only with the network, and a snackbar.
Future<void> chooseFundingAccount(
  BuildContext context,
  WidgetRef ref,
  String paypalId,
) async {
  final accounts =
      ref.read(financeControllerProvider).snapshot?.accounts ??
      const <String, CachedAccount>{};
  final paypal = accounts[paypalId];
  if (paypal == null) return;
  String name(CachedAccount account) => accountLabel(accounts.values, account);
  final funding = [
    for (final account in accounts.values)
      if ((account.kind == 'bank' || account.kind == 'card') &&
          !account.archived)
        account,
  ]..sort((a, b) => name(a).compareTo(name(b)));
  final messenger = ScaffoldMessenger.of(context);
  final chosen = await showDetailSheet<_Choice>(
    context,
    (context) => _FundingSheet(
      title: name(paypal),
      options: [
        for (final account in funding) (id: account.id, name: name(account)),
      ],
      selected: paypal.fundingAccountId,
    ),
  );
  if (chosen == null || chosen.id == paypal.fundingAccountId) return;
  final outcome = await ref
      .read(financeControllerProvider.notifier)
      .direct<OpResult>(
        lineIds: const {},
        call: (_) => ref
            .read(classificationRemoteProvider)
            .setFundingAccount(
              accountId: paypal.id,
              fundingAccountId: chosen.id,
            ),
        outcome: (result) => result,
      );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(directMessage(outcome, done: 'Salvato')),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// A funding account chosen, or none ("Non impostato").
typedef _Choice = ({String? id});

/// The choice of the funding account: the own bank and card accounts not
/// archived, and "Non impostato".
class _FundingSheet extends StatelessWidget {
  const new({
    required this.title,
    required this.options,
    required this.selected,
  });

  final String title;
  final List<({String id, String name})> options;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    Widget option(String? id, String name) {
      final on = id == selected;
      return Semantics(
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: ListTile(
          leading: Icon(
            on
                ? Symbols.radio_button_checked_rounded
                : Symbols.radio_button_unchecked_rounded,
          ),
          title: Text(name),
          onTap: () => Navigator.of(context).pop<_Choice>((id: id)),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: SheetTitle('Addebiti su', subtitle: title),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final account in options) option(account.id, account.name),
            option(null, notSet),
          ],
        ),
      ),
    );
  }
}
