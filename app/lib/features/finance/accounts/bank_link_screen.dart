import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/links/link_opener.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/design/cookie.dart';
import 'package:homemade/features/finance/accounts/bank_link_flow.dart';
import 'package:homemade/features/finance/accounts/bank_link_repository.dart';
import 'package:homemade/features/finance/accounts/bank_link_return.dart';
import 'package:homemade/features/finance/accounts/bank_logos.dart';
import 'package:homemade/features/finance/accounts/credentials_screen.dart'
    show enableBankingDownMessage, needsConnectionMessage, retryLabel;
import 'package:homemade/features/finance/detail/detail_parts.dart'
    show showDetailSheet;
import 'package:homemade/features/finance/detail/kind_sheet.dart'
    show formatShortDate;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/app_button_styles.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Texts of step 1.
const bankLinkTitle = 'Collega banca';
const searchBankLabel = 'Cerca la tua banca';
const alreadyLinkedNote = 'Già collegata: rinnova o aggiungi conti';
const noBankFoundMessage = 'Nessuna banca con questo nome.';
String allBanksLabel(int count) => 'Tutte le banche · $count';

/// The banks shown first, before "Tutte le banche": the most used in Italy,
/// matched by these words in the name Enable Banking gives. One that Enable
/// Banking does not list just does not show.
const mainBankKeys = [
  'intesa sanpaolo',
  'unicredit',
  'banco bpm',
  'bper',
  'credit agricole',
  'monte dei paschi',
  'bnl',
  'poste',
  'fineco',
  'mediolanum',
  'ing',
  'n26',
  'revolut',
];

/// Whether [bank] is one of [mainBankKeys]: every key matches whole words of
/// the name, without accents and case.
bool isMainBank(LinkableBank bank) {
  final name = ' ${_plain(bank.name)} ';
  return mainBankKeys.any((key) => name.contains(' $key '));
}

String _plain(String text) {
  const accents = {
    'à': 'a',
    'á': 'a',
    'è': 'e',
    'é': 'e',
    'ì': 'i',
    'ò': 'o',
    'ó': 'o',
    'ù': 'u',
  };
  final lower = text.toLowerCase();
  final buffer = StringBuffer();
  for (final char in lower.split('')) {
    final plain = accents[char] ?? char;
    buffer.write(RegExp('[a-z0-9]').hasMatch(plain) ? plain : ' ');
  }
  return buffer.toString().replaceAll(RegExp(' +'), ' ').trim();
}

const readBanksFailedMessage = "Non riesco a leggere l'elenco delle banche.";

/// Texts of step 2.
String linkSheetTitle(String bank) => 'Collega $bank';
String browserStepText(String bank) =>
    'Si apre il browser sul sito di $bank. Accedi e scegli i conti da '
    'collegare.';
const twiceStepText =
    'Alcune banche chiedono di accedere due volte di fila: se dopo il primo '
    'accesso ricompare la pagina iniziale, completa anche il secondo.';
const sameBrowserStepText =
    'Finisci tutto nello stesso browser, entro 30 minuti.';
String consentStepText(DateTime until) =>
    'Il consenso dura fino al ${formatShortDate(until)} ${until.year}; '
    'ti avvisiamo prima della scadenza.';
const enabledAccountsNote =
    'I conti vanno prima abilitati nella tua applicazione Enable Banking.';
const openBankLabel = 'Apri la banca';

/// Texts of the errors of `eb-link-start`.
const bankNotFoundMessage = "Banca non trovata: aggiorna l'elenco.";
const memberNotEligibleMessage = 'Non puoi collegare banche da questo account.';

/// Texts of step 3.
const waitingTitle = 'Completa il collegamento nel browser';
const waitingText = 'Quando hai finito torni qui da solo.';
const cancelWaitingLabel = 'Annulla';

/// Texts of step 4.
String linkedTitle(String? bank) =>
    bank == null ? 'Banca collegata' : '$bank collegata';
const movementsSoonText = 'I movimenti arrivano tra poco.';
const paypalTransfersText =
    'Gli addebiti verso PayPal sulle tue banche diventano giroconti: la '
    'spesa è il pagamento PayPal.';
const paypalEmailText = 'La tua email PayPal riconosce i conguagli.';
const doneLabel = 'Fine';
const closeLabel = 'Chiudi';
String codeText(String code) => 'Codice: $code';

