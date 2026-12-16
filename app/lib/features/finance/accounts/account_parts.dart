import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/accounts/account_name.dart'
    show paypalName;
import 'package:homemade/features/finance/accounts/account_notes.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_status.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of H1 and H2 (`docs/spec/conti.md`).
const excludedLabel = 'Escluso dal totale';
const notUpdatedLabel = 'Non aggiornato';
const noBalance = '—';
const cashName = 'Contanti';
const openingMissingText = 'Saldo iniziale non indicato';
const updatingText = 'Aggiornamento in corso…';

/// The months as the app writes them.
const _months = [
  'gen',
  'feb',
  'mar',
  'apr',
  'mag',
  'giu',
  'lug',
  'ago',
  'set',
  'ott',
  'nov',
  'dic',
];

/// "1° gen", "14 mag".
String dayMonth(DateTime date) =>
    '${date.day == 1 ? '1°' : '${date.day}'} ${_months[date.month - 1]}';

/// "14 mag 2031".
String dayMonthYear(DateTime date) => '${dayMonth(date)} ${date.year}';

/// "13:10".
String clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

/// The name shown of [account] among the own [accounts]: a PayPal account
/// with the default name is "PayPal (email)" when there are more PayPal
/// accounts not archived.
String ownAccountName(List<OwnAccount> accounts, OwnAccount account) {
  if (account.kind == 'cash') return cashName;
  final email = account.identifier;
  if (account.kind != 'paypal' || account.name != paypalName || email == null) {
    return account.name;
  }
  final paypals = accounts
      .where((other) => other.kind == 'paypal' && !other.archived)
      .length;
  return paypals > 1 ? '$paypalName ($email)' : account.name;
}

/// The kind of [account]: "Conto corrente", "Carta di credito", "PayPal",
/// "Contanti", or the type of a manual account.
String accountKindText(OwnAccount account) => switch (account.kind) {
  'bank' => 'Conto corrente',
  'card' => 'Carta di credito',
  'paypal' => 'PayPal',
  'cash' => cashName,
  _ => ManualAccountType.of(account.cashAccountType)?.label ?? 'Altro',
};

/// The last four characters of the identifier: "…1234"; null without one
/// or for an email.
String? lastDigits(OwnAccount account) {
  final identifier = account.identifier?.replaceAll(' ', '');
  if (identifier == null || identifier.contains('@')) return null;
  if (identifier.length < 4) return null;
  return '…${identifier.substring(identifier.length - 4)}';
}

/// The subtitle of a row of H1: "Conto corrente · …1234", "PayPal".
String accountSubtitle(OwnAccount account) => [
  accountKindText(account),
  if (account.kind != 'paypal') ?lastDigits(account),
].join(' · ');

/// The balance shown: "1.234,56 €", or "—" without a balance in EUR.
String balanceText(OwnAccount account) => account.balance == null
    ? noBalance
    : Money(account.balance!.cents).format();

/// The other currencies of a PayPal account not at zero: "Anche 12,40 USD
/// · 3,00 GBP"; null without them.
String? otherCurrenciesText(OwnAccount account) {
  final others = currencyBalances(account)
      .where((balance) => balance.currency != 'EUR' && balance.cents != 0)
      .toList();
  if (others.isEmpty) return null;
  final texts = [
    for (final balance in others)
      Money(balance.cents, currency: balance.currency).format(),
  ];
  return 'Anche ${texts.join(' · ')}';
}

/// One balance for each currency, by the default rule: EUR first, then by
/// code.
List<AccountBalance> currencyBalances(OwnAccount account) {
  final byCurrency = <String, List<AccountBalance>>{};
  for (final balance in account.balances) {
    (byCurrency[balance.currency] ??= []).add(balance);
  }
  final currencies = byCurrency.keys.toList()
    ..sort((a, b) {
      if (a == 'EUR') return -1;
      if (b == 'EUR') return 1;
      return a.compareTo(b);
    });
  return [
    for (final currency in currencies)
      if (defaultBalanceType(byCurrency[currency]!.map((b) => b.type))
          case final type?)
        byCurrency[currency]!.firstWhere((balance) => balance.type == type),
  ];
}

/// Whether the row of [account] says "Non aggiornato": its bank has a
/// problem, or its last sync did not go well. Cash and manual accounts
/// never.
bool isNotUpdated(OwnAccount account, BankStatus? status) {
  if (!account.fromBank || account.archived) return false;
  final kind = status?.kind;
  if (kind == BankStatusKind.syncFailed ||
      kind == BankStatusKind.consentOver ||
      kind == BankStatusKind.credentials) {
    return true;
  }
  return account.lastRunOk == false;
}

/// A small label of a row: "Escluso dal totale", "Non aggiornato".
class AccountLabel extends StatelessWidget {
  const new({required this.icon, required this.text, this.color, super.key});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = this.color ?? theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xxs,
      children: [
        Icon(icon, size: 14, color: color),
        Flexible(
          child: Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// A note of `sync_runs` (H1.4): `info` 16 and the text.
class SyncNote extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Symbols.info_rounded, size: 16, color: color),
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