/// Title and text of an outcome that is not a success (H4.5).
({String title, String text}) outcomeTexts(BankLinkOutcome outcome) =>
    switch (outcome.code) {
      _ when outcome.kind == BankLinkOutcomeKind.unknown => (
        title: 'Esito non disponibile',
        text: 'Controlla qui in Conti se la banca risulta collegata.',
      ),
      'link_cancelled' => (
        title: 'Collegamento annullato',
        text: "Non hai autorizzato l'accesso: nessun conto collegato.",
      ),
      'link_expired' => (
        title: 'Collegamento scaduto',
        text:
            'Il collegamento vale 30 minuti e una volta sola. Riprova e '
            'completa tutto nello stesso browser.',
      ),
      'link_rejected' => (
        title: "La banca non ha dato l'accesso",
        text: 'Nessun conto collegato. Riprova più tardi.',
      ),
      'link_no_accounts' => (
        title: 'Nessun conto autorizzato',
        text:
            'La banca non ha restituito conti. Controlla che siano abilitati '
            'nella tua applicazione Enable Banking, poi riprova.',
      ),
      _ => (
        title: 'Collegamento non completato',
        text:
            'Qualcosa non ha funzionato al ritorno dalla banca. Riprova tra '
            'qualche minuto.',
      ),
    };

/// The text of an error of `eb-link-start` or `eb-banks`, apart from the
/// credentials, which open H6.
String linkErrorText(BankLinkError error) => switch (error) {
  BankLinkError.bankNotFound => bankNotFoundMessage,
  BankLinkError.memberNotEligible => memberNotEligibleMessage,
  BankLinkError.connection => needsConnectionMessage,
  _ => enableBankingDownMessage,
};

/// Collega banca (H4, `docs/spec/conti.md`): the banks of Italy (step 1),
/// the sheet before the browser (step 2), the waiting (step 3) and the
/// outcome (step 4), which the return link or the check on the return to
/// the foreground brings ([BankLinkFlow]).
///
/// With [renewConnectionId] (`?connection=<id>`, "Rinnova" of H1) it opens
/// on step 2 with the bank of that connection.
class BankLinkScreen extends ConsumerStatefulWidget {
  const new({this.renewConnectionId, super.key});

  final String? renewConnectionId;

  @override
  ConsumerState<BankLinkScreen> createState() => _BankLinkScreenState();
}

class _BankLinkScreenState extends ConsumerState<BankLinkScreen>
    with WidgetsBindingObserver {
  final _search = TextEditingController();

  List<LinkableBank>? _banks;
  bool _banksFailed = false;
  BankLinkError? _banksError;

  /// The own connections, for "Già collegata", the renewal and the outcome.
  AccountsOverview? _overview;

  bool _starting = false;

  /// "Tutte le banche": the whole list, not only the main ones.
  bool _allBanks = false;

  late final BankLinkFlow _flow = ref.read(bankLinkFlowProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _flow.addListener(_flowChanged);
    _search.addListener(() => setState(() {}));
    if (_flow.outcome?.kind == BankLinkOutcomeKind.linked) {
      unawaited(_readOverview());
    }
    if (!_flow.waiting && _flow.outcome == null) unawaited(_loadBanks());
    // Back from the browser while the app was closed: check now.
    if (_flow.waiting) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flow.removeListener(_flowChanged);
    _search.dispose();
    super.dispose();
  }

  DateTime _now() => ref.read(wallClockProvider)();

  void _flowChanged() {
    if (!mounted) return;
    setState(() {});
    if (_flow.outcome?.kind == BankLinkOutcomeKind.linked) {
      unawaited(_readOverview());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _flow.waiting) {
      unawaited(_check());
    }
  }

  /// Back in the foreground without the return link: a connection of the
  /// bank made active after the start means it went well; past
  /// [bankLinkTimeout], the request has expired.
  Future<void> _check() async {
    final bank = _flow.bank;
    final startedAt = _flow.startedAt;
    if (bank == null || startedAt == null) return;
    try {
      final overview = await ref
          .read(bankLinkRepositoryProvider)
          .readOverview();
      if (!mounted || !_flow.waiting) return;
      _overview = overview;
      // The clocks of the device and of the server may differ a little.
      final since = startedAt.subtract(const Duration(minutes: 2));
      final previous = _flow.previous;
      final linked = overview.connections.any(
        (connection) =>
            connection.bankName == bank.name &&
            connection.country == bank.country &&
            connection.status == 'active' &&
            connection.updatedAt.isAfter(since) &&
            // A connection already active counts once its consent changed:
            // a sync alone moves its row too.
            (previous?.id != connection.id ||
                previous?.status != 'active' ||
                previous?.validUntil != connection.validUntil),
      );
      if (linked) {
        _flow.finish(const BankLinkOutcome(BankLinkOutcomeKind.linked));
        return;
      }
    } on Object catch (error) {
      developer.log(
        'check link failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
    }
    if (_now().difference(startedAt) >= bankLinkTimeout && _flow.waiting) {
      _flow.finish(
        const BankLinkOutcome(BankLinkOutcomeKind.failed, code: 'link_expired'),
      );
    }
  }

  Future<void> _readOverview() async {
    try {
      final overview = await ref
          .read(bankLinkRepositoryProvider)
          .readOverview();
      if (mounted) setState(() => _overview = overview);
    } on Object catch (error) {
      developer.log(
        'read accounts failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
    }
  }

  Future<void> _loadBanks() async {
    setState(() {
      _banksFailed = false;
      _banksError = null;
    });
    final repository = ref.read(bankLinkRepositoryProvider);
    try {
      final results = await Future.wait<Object?>([
        repository.listBanks(),
        repository.readOverview(),
      ]);
      if (!mounted) return;
      final [banks, overview] = results;
      ref.read(bankLogosProvider).remember(banks! as List<LinkableBank>);
      setState(() {
        _banks = banks as List<LinkableBank>;
        _overview = overview! as AccountsOverview;
      });
      _openRenewal();
    } on Object catch (error) {
      final known = BankLinkError.of(error);
      developer.log(
        'read banks failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      if (known == BankLinkError.noCredentials ||
          known == BankLinkError.invalidCredentials) {
        await _openCredentials();
        return;
      }
      setState(() {
        _banksFailed = true;
        _banksError = known;
      });
    }
  }

  /// "Rinnova" of H1: step 2 with the bank of the connection.
  void _openRenewal() {
    final id = widget.renewConnectionId;
    if (id == null) return;
    final connection = _overview?.connections
        .where((connection) => connection.id == id)
        .firstOrNull;
    if (connection == null) return;
    final bank = _banks
        ?.where(
          (bank) =>
              bank.name == connection.bankName &&
              bank.country == connection.country,
        )
        .firstOrNull;
    if (bank == null) {
      _tell(bankNotFoundMessage);
      return;
    }
    unawaited(_openSheet(bank));
  }

  /// The application is missing or refused: H6, then the list again.
  Future<void> _openCredentials() async {
    final saved = await context.push<bool>(credentialsPath);
    if (!mounted) return;
    if (saved ?? false) {
      unawaited(_loadBanks());
    } else if (_banks == null) {
      setState(() {
        _banksFailed = true;
        _banksError = BankLinkError.noCredentials;
      });
    }
  }

  Future<void> _openSheet(LinkableBank bank) async {
    final open = await showDetailSheet<bool>(
      context,
      (context) => _BeforeOpeningSheet(
        bank: bank,
        consentUntil: _now().add(bank.maximumConsentValidity),
      ),
    );
    if ((open ?? false) && mounted) await _start(bank);
  }

  Future<void> _start(LinkableBank bank) async {
    setState(() => _starting = true);
    try {
      final url = await ref.read(bankLinkRepositoryProvider).startLink(bank);
      if (!mounted) return;
      final previous = _overview?.connections
          .where(
            (connection) =>
                connection.bankName == bank.name &&
                connection.country == bank.country,
          )
          .firstOrNull;
      _flow.started(bank, _now(), previous: previous);
      await ref.read(linkOpenerProvider)(url);
    } on Object catch (error) {
      final known = BankLinkError.of(error);
      developer.log(
        'start link failed: ${bankLinkErrorCode(error)}',
        name: 'banks',
      );
      if (!mounted) return;
      if (known == BankLinkError.noCredentials ||
          known == BankLinkError.invalidCredentials) {
        await _openCredentials();
      } else {
        _tell(linkErrorText(known));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _retry() {
    final bank = _flow.bank;
    _flow.reset();
    if (_banks == null) unawaited(_loadBanks());
    if (bank != null) unawaited(_openSheet(bank));
  }

  void _close() {
    _flow.reset();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/finance/accounts');
    }
  }

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final outcome = _flow.outcome;
    final Widget body;
    if (outcome != null) {
      body = outcome.kind == BankLinkOutcomeKind.linked
          ? _Linked(
              bankName: _flow.bank?.name,
              accounts: _linkedAccounts(),
              onDone: _close,
            )
          : _NotLinked(outcome: outcome, onRetry: _retry, onClose: _close);
    } else if (_flow.waiting) {
      body = _Waiting(
        onCancel: () {
          _flow.reset();
          if (_banks == null) unawaited(_loadBanks());
        },
      );
    } else {
      body = _BankList(
        banks: _banks,
        failed: _banksFailed,
        error: _banksError,
        busy: _starting,
        search: _search,
        showAll: _allBanks,
        onShowAll: () => setState(() => _allBanks = true),
        linkedNames: {
          for (final connection in _overview?.connections ?? <OwnConnection>[])
            if (connection.status != 'pending') connection.bankName,
        },
        onRetry: () {
          if (_banksError == BankLinkError.noCredentials ||
              _banksError == BankLinkError.invalidCredentials) {
            unawaited(_openCredentials());
          } else {
            unawaited(_loadBanks());
          }
        },
        onBank: (bank) => unawaited(_openSheet(bank)),
      );
    }
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_flow.waiting) _flow.reset();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text(bankLinkTitle)),
        body: SafeArea(top: false, child: body),
      ),
    );
  }

  /// The accounts of the bank just linked: its connection, or the one
  /// updated last when the app does not know the bank (closed meanwhile).
  List<LinkedAccount>? _linkedAccounts() {
    final overview = _overview;
    if (overview == null) return null;
    final name = _flow.bank?.name;
    final connections = [
      for (final connection in overview.connections)
        if (connection.status == 'active' &&
            (name == null || connection.bankName == name))
          connection,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return connections.firstOrNull?.accounts ?? const [];
  }
}

class _BankList extends StatelessWidget {
  const new({
    required this.banks,
    required this.failed,
    required this.error,
    required this.busy,
    required this.search,
    required this.showAll,
    required this.onShowAll,
    required this.linkedNames,
    required this.onRetry,
    required this.onBank,
  });

  final List<LinkableBank>? banks;
  final bool failed;
  final BankLinkError? error;
  final bool busy;
  final TextEditingController search;

  /// Every bank, not only the own and the main ones.
  final bool showAll;
  final VoidCallback onShowAll;
  final Set<String> linkedNames;
  final VoidCallback onRetry;
  final ValueChanged<LinkableBank> onBank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final banks = this.banks;
    if (failed) {
      final text = switch (error) {
        BankLinkError.connection => needsConnectionMessage,
        BankLinkError.noCredentials ||
        BankLinkError.invalidCredentials => credentialsMissingText,
        _ => readBanksFailedMessage,
      };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.md,
            children: [
              Text(text, textAlign: TextAlign.center),
              FilledButton(
                onPressed: onRetry,
                child: Text(
                  error == BankLinkError.noCredentials ||
                          error == BankLinkError.invalidCredentials
                      ? setCredentialsLabel
                      : retryLabel,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (banks == null) return const Center(child: CircularProgressIndicator());
    final query = search.text.trim().toLowerCase();
    final shown = [
      for (final bank in banks)
        if (query.isEmpty || bank.name.toLowerCase().contains(query)) bank,
    ];
    // The own banks first, each group by name. Without a search and before
    // "Tutte le banche", only the own and the main ones.
    final short = query.isEmpty && !showAll;
    final ordered = [
      ...shown.where((bank) => linkedNames.contains(bank.name)),
      ...shown.where(
        (bank) =>
            !linkedNames.contains(bank.name) && (!short || isMainBank(bank)),
      ),
    ];
    final hidden = short && ordered.length < banks.length;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screenMargin),
      children: [
        ContentColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: search,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: searchBankLabel,
                  prefixIcon: Icon(Symbols.search_rounded),
                ),
                textInputAction: TextInputAction.search,
              ),
              const SizedBox(height: AppSpacing.md),
              if (busy) const LinearProgressIndicator(),
              if (ordered.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    noBankFoundMessage,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final bank in ordered)
                ListTile(
                  enabled: !busy,
                  minTileHeight: AppSizes.listRowMinHeight,
                  contentPadding: EdgeInsets.zero,
                  leading: CookieLogo(name: bank.name, logo: bank.logo),
                  title: bank.beta
                      ? Wrap(
                          spacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [Text(bank.name), const BetaLabel()],
                        )
                      : Text(bank.name),
                  subtitle: linkedNames.contains(bank.name)
                      ? const Text(alreadyLinkedNote)
                      : null,
                  onTap: () => onBank(bank),
                ),
              if (hidden)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: OutlinedButton(
                    onPressed: busy ? null : onShowAll,
                    child: Text(allBanksLabel(banks.length)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Beta": a bank that Enable Banking still marks as in trial (it73,
/// proposal of the PR 7.2 accepted).
const betaLabel = 'Beta';

/// The small label "Beta" beside the name of a bank.
class BetaLabel extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: 2,
        ),
        child: Text(
          betaLabel,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Texts when the application is missing.
const credentialsMissingText =
    'Per collegare una banca serve la tua applicazione Enable Banking.';
const setCredentialsLabel = "Imposta l'applicazione";

class _BeforeOpeningSheet extends StatelessWidget {
  const new({required this.bank, required this.consentUntil});

  final LinkableBank bank;
  final DateTime consentUntil;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(IconData icon, String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.md,
      children: [
        Icon(icon, color: theme.colorScheme.onSurfaceVariant),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          Text(linkSheetTitle(bank.name), style: theme.textTheme.titleLarge),
          row(Symbols.open_in_browser_rounded, browserStepText(bank.name)),
          row(Symbols.login_rounded, twiceStepText),
          row(Symbols.timer_rounded, sameBrowserStepText),
          row(Symbols.event_rounded, consentStepText(consentUntil)),
          Text(
            enabledAccountsNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(openBankLabel),
          ),
        ],
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const new({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        child: ContentColumn(
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.md,
            children: [
              const CircularProgressIndicator(),
              Text(
                waitingTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              Text(
                waitingText,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              TextButton(
                onPressed: onCancel,
                child: const Text(cancelWaitingLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Linked extends StatelessWidget {
  const new({
    required this.bankName,
    required this.accounts,
    required this.onDone,
  });

  final String? bankName;

  /// Null while they are read.
  final List<LinkedAccount>? accounts;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = this.accounts;
    final paypal =
        accounts?.any((account) => account.kind == 'paypal') ?? false;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screenMargin),
      children: [
        ContentColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              Icon(
                Symbols.check_circle_rounded,
                size: AppSizes.hubAvatar,
                color: theme.colorScheme.primary,
              ),
              Text(
                linkedTitle(bankName),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall,
              ),
              if (accounts == null)
                const Center(child: CircularProgressIndicator())
              else if (accounts.isNotEmpty)
                Card(
                  child: Column(
                    children: [
                      for (final account in accounts)
                        ListTile(
                          leading: Icon(accountIcon(account.kind)),
                          title: Text(account.name),
                          subtitle: Text(accountKindLabel(account.kind)),
                        ),
                    ],
                  ),
                ),
              Text(movementsSoonText, style: muted),
              if (paypal) ...[
                Text(paypalTransfersText, style: muted),
                Text(paypalEmailText, style: muted),
              ],
              FilledButton(onPressed: onDone, child: const Text(doneLabel)),
            ],
          ),
        ),
      ],
    );
  }
}

class _NotLinked extends StatelessWidget {
  const new({
    required this.outcome,
    required this.onRetry,
    required this.onClose,
  });

  final BankLinkOutcome outcome;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final texts = outcomeTexts(outcome);
    final code = outcome.kind == BankLinkOutcomeKind.failed
        ? outcome.code
        : null;
    final unknown = outcome.kind == BankLinkOutcomeKind.unknown;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screenMargin),
      children: [
        ContentColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              Icon(
                unknown ? Symbols.help_rounded : Symbols.link_off_rounded,
                size: AppSizes.hubAvatar,
                color: unknown
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.error,
              ),
              Text(
                texts.title,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall,
              ),
              Text(
                texts.text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              if (code != null)
                Text(
                  codeText(code),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (!unknown)
                FilledButton(onPressed: onRetry, child: const Text(retryLabel)),
              OutlinedButton(
                style: unknown ? null : context.buttonStyles.compact,
                onPressed: onClose,
                child: const Text(closeLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Icon of an account of a bank, by `kind`.
IconData accountIcon(String kind) => switch (kind) {
  'card' => Symbols.credit_card_rounded,
  'paypal' => Symbols.account_balance_wallet_rounded,
  _ => Symbols.account_balance_rounded,
};

/// "Conto corrente", "Carta di credito", "PayPal" (H1.2).
String accountKindLabel(String kind) => switch (kind) {
  'card' => 'Carta di credito',
  'paypal' => 'PayPal',
  _ => 'Conto corrente',
};
